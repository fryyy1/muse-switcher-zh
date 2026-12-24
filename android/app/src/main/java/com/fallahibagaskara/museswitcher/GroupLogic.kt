package com.fallahibagaskara.museswitcher

/**
 * Pure group-chat logic, ported 1:1 from iOS GroupChatLogic
 * (GroupChatModels.swift), which is itself the desktop GroupEngine:
 * the mention parser, routing strip, prompt sections, review / A2A /
 * summary templates and their truncation limits. Mandarin everyone-words
 * are page/routing matchers, kept verbatim — muse.ai can render in
 * either language.
 */

data class GroupMentionParse(
    var mentionAll: Boolean = false,
    var memberIds: MutableList<String> = mutableListOf(),
    var channels: MutableList<String> = mutableListOf()
)

object GroupLogic {

    private fun isAlnum(c: Char?): Boolean =
        c != null && c.code < 128 && (c.isLetter() || c.isDigit())

    /**
     * A mention starts with @ or full-width ＠ and only counts when the
     * character before it is not an ASCII letter/digit (keeps a@all.com an
     * email). Everyone-words, then members by exact name case-insensitively
     * longest first (names with spaces work; deliberately no boundary
     * check after a member name, like desktop), then channel tokens.
     */
    fun parseMentions(text: String, members: List<Pair<String, String>>): GroupMentionParse {
        val sorted = members.filter { it.second.isNotEmpty() }
            .sortedByDescending { it.second.length }
        val result = GroupMentionParse()
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (ch != '@' && ch != '＠') { i++; continue }
            if (i > 0 && isAlnum(text[i - 1])) { i++; continue }
            val after = text.substring(i + 1)
            val lowerAfter = after.lowercase()
            if (after.startsWith("全体成员") || after.startsWith("全体") ||
                after.startsWith("所有人") ||
                (lowerAfter.startsWith("all") && !isAlnum(after.getOrNull(3)))
            ) {
                result.mentionAll = true; i++; continue
            }
            var matched = false
            for (member in sorted) {
                if (lowerAfter.startsWith(member.second.lowercase())) {
                    if (member.first !in result.memberIds) result.memberIds.add(member.first)
                    i += 1 + member.second.length; matched = true; break
                }
            }
            if (matched) continue
            for (channel in listOf("muse", "api", "cli")) {
                if (lowerAfter.startsWith(channel) && !isAlnum(after.getOrNull(channel.length))) {
                    if (channel !in result.channels) result.channels.add(channel)
                    i += 1 + channel.length; matched = true; break
                }
            }
            if (!matched) i++
        }
        return result
    }

    /** Desktop strip + the iOS boundary fix (a@all.com keeps its @all). */
    fun stripRoutingMentions(text: String, memberNames: List<String>): String {
        val aliases = (memberNames.filter { it.isNotEmpty() } +
            listOf("全体成员", "全体", "所有人", "all", "muse", "api", "cli"))
            .sortedByDescending { it.length }
        val out = StringBuilder()
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if ((ch == '@' || ch == '＠') && !(i > 0 && isAlnum(text[i - 1]))) {
                val after = text.substring(i + 1)
                val lowerAfter = after.lowercase()
                val hit = aliases.firstOrNull { lowerAfter.startsWith(it.lowercase()) }
                if (hit != null) {
                    i += 1 + hit.length
                    while (i < text.length && (text[i] == ' ' || text[i] == '\t' || text[i] == '、')) i++
                    continue
                }
            }
            out.append(ch); i++
        }
        val trimChars = " \t\n\r，,、：:".toCharArray()
        val cleaned = out.toString().trim(*trimChars)
        return cleaned.ifEmpty { text.trim() }
    }

    fun buildPrompt(
        question: String,
        role: String?,
        sharedContext: String,
        skills: List<GroupSharedSkill>,
        includeKnowledge: Boolean,
        stageInstruction: String?,
        a2aInstruction: String?
    ): String {
        val myRole = role?.trim() ?: ""
        val enabledSkills = skills.filter { it.enabled && it.content.trim().isNotEmpty() }
        val sys = mutableListOf<String>()
        if (includeKnowledge) {
            if (myRole.isNotEmpty()) sys.add("Your group chat role: $myRole (please answer mainly from this perspective).")
            val ctx = sharedContext.trim()
            if (ctx.isNotEmpty()) sys.add("[Shared context]\n" + ctx.take(3200))
            if (enabledSkills.isNotEmpty()) {
                val lines = enabledSkills.joinToString("\n") { "- \"${it.name}\": ${it.content}" }
                sys.add("[Enabled skills]\n" + lines.take(4200))
            }
        }
        val a2a = a2aInstruction?.trim() ?: ""
        if (a2a.isNotEmpty()) sys.add(a2a)
        val stage = stageInstruction?.trim() ?: ""
        if (stage.isNotEmpty()) sys.add("[Stage requirements]\n$stage")
        val sysPrompt = sys.joinToString("\n\n")
        if (sysPrompt.isEmpty()) return question
        return listOf(
            sysPrompt,
            "[Current question]\n$question",
            "(Please answer the \"Current question\" directly; do not repeat the bracketed headings above.)"
        ).joinToString("\n\n")
    }

    fun reviewDraftInstruction(): String =
        "You are responsible for the \"Draft proposal\" stage: please first provide a clear, actionable first draft or core answer for later cross-review by other members."

    fun reviewCritiqueInstruction(draftAuthor: String, draft: String): String =
        "You are responsible for the \"Cross-review\" stage. Here is the draft proposal submitted by \"$draftAuthor\":\n---\n" +
            draft.take(3500) +
            "\n---\nPlease focus on gaps, edge-case risks, or areas for improvement, and suggest concrete improvements."

    fun reviewSynthesisInstruction(draftAuthor: String, draft: String, critiques: List<Pair<String, String>>): String {
        val summary = critiques.joinToString("\n\n") { "[Review feedback from ${it.first}]\n" + it.second.take(1800) }
        return "You are responsible for the \"Final draft\" stage. Here is the draft by \"$draftAuthor\" and the review feedback:\n--- Draft ---\n" +
            draft.take(2500) + "\n--- Review feedback ---\n" + summary.take(4000) +
            "\n---\nPlease incorporate the reasonable suggestions and produce the final version."
    }

    fun a2aRules(alias: String, peers: List<String>, hopsRemaining: Int): String {
        val mentions = peers.filter { it.isNotEmpty() }
            .map { if (it.startsWith("@") || it.startsWith("＠")) it else "@$it" }
        if (mentions.isEmpty()) return ""
        return "[A2A relay rules] You are \"$alias\". If you need another member to add to or verify your answer, name them at the end of your reply with " +
            mentions.joinToString(" / ") + " to hand off ($hopsRemaining hops remaining)."
    }

    fun commanderDispatchInstruction(commander: String, peers: List<Pair<String, String>>): String {
        val roster = peers.mapIndexed { idx, p ->
            "${idx + 1}. @${p.first}" + if (p.second.isEmpty()) "" else " (role: ${p.second})"
        }.joinToString("\n")
        return listOf(
            "You are this round's commander ($commander). Break the task down and assign it to these specialist members:",
            roster,
            "Output a clear breakdown and assignment plan: for each member @name, the sub-task goal, scope boundary and deliverable. Concise and executable."
        ).joinToString("\n")
    }

    fun commanderExecuteInstruction(commander: String, plan: String, worker: String, workerRole: String): String =
        listOf(
            "You are executing the specialist sub-task the commander \"$commander\" assigned you (you are \"$worker\"" +
                (if (workerRole.isEmpty()) "" else ", role: $workerRole") + ").",
            "--- Commander assignment plan ---", plan.take(3200), "---",
            "Focus on your assigned sub-task and perspective. Give solid, verifiable results or analysis; do not repeat other members' parts."
        ).joinToString("\n")

    fun commanderSynthesizeInstruction(commander: String, plan: String, results: List<Pair<String, String>>): String {
        val body = results.joinToString("\n\n") { "[${it.first} deliverable]\n" + it.second.take(2000) }
        return listOf(
            "You are the commander \"$commander\", now in the synthesis stage.",
            "--- Your assignment plan ---", plan.take(1600),
            "--- Specialist deliverables ---", body.take(4800), "---",
            "Integrate all deliverables, resolve disagreements, fill the seams, and output the final executable conclusion and action list."
        ).joinToString("\n")
    }

    fun discussionRoundInstruction(round: Int, total: Int, member: String, previous: List<Pair<String, String>>): String {
        val summary = previous.joinToString("\n\n") { "[${it.first}]\n" + it.second.take(1500) }
        val tail = if (round >= total)
            "This is the final round: converge on the disagreements and give your revised final position and landing advice (no pleasantries)."
        else
            "Respond directly to the other members: what you agree with, what you challenge, key omissions, and push toward an executable conclusion."
        return listOf(
            "Multi-round discussion round $round/$total (you are \"$member\"). Previous round views:",
            "---", summary.take(4200), "---", tail
        ).joinToString("\n")
    }

    fun redactSensitiveText(raw: String): String {
        var out = raw
        out = out.replace(Regex("\\b([A-Za-z0-9._%+-])[A-Za-z0-9._%+-]*@([A-Za-z0-9.-]+\\.[A-Za-z]{2,})\\b"), "$1***@$2")
        out = out.replace(Regex("\\b(sk-(?:proj-|or-v1-|ant-)?|AIza|gh[p]_|gh[o]_|xox[baprs]-)[A-Za-z0-9_-]{12,}\\b"), "$1••••••••")
        out = out.replace(Regex("(?i)(Bearer\\s+)[A-Za-z0-9._-]{16,}"), "$1••••••••")
        return out
    }

    /** Mermaid-lite edges: (from, label, to) with node labels resolved. */
    fun mermaidEdges(source: String): List<Triple<String, String?, String>> {
        val labels = mutableMapOf<String, String>()
        fun clean(raw: String): String {
            val value = raw.trim()
            val open = value.indexOfFirst { it in "([{" }
            val close = value.indexOfLast { it in ")]}" }
            if (open > 0 && close > open) {
                val id = value.substring(0, open).trim()
                val label = value.substring(open + 1, close).trim().trim('"', '\'', ' ')
                if (id.isNotEmpty() && label.isNotEmpty()) labels[id] = label
                return id.ifEmpty { label }
            }
            return value.trim('"', '\'', ' ', ';')
        }
        val found = mutableListOf<Triple<String, String?, String>>()
        for (rawLine in source.lines()) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("%%") || line.startsWith("graph") ||
                line.startsWith("flowchart") || line.startsWith("sequenceDiagram") ||
                line.startsWith("classDiagram") || line.startsWith("stateDiagram")) continue
            var working = line
            var edgeLabel: String? = null
            val pipe = working.indexOf("-->|")
            if (pipe >= 0) {
                val end = working.indexOf('|', pipe + 4)
                if (end > pipe) {
                    edgeLabel = working.substring(pipe + 4, end)
                    working = working.substring(0, pipe) + "-->" + working.substring(end + 1)
                }
            }
            val parts = working.split("-->")
            if (parts.size == 2) {
                val from = clean(parts[0]); val to = clean(parts[1])
                if (from.isNotEmpty() && to.isNotEmpty()) found.add(Triple(from, edgeLabel, to))
            } else clean(line)
        }
        return found.map { Triple(labels[it.first] ?: it.first, it.second, labels[it.third] ?: it.third) }
    }

    fun summarizeLatestRound(messages: List<GroupChatMessage>): String? {
        val lastUserIdx = messages.indexOfLast { it.isUser }
        if (lastUserIdx < 0) return null
        val replies = messages.drop(lastUserIdx + 1).filter {
            !it.isUser && it.status == GroupChatStatus.DONE && it.content.trim().isNotEmpty()
        }
        if (replies.isEmpty()) return null
        val topic = messages[lastUserIdx].content.replace(Regex("\\s+"), " ").take(42)
        val lines = mutableListOf("[Round summary · $topic]")
        for (reply in replies) {
            val snip = reply.content.replace(Regex("\\s+"), " ").take(320)
            val stage = reply.stageLabel?.let { "($it)" } ?: ""
            lines.add("- ${reply.senderName}$stage: $snip")
        }
        return lines.joinToString("\n")
    }
}

