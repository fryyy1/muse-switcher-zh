package com.fallahibagaskara.museswitcher

import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Encrypted `.musebackup` backup, byte-compatible with the desktop
 * envelope (macOS CookieAndCrypto.swift / Windows crypto_backup.rs):
 *
 *   { format: "muse-switcher-backup-v1", version: 1,
 *     kdf: "pbkdf2-sha256", iterations, cipher: "AES-256-GCM",
 *     salt, iv, tag, ciphertext   (all base64, standard alphabet),
 *     exportedAtMs, summary: {accountCount, cookieAccountCount,
 *     groupCount, skillCount, pluginCount} }
 *
 * Key = PBKDF2-HMAC-SHA256(password UTF-8, 16-byte salt, iterations,
 * 32 bytes); AES-256-GCM with a 12-byte IV and the 16-byte tag stored
 * separately from the ciphertext, exactly like desktop. macOS writes
 * 120k iterations, Windows 150k; the count travels in the envelope and
 * decryption honours it (floor 10k, like desktop), so files from any
 * platform open here. Android writes 150k (the Windows value).
 *
 * Plaintext payload = desktop BackupPayload: {version, exportedAtMs,
 * accounts[MuseAccountRecord], accountCookies{id: [CookieSpec]},
 * groupChats, externalAgents, skills, plugins, siteAdapterOverrides}.
 * Android has no external agents / global skills / plugins / site
 * adapters, so those export as empty arrays and are ignored on import.
 *
 * Local-per-device rule (Gregorious): auto-approve and proxy settings
 * never travel. Desktop strips auto-approve but DOES carry proxyUrl;
 * Android deliberately omits proxyUrl on export and ignores both
 * fields on import, so an imported account starts OFF and direct.
 */
object EncryptedBackup {

    const val FORMAT = "muse-switcher-backup-v1"
    const val ITERATIONS = 150_000
    private const val MIN_ITERATIONS = 10_000
    private const val MAX_ITERATIONS = 2_000_000

    class BackupException(message: String) : Exception(message)

    fun isEnvelope(text: String): Boolean = try {
        JSONObject(text.trim().trimStart('\uFEFF')).optString("format") == FORMAT
    } catch (e: Exception) {
        false
    }

    // ---- Crypto core ----

    private fun deriveKey(password: String, salt: ByteArray, iterations: Int): SecretKeySpec {
        val spec = PBEKeySpec(password.toCharArray(), salt, iterations, 256)
        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
            .generateSecret(spec).encoded
        spec.clearPassword()
        return SecretKeySpec(key, "AES")
    }

    /** Encrypts [payload] into the desktop envelope JSON text. */
    fun encrypt(payload: JSONObject, passphrase: String): String {
        val pass = passphrase.trim()
        if (pass.length < 4) {
            throw BackupException("Encryption passphrase must be at least 4 characters")
        }
        val random = SecureRandom()
        val salt = ByteArray(16).also { random.nextBytes(it) }
        val iv = ByteArray(12).also { random.nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, deriveKey(pass, salt, ITERATIONS),
            GCMParameterSpec(128, iv))
        val sealed = cipher.doFinal(payload.toString().toByteArray(Charsets.UTF_8))
        // Java appends the 16-byte GCM tag; desktop stores it apart.
        val ct = sealed.copyOfRange(0, sealed.size - 16)
        val tag = sealed.copyOfRange(sealed.size - 16, sealed.size)
        val accounts = payload.optJSONArray("accounts")
        val cookieMap = payload.optJSONObject("accountCookies")
        var cookieAccounts = 0
        if (cookieMap != null) {
            for (key in cookieMap.keys()) {
                if ((cookieMap.optJSONArray(key)?.length() ?: 0) > 0) cookieAccounts++
            }
        }
        val env = JSONObject()
        env.put("format", FORMAT)
        env.put("version", 1)
        env.put("kdf", "pbkdf2-sha256")
        env.put("iterations", ITERATIONS)
        env.put("cipher", "AES-256-GCM")
        env.put("salt", Base64.encodeToString(salt, Base64.NO_WRAP))
        env.put("iv", Base64.encodeToString(iv, Base64.NO_WRAP))
        env.put("tag", Base64.encodeToString(tag, Base64.NO_WRAP))
        env.put("ciphertext", Base64.encodeToString(ct, Base64.NO_WRAP))
        env.put("exportedAtMs", payload.optLong("exportedAtMs", System.currentTimeMillis()))
        env.put("summary", JSONObject().also { s ->
            s.put("accountCount", accounts?.length() ?: 0)
            s.put("cookieAccountCount", cookieAccounts)
            s.put("groupCount", payload.optJSONArray("groupChats")?.length() ?: 0)
            s.put("skillCount", 0)
            s.put("pluginCount", 0)
        })
        return env.toString(2)
    }