data class GroupScenarioTemplate(
    val id: String, val nameEn: String, val nameId: String,
    val descEn: String, val descId: String,
    val rolesEn: List<String>, val rolesId: List<String>,
    val contextEn: String, val contextId: String
) {
    fun name(lang: String) = if (lang == "id") nameId else nameEn
    fun desc(lang: String) = if (lang == "id") descId else descEn
    fun roles(lang: String) = if (lang == "id") rolesId else rolesEn
    fun context(lang: String) = if (lang == "id") contextId else contextEn
}

object GroupTemplates {
    val all = listOf(
        GroupScenarioTemplate(
            "code_review", "Code Review Squad", "Tim Review Kode",
            "Lead architect dispatches security & performance reviewers in parallel, then synthesizes fixes.",
            "Arsitek utama membagi tugas ke reviewer keamanan & performa secara paralel, lalu menyusun perbaikan.",
            listOf("Lead architect (commander: splits the review and synthesizes the fix list)",
                "Security auditor (auth, injection, SSRF, races, edge cases)",
                "Performance & reliability expert (leaks, complexity, errors, compatibility)"),
            listOf("Arsitek utama (komandan: membagi review dan menyusun daftar perbaikan)",
                "Auditor keamanan (auth, injection, SSRF, race, edge case)",
                "Ahli performa & reliabilitas (leak, kompleksitas, error, kompatibilitas)"),
            "Review principles: evidence-based findings only, graded P1/P2/P3, each with location, repro scenario and minimal fix. No vague advice.",
            "Prinsip review: hanya temuan berbasis bukti kode, level P1/P2/P3, tiap temuan ada lokasi, skenario repro, dan perbaikan minimal. Tanpa saran kosong."),
        GroupScenarioTemplate(
            "product_debate", "Product Debate Room", "Ruang Debat Produk",
            "PM frames goals while engineering & growth challenge scope to converge on a sharp MVP.",
            "PM membingkai tujuan, engineering & growth menantang scope sampai MVP yang tajam.",
            listOf("Product lead (commander: frames goals, decides tradeoffs, outputs MVP roadmap)",
                "Tech lead (engineering complexity, maintenance cost, risk)",
                "Growth & UX expert (retention, conversion, onboarding, shareability)"),
            listOf("Lead produk (komandan: membingkai tujuan, memutuskan tradeoff, output roadmap MVP)",
                "Lead teknis (kompleksitas engineering, biaya maintenance, risiko)",
                "Ahli growth & UX (retensi, konversi, onboarding, daya sebar)"),
            "Debate principles: attack core assumptions with metrics or counter-examples; prefer the 20% effort that brings 80% value.",
            "Prinsip debat: serang asumsi inti dengan metrik atau contoh tandingan; utamakan 20% usaha yang memberi 80% nilai."),
        GroupScenarioTemplate(
            "paper_reading", "Paper Deep-Dive", "Bedah Paper",
            "Lead breaks down contributions, critical reviewer probes limitations, engineer evaluates reproduction.",
            "Lead membedah kontribusi, reviewer kritis menguji batasan, engineer menilai reproduksi.",
            listOf("Academic lead (commander: maps core innovations, synthesizes the report)",
                "Strict reviewer (baselines, ablations, significance, assumptions)",
                "ML engineer (compute cost, reproduction path, transfer value)"),
            listOf("Lead akademik (komandan: memetakan inovasi inti, menyusun laporan)",
                "Reviewer ketat (baseline, ablasi, signifikansi, asumsi)",
                "Engineer ML (biaya komputasi, jalur reproduksi, nilai transfer)"),
            "Separate what the paper claims from what experiments prove; express key formulas/flows as structured points or Mermaid.",
            "Pisahkan klaim paper dari yang benar-benar dibuktikan eksperimen; rumus/alur kunci dalam poin terstruktur atau Mermaid."),
        GroupScenarioTemplate(
            "content_studio", "Global Content Studio", "Studio Konten Global",
            "Editor picks angle, technical writer & social copywriter draft in parallel, editor polishes.",
            "Editor memilih sudut, penulis teknis & copywriter sosial menulis paralel, editor memoles.",
            listOf("Content editor (commander: audience, hook, final draft)",
                "Technical writer (hard differentiators, measured data, comparisons)",
                "Social copywriter (first-line hook, short rhythm, bilingual spread)"),
            listOf("Editor konten (komandan: audiens, hook, draft final)",
                "Penulis teknis (pembeda keras, data terukur, perbandingan)",
                "Copywriter sosial (hook baris pertama, ritme pendek, sebaran dwibahasa)"),
            "Writing principles: no AI-template flavour, few empty adjectives, concrete numbers and real pain points, natural restrained tone.",
            "Prinsip menulis: tanpa rasa template AI, sedikit kata sifat kosong, angka konkret dan pain point nyata, nada natural dan hemat.")
    )
}

/**
 * Desktop `GroupThreadHelper` (upstream 2995c73), ported: pure
 * URL/binding decisions for dedicated-thread routing. Probe values
 * arrive as a JSONObject from the thread-probe script.
 */
object GroupThreadHelper {
    fun isMuseHost(host: String): Boolean {
        val h = host.trim().trim('.').lowercase()
        return h == "muse.ai" || h.endsWith(".muse.ai")
    }

    fun isPlaceholderThreadId(id: String): Boolean =
        id.trim().lowercase() in setOf(
            "new", "new-chat", "new_chat", "create", "draft", "undefined", "null")

    private fun parse(raw: String): android.net.Uri? = try {
        android.net.Uri.parse(raw.trim())
    } catch (e: Exception) {
        null
    }

    fun normalizeGroupThreadUrl(raw: String, patterns: List<String>): String? {
        val uri = parse(raw) ?: return null
        if (uri.scheme?.lowercase() != "https") return null
        val host = (uri.host ?: return null).trim('.').lowercase()
        if (!isMuseHost(host)) return null
        var path = uri.path ?: return null
        if (path.endsWith("/")) path = path.dropLast(1)
        if (path.isEmpty()) return null
        val matches = patterns.any { rawPat ->
            val pat = rawPat.trim()
            when {
                pat.isEmpty() -> false
                pat.startsWith("/") && pat.endsWith("/") ->
                    path.startsWith(pat) && path.length > pat.length
                pat.startsWith("/") ->
                    path.startsWith("$pat/") && path.length > pat.length + 1
                pat.contains("=") ->
                    (uri.query ?: "").split("&").any {
                        it.startsWith(pat) && it.length > pat.length
                    }
                else -> path.contains(pat)
            }
        }
        if (!matches) return null
        val segs = path.split("/").filter { it.isNotEmpty() }
        if (segs.size >= 2 && isPlaceholderThreadId(segs[1])) return null
        return "https://$host$path"
    }