    /** Decrypts an envelope back into the BackupPayload JSON. */
    fun decrypt(text: String, passphrase: String): JSONObject {
        val pass = passphrase.trim()
        if (pass.length < 4) {
            throw BackupException("Please enter a decryption passphrase of at least 4 characters")
        }
        val env = try {
            JSONObject(text.trim().trimStart('\uFEFF'))
        } catch (e: Exception) {
            throw BackupException("Unsupported backup file format (a .musebackup file is required)")
        }
        if (env.optString("format") != FORMAT) {
            throw BackupException("Unsupported backup file format (a .musebackup file is required)")
        }
        val salt: ByteArray
        val iv: ByteArray
        val tag: ByteArray
        val ct: ByteArray
        try {
            salt = Base64.decode(env.optString("salt"), Base64.DEFAULT)
            iv = Base64.decode(env.optString("iv"), Base64.DEFAULT)
            tag = Base64.decode(env.optString("tag"), Base64.DEFAULT)
            ct = Base64.decode(env.optString("ciphertext"), Base64.DEFAULT)
        } catch (e: Exception) {
            throw BackupException("Backup file data is corrupted")
        }
        if (salt.isEmpty() || iv.size != 12 || tag.size != 16) {
            throw BackupException("Backup file data is corrupted")
        }
        val iterations = env.optInt("iterations", ITERATIONS)
        if (iterations > MAX_ITERATIONS) {
            throw BackupException("Backup file data is corrupted")
        }
        val iters = maxOf(MIN_ITERATIONS, iterations)
        // Desktop trims the passphrase; Windows also retries the raw
        // text for files made before trimming. Mirror both.
        val candidates = if (pass == passphrase) listOf(pass) else listOf(pass, passphrase)
        for (candidate in candidates) {
            try {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, deriveKey(candidate, salt, iters),
                    GCMParameterSpec(128, iv))
                val plain = cipher.doFinal(ct + tag)
                return JSONObject(String(plain, Charsets.UTF_8))
            } catch (e: BackupException) {
                throw e
            } catch (e: Exception) {
                // Wrong passphrase or corrupted file: try the next form.
            }
        }
        throw BackupException("Decryption failed: incorrect passphrase or corrupted file")
    }

    // ---- Payload build (Android store -> desktop BackupPayload) ----

    fun buildPayload(store: AppStore, includeGroups: Boolean): JSONObject {
        val now = System.currentTimeMillis()
        val accounts = JSONArray()
        val cookieMap = JSONObject()
        for (acc in store.accounts) {
            val o = JSONObject()
            o.put("id", acc.id)
            o.put("alias", acc.name)
            acc.email?.let { o.put("email", it) }
            o.put("note", "")
            o.put("createdAtMs", acc.createdAt)
            o.put("autoAlias", false)
            // proxyUrl deliberately omitted: proxy stays on this phone.
            store.quota[acc.id]?.let { snap ->
                o.put("quotaDetail", JSONObject().also { q ->
                    q.put("planLabel", snap.planLabel)
                    q.put("planValue", snap.planValue)
                    snap.planSubtext?.let { q.put("planSubtext", it) }
                    snap.planUsedPercent?.let { q.put("planUsedPercent", it) }
                    snap.extraLabel?.let { q.put("extraLabel", it) }
                    snap.extraValue?.let { q.put("extraValue", it) }
                    snap.extraSubtext?.let { q.put("extraSubtext", it) }
                    snap.extraUsedPercent?.let { q.put("extraUsedPercent", it) }
                })
                snap.planRemainingPercent?.let { o.put("quotaPercent", it) }
            }
            o.put("authState", if (acc.cookies.isNotEmpty()) "authenticated" else "unknown")
            o.put("cookieSessionOnly",
                acc.cookies.isNotEmpty() && acc.cookies.all { it.session == true || it.expirationDate == null })
            o.put("pinned", false)
            o.put("tags", JSONArray())
            o.put("emailLocked", false)
            // Auto-approve is local per device: always exported OFF.
            o.put("autoApprove", false)
            o.put("autoApproveMode", "off")
            accounts.put(o)
            cookieMap.put(acc.id, JSONArray().also { cs ->
                acc.cookies.forEach { cs.put(it.toJson()) }
            })
        }
        val payload = JSONObject()
        payload.put("version", 1)
        payload.put("exportedAtMs", now)
        payload.put("accounts", accounts)
        payload.put("accountCookies", cookieMap)
        payload.put("groupChats", JSONArray().also { arr ->
            if (includeGroups) store.groups.forEach { arr.put(groupToJson(it)) }
        })
        payload.put("externalAgents", JSONArray())
        payload.put("skills", JSONArray())
        payload.put("plugins", JSONArray())
        payload.put("siteAdapterOverrides", JSONArray())
        return payload
    }

    private fun memberKey(accountId: String): JSONObject =
        JSONObject().also { it.put("kind", "muse"); it.put("id", accountId) }

    private fun groupToJson(g: GroupChatGroup): JSONObject {
        val o = JSONObject()
        o.put("id", g.id)
        o.put("name", g.name)
        o.put("members", JSONArray().also { arr ->
            g.members.forEach { arr.put(memberKey(it.accountId)) }
        })
        o.put("createdAtMs", g.createdAt)
        o.put("messages", JSONArray().also { arr ->
            g.messages.forEach { m ->
                arr.put(JSONObject().also { mo ->
                    mo.put("id", m.id)
                    mo.put("role", if (m.isUser) "user" else "assistant")
                    m.accountId?.let { mo.put("sender", memberKey(it)) }
                    mo.put("senderName", m.senderName)
                    mo.put("content", m.content)
                    mo.put("createdAtMs", m.date)
                    mo.put("status", when (m.status) {
                        GroupChatStatus.QUEUED -> "queued"
                        GroupChatStatus.PREPARING, GroupChatStatus.SENDING -> "sending"
                        GroupChatStatus.WAITING -> "streaming"
                        GroupChatStatus.DONE -> "done"
                        GroupChatStatus.NEEDS_LOGIN -> "needs_auth"
                        GroupChatStatus.STOPPED -> "stopped"
                        else -> "error"
                    })
                    mo.put("targets", JSONArray().also { t ->
                        m.targets.forEach { t.put(memberKey(it)) }
                    })
                    m.error?.let { mo.put("error", it) }
                    m.stageLabel?.let { mo.put("stageLabel", it) }
                    mo.put("hopDepth", m.hopDepth ?: 0)
                    if (m.attachments.isNotEmpty()) {
                        mo.put("attachments", JSONArray().also { a ->
                            m.attachments.forEach { a.put(it.toJson()) }
                        })
                    }
                    m.quoteSnippet?.let { snippet ->
                        mo.put("quote", JSONObject().also { q ->
                            q.put("messageId", m.quoteMessageId ?: "")
                            q.put("senderName", m.quoteSenderName ?: "")
                            q.put("snippet", snippet)
                        })
                    }
                })
            }
        })
        o.put("sharedContext", g.sharedContext)
        o.put("sharedSkills", JSONArray().also { arr ->
            g.skills.forEach { s ->
                arr.put(JSONObject().also { so ->
                    so.put("id", s.id); so.put("name", s.name)
                    so.put("description", s.description); so.put("content", s.content)
                    so.put("enabled", s.enabled)
                })
            }
        })
        o.put("memberRoles", JSONArray().also { arr ->
            g.members.forEach { m ->
                m.role?.takeIf { it.isNotEmpty() }?.let { role ->
                    arr.put(JSONObject().also { ro ->
                        ro.put("member", memberKey(m.accountId)); ro.put("role", role)
                    })
                }
            }
        })
        o.put("workflowMode", g.workflowMode.raw)
        o.put("maxRelayHops", g.maxRelayHops)
        // Array form (macOS native; Windows accepts it too).
        o.put("threadBindings", JSONArray().also { arr ->
            for ((key, url) in g.threadBindings) {
                val id = key.removePrefix("muse:")
                arr.put(JSONObject().also { bo ->
                    bo.put("member", memberKey(id))
                    bo.put("threadUrl", url)
                    bo.put("updatedAtMs", g.createdAt)
                })
            }
        })
        return o
    }

    // ---- Payload merge (desktop BackupPayload -> Android store) ----

    data class MergeResult(
        /** Accounts to append (already added to the store list). */
        val added: List<MuseAccount>,
        /** Existing accounts whose cookies/email were refreshed. */
        val updated: List<MuseAccount>,
        /** Skipped: same name/email as an existing account, other id. */
        val skipped: Int,
        val groupsAdded: Int
    )

    /**
     * Desktop merge is by account id; Android adds the plain-backup
     * name/email dedup on top, so restoring a desktop backup onto a
     * phone that already has the same accounts (created locally, so
     * different ids) does not duplicate every profile. Imported
     * accounts keep their desktop id, so group members resolve.
     * Auto-approve and proxy from the file are ignored (local rule).
     * The caller imports cookies into the WebView profiles and saves.
     */
    fun mergePayload(store: AppStore, payload: JSONObject): MergeResult {
        val cookieMap = payload.optJSONObject("accountCookies")
        val added = mutableListOf<MuseAccount>()
        val updated = mutableListOf<MuseAccount>()
        var skipped = 0
        val knownNames = store.accounts.map { it.name.trim().lowercase() }.toMutableSet()
        val knownEmails = store.accounts.mapNotNull { it.email?.trim()?.lowercase() }.toMutableSet()

        fun cookiesFor(id: String): MutableList<StoredCookie> {
            val out = mutableListOf<StoredCookie>()
            cookieMap?.optJSONArray(id)?.let { cs ->
                for (j in 0 until cs.length()) {
                    cs.optJSONObject(j)?.let { c -> StoredCookie.fromJson(c)?.let { out.add(it) } }
                }
            }
            return out
        }

        val accounts = payload.optJSONArray("accounts") ?: JSONArray()
        for (i in 0 until accounts.length()) {
            val item = accounts.optJSONObject(i) ?: continue
            val id = item.optString("id")
            val name = item.optString("alias").ifEmpty { item.optString("name") }
                .ifEmpty { "Account" }
            val email = item.optString("email").ifEmpty { null }
            val existing = if (id.isNotEmpty()) store.account(id) else null
            if (existing != null) {
                if (existing.email == null && email != null) existing.email = email
                val fresh = cookiesFor(id)
                if (fresh.isNotEmpty()) existing.cookies = fresh
                updated.add(existing)
                continue
            }
            val nameKey = name.trim().lowercase()
            val emailKey = email?.trim()?.lowercase()
            if (nameKey in knownNames || (emailKey != null && emailKey in knownEmails)) {
                skipped++
                continue
            }
            knownNames.add(nameKey)
            emailKey?.let { knownEmails.add(it) }
            val acc = MuseAccount(
                id = id.ifEmpty { newId() },
                name = name,
                email = email,
                colorHex = accountPalette[(store.accounts.size + added.size) % accountPalette.size],
                cookies = cookiesFor(id),
                createdAt = item.optLong("createdAtMs", System.currentTimeMillis())
                // proxy = null, autoApprove = false: local per device.
            )
            store.accounts.add(acc)
            added.add(acc)
            item.optJSONObject("quotaDetail")?.let { q ->
                store.quota[acc.id] = QuotaSnapshot(
                    planLabel = q.optString("planLabel").ifEmpty { "Free plan" },
                    planValue = q.optString("planValue"),
                    planSubtext = q.optString("planSubtext").ifEmpty { null },
                    planUsedPercent = if (q.has("planUsedPercent") && !q.isNull("planUsedPercent"))
                        q.optInt("planUsedPercent") else null,
                    extraLabel = q.optString("extraLabel").ifEmpty { null },
                    extraValue = q.optString("extraValue").ifEmpty { null },
                    extraSubtext = q.optString("extraSubtext").ifEmpty { null },
                    extraUsedPercent = if (q.has("extraUsedPercent") && !q.isNull("extraUsedPercent"))
                        q.optInt("extraUsedPercent") else null,
                    checkedAt = payload.optLong("exportedAtMs", System.currentTimeMillis())
                )
            }
        }

        var groupsAdded = 0
        val groups = payload.optJSONArray("groupChats") ?: JSONArray()
        for (i in 0 until groups.length()) {
            val item = groups.optJSONObject(i) ?: continue
            val gid = item.optString("id")
            if (gid.isEmpty() || store.group(gid) != null) continue
            val group = groupFromJson(item) ?: continue
            store.groups.add(group)
            groupsAdded++
        }
        return MergeResult(added, updated, skipped, groupsAdded)
    }

    private fun museMemberId(o: JSONObject?): String? {
        if (o == null) return null
        val kind = o.optString("kind", "muse")
        if (kind != "muse") return null // api/cli members have no Android account
        return o.optString("id").ifEmpty { null }
    }

    private fun groupFromJson(item: JSONObject): GroupChatGroup? {
        val roles = mutableMapOf<String, String>()
        item.optJSONArray("memberRoles")?.let { arr ->
            for (i in 0 until arr.length()) {
                val r = arr.optJSONObject(i) ?: continue
                val id = museMemberId(r.optJSONObject("member")) ?: continue
                r.optString("role").takeIf { it.isNotEmpty() }?.let { roles[id] = it }
            }
        }
        val members = mutableListOf<GroupChatMember>()
        item.optJSONArray("members")?.let { arr ->
            for (i in 0 until arr.length()) {
                val id = museMemberId(arr.optJSONObject(i)) ?: continue
                if (members.none { it.accountId == id }) {
                    members.add(GroupChatMember(id, roles[id]))
                }
            }
        }
        if (members.isEmpty()) return null
        val g = GroupChatGroup(
            id = item.optString("id").ifEmpty { newId() },
            name = item.optString("name"),
            members = members,
            sharedContext = item.optString("sharedContext").take(8000),
            workflowMode = GroupWorkflowMode.of(item.optString("workflowMode")),
            maxRelayHops = item.optInt("maxRelayHops", 2).coerceIn(1, 3),
            createdAt = item.optLong("createdAtMs", System.currentTimeMillis())
        )
        item.optJSONArray("sharedSkills")?.let { arr ->
            for (i in 0 until arr.length()) {
                val s = arr.optJSONObject(i) ?: continue
                g.skills.add(GroupSharedSkill(
                    id = s.optString("id").ifEmpty { newId() },
                    name = s.optString("name"),
                    description = s.optString("description"),
                    content = s.optString("content"),
                    enabled = if (s.has("enabled")) s.optBoolean("enabled") else true
                ))
            }
        }
        item.optJSONArray("messages")?.let { arr ->
            for (i in 0 until arr.length()) {
                val m = arr.optJSONObject(i) ?: continue
                val targets = mutableListOf<String>()
                m.optJSONArray("targets")?.let { t ->
                    for (j in 0 until t.length()) {
                        museMemberId(t.optJSONObject(j))?.let { targets.add(it) }
                    }
                }
                g.messages.add(GroupChatMessage(
                    id = m.optString("id").ifEmpty { newId() },
                    isUser = m.optString("role") == "user",
                    accountId = museMemberId(m.optJSONObject("sender")),
                    senderName = m.optString("senderName"),
                    content = m.optString("content"),
                    date = m.optLong("createdAtMs", 0L),
                    status = when (m.optString("status")) {
                        "queued" -> GroupChatStatus.QUEUED
                        "sending" -> GroupChatStatus.SENDING
                        "streaming" -> GroupChatStatus.WAITING
                        "needs_auth" -> GroupChatStatus.NEEDS_LOGIN
                        "stopped" -> GroupChatStatus.STOPPED
                        "error" -> GroupChatStatus.FAILED
                        else -> GroupChatStatus.DONE
                    },
                    targets = targets,
                    error = m.optString("error").ifEmpty { null },
                    stageLabel = m.optString("stageLabel").ifEmpty { null },
                    hopDepth = if (m.has("hopDepth") && !m.isNull("hopDepth"))
                        m.optInt("hopDepth") else null,
                    autoRouted = !m.optString("autoRoutedChannel").isEmpty(),
                    quoteMessageId = m.optJSONObject("quote")
                        ?.optString("messageId")?.ifEmpty { null },
                    quoteSenderName = m.optJSONObject("quote")
                        ?.optString("senderName")?.ifEmpty { null },
                    quoteSnippet = m.optJSONObject("quote")
                        ?.optString("snippet")?.ifEmpty { null },
                    attachments = mutableListOf<GroupChatAttachment>().also { list ->
                        m.optJSONArray("attachments")?.let { a ->
                            for (j in 0 until a.length()) {
                                a.optJSONObject(j)?.let {
                                    list.add(GroupChatAttachment.fromJson(it))
                                }
                            }
                        }
                    }
                ))
            }
        }
        // threadBindings: array form (macOS) or map form (Windows).
        val bindings = item.opt("threadBindings")
        when (bindings) {
            is JSONArray -> for (i in 0 until bindings.length()) {
                val b = bindings.optJSONObject(i) ?: continue
                val id = museMemberId(b.optJSONObject("member")) ?: continue
                b.optString("threadUrl").takeIf { it.isNotEmpty() }
                    ?.let { g.threadBindings["muse:$id"] = it }
            }
            is JSONObject -> for (key in bindings.keys()) {
                val v = bindings.opt(key)
                val url = when (v) {
                    is String -> v
                    is JSONObject -> v.optString("threadUrl")
                    else -> ""
                }
                if (url.isNotEmpty() && key.startsWith("muse:")) {
                    g.threadBindings[key] = url
                }
            }
        }
        return g
    }
}