    fun threadIdFromUrl(raw: String): String? {
        val uri = parse(raw) ?: return null
        if (uri.scheme?.lowercase() != "https") return null
        val host = (uri.host ?: return null).trim('.').lowercase()
        if (!isMuseHost(host)) return null
        val segs = (uri.path ?: "").split("/").filter { it.isNotEmpty() }
        if (segs.size < 2 || segs[0] !in setOf("c", "chat", "thread", "s")) return null
        val id = segs[1]
        if (id.isEmpty() || isPlaceholderThreadId(id)) return null
        return id
    }

    fun normalizeMusePageUrl(raw: String): String? {
        val uri = parse(raw) ?: return null
        if (uri.scheme?.lowercase() != "https") return null
        val host = (uri.host ?: return null).trim('.').lowercase()
        if (!isMuseHost(host)) return null
        val path = (uri.path ?: "").ifEmpty { "/" }
        return "https://$host$path"
    }

    fun boundThreadUrlMismatch(currentUrl: String, boundThreadUrl: String?): Boolean {
        val bound = boundThreadUrl?.takeIf { it.isNotEmpty() } ?: return false
        threadIdFromUrl(bound)?.let { boundId ->
            return threadIdFromUrl(currentUrl) != boundId
        }
        val boundNorm = normalizeMusePageUrl(bound) ?: return false
        val curNorm = normalizeMusePageUrl(currentUrl) ?: return true
        return curNorm.trimEnd('/') != boundNorm.trimEnd('/')
    }

    fun captureThreadUrl(
        wvUrl: String, jsLocationHref: String?,
        anchored: Boolean, patterns: List<String>
    ): String? {
        val wvThread = normalizeGroupThreadUrl(wvUrl, patterns)
        val jsThread = jsLocationHref?.let { normalizeGroupThreadUrl(it, patterns) }
        return if (anchored) (jsThread ?: wvThread) else (wvThread ?: jsThread)
    }

    fun probeThreadUrl(probe: org.json.JSONObject, patterns: List<String>): String? {
        probe.optString("url").takeIf { it.isNotEmpty() }?.let { url ->
            normalizeGroupThreadUrl(url, patterns)?.let { return it }
        }
        val pathname = probe.optString("pathname")
        if (!pathname.startsWith("/")) return null
        return normalizeGroupThreadUrl("https://muse.ai$pathname", patterns)
    }

    fun canAdoptCurrentEmptyThread(
        probe: org.json.JSONObject, patterns: List<String>
    ): String? {
        if (!probe.optBoolean("hasComposer") || !probe.optBoolean("composerEmpty") ||
            probe.optBoolean("loggedOut") || probe.optBoolean("pageError")) return null
        val formalUrl = probeThreadUrl(probe, patterns) ?: return null
        if (probe.optInt("messageNodeCount", 0) != 0) return null
        val msgListLen = probe.optInt("messageListTextLength", -1)
        val mainLen = probe.optInt("mainTextLength", -1)
        val measured = if (msgListLen >= 0) msgListLen else mainLen
        if (measured < 0 || measured > 160) return null
        return formalUrl
    }

    fun urlMismatchBlocked(
        managerUrlMismatch: Boolean, managerUrlMatch: Boolean,
        jsUrlMismatch: Boolean, jsUrlMatch: Boolean,
        anchorTrusted: Boolean,
        boundThreadId: String?, currentThreadId: String?,
        staleBoundRecovery: Boolean
    ): Boolean {
        if (!boundThreadId.isNullOrEmpty() && !currentThreadId.isNullOrEmpty() &&
            boundThreadId != currentThreadId && !staleBoundRecovery) return true
        return !anchorTrusted && !managerUrlMatch && !jsUrlMatch &&
            (managerUrlMismatch || jsUrlMismatch)
    }

    fun staleBoundRecovery(
        expectedNewThread: Boolean,
        boundThreadId: String?, currentThreadId: String?,
        anchorConfirmed: Boolean, anchorEvidence: String?,
        boundLockedOrSampled: Boolean
    ): Boolean {
        if (boundLockedOrSampled || !expectedNewThread || !anchorConfirmed) return false
        if (anchorEvidence != "user_turn" && anchorEvidence != "end_marker") return false
        val bound = boundThreadId ?: return false
        val cur = currentThreadId ?: return false
        return cur.isNotEmpty() && !isPlaceholderThreadId(cur) && bound != cur
    }

    fun mismatchPreservedDone(mismatchMs: Long, candidateLen: Int): Boolean {
        if (candidateLen <= 0) return false
        return mismatchMs >= if (candidateLen < 80) 45_000 else 30_000
    }

    fun mismatchAction(
        isForeground: Boolean, mismatchMs: Long,
        returnAttempts: Int, navigateRecoveryDone: Boolean,
        hasCandidate: Boolean
    ): String {
        if (hasCandidate) return "preserve_candidate"
        if (isForeground) {
            return if (mismatchMs >= 120_000) "error_foreground" else "wait_foreground"
        }
        if (navigateRecoveryDone) {
            return if (mismatchMs >= 180_000) "error_background" else "wait_background"
        }
        if (returnAttempts >= 4 && mismatchMs >= 45_000) return "navigate_recover"
        if (mismatchMs >= 3_000 && returnAttempts < 6) return "return"
        return "wait_background"
    }
}
