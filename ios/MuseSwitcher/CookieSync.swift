import Foundation
import WebKit
import CryptoKit
import CommonCrypto
import Security

/// Cookie conversion, parsing and backup import/export.
/// The backup JSON format is identical to the Mac app's, so backups move
/// freely between the Mac and iOS apps.
enum CookieSync {

    // MARK: - HTTPCookie <-> StoredCookie

    /// Faithful conversion, same logic as the Mac app's cookieSpec(from:)
    /// in CookieAndCrypto.swift. The old version dropped sameSite, hostOnly
    /// and session on every save.
    static func storedCookie(from cookie: HTTPCookie) -> StoredCookie {
        StoredCookie(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path,
            expiresDate: cookie.expiresDate?.timeIntervalSince1970,
            isSecure: cookie.isSecure,
            isHTTPOnly: cookie.isHTTPOnly,
            sameSite: cookie.sameSitePolicy == .sameSiteStrict ? "strict" : (cookie.sameSitePolicy == .sameSiteLax ? "lax" : "unspecified"),
            hostOnly: !cookie.domain.hasPrefix("."),
            session: cookie.isSessionOnly
        )
    }

    /// Same logic as the Mac app's makeHTTPCookie(from:). The old version
    /// always set a Domain attribute (WebKit rejects __Host- cookies that
    /// carry one, so those logins silently never restored), always wrote
    /// .secure "TRUE"/"FALSE" and .version "0", and dropped HttpOnly and
    /// SameSite entirely.
    static func httpCookie(from stored: StoredCookie) -> HTTPCookie? {
        // __Host- / __Secure- cookies can only ever have been set Secure,
        // and __Host- only with Path=/. Enforce it so a backup that lost
        // those attributes still restores instead of being rejected.
        let isHostCookie = stored.name.hasPrefix("__Host-")
        let secure = stored.isSecure || isHostCookie || stored.name.hasPrefix("__Secure-")
        let path = isHostCookie ? "/" : (stored.path.isEmpty ? "/" : stored.path)
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: stored.name,
            .value: stored.value,
            .path: path
        ]
        if stored.hostOnly == true || isHostCookie {
            // originURL instead of Domain: host-only, no Domain attribute.
            let host = String(stored.domain.drop(while: { $0 == "." }))
            if let url = URL(string: "\(secure ? "https" : "http")://\(host)\(path)") {
                properties[.originURL] = url
            } else {
                properties[.domain] = stored.domain
            }
        } else {
            properties[.domain] = stored.domain
        }
        if secure { properties[.secure] = "TRUE" }
        if stored.isHTTPOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if stored.session != true, let expires = stored.expiresDate {
            properties[.expires] = Date(timeIntervalSince1970: expires)
        }
        if let sameSite = stored.sameSite?.lowercased() {
            if sameSite == "lax" { properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax }
            else if sameSite == "strict" { properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict }
            // "none" / "unspecified": HTTPCookieStringPolicy has no case for
            // them, same as the Mac app.
        }
        return HTTPCookie(properties: properties)
    }

    /// Does this cookie name look like a login/session cookie? Verbatim from
    /// the Mac app's isAuthCookieName (CookieAndCrypto.swift). Used only by
    /// the mirror guard in AccountStore.updateCookies.
    static func isAuthCookieName(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let authKw = ["session", "sess", "token", "auth", "jwt", "refresh", "oauth", "oidc", "sso", "login", "credential", "bearer"]
        if authKw.contains(where: { lower.contains($0) }) { return true }
        return ["sid", "c_user", "xs"].contains(lower) ||
            lower.hasSuffix(".sid") || lower.hasSuffix("_sid") || lower.hasSuffix("-sid") ||
            lower.hasPrefix("__secure-") || lower.hasPrefix("__host-")
    }

    // MARK: - Parsing pasted cookie text

    /// Accepts three formats and returns the cookies found, if any:
    /// 1. JSON array (Cookie Editor / browser extension export)
    /// 2. Netscape cookies.txt (tab-separated lines)
    /// 3. Raw header: name=value; name2=value2
    static func parseCookieInput(_ text: String) -> [StoredCookie] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if trimmed.hasPrefix("[") {
            if let cookies = parseJSONCookies(trimmed), !cookies.isEmpty {
                return cookies
            }
        }
        if trimmed.contains("\t") {
            let cookies = parseNetscapeCookies(trimmed)
            if !cookies.isEmpty {
                return cookies
            }
        }
        return parseRawHeaderCookies(trimmed)
    }

    private struct ImportedCookie: Decodable {
        var name: String
        var value: String
        var domain: String?
        var path: String?
        var secure: Bool?
        var httpOnly: Bool?
        var expirationDate: Double?
        var sameSite: String?
        var hostOnly: Bool?
        var session: Bool?
    }

    private static func parseJSONCookies(_ text: String) -> [StoredCookie]? {
        guard let data = text.data(using: .utf8) else { return nil }
        guard let imported = try? JSONDecoder().decode([ImportedCookie].self, from: data) else { return nil }
        return imported.map { item in
            StoredCookie(
                name: item.name,
                value: item.value,
                domain: item.domain ?? ".muse.ai",
                path: item.path ?? "/",
                expiresDate: item.expirationDate,
                isSecure: item.secure ?? false,
                isHTTPOnly: item.httpOnly ?? false,
                sameSite: item.sameSite,
                hostOnly: item.hostOnly,
                session: item.session
            )
        }
    }

    private static func parseNetscapeCookies(_ text: String) -> [StoredCookie] {
        var cookies: [StoredCookie] = []
        for line in text.components(separatedBy: .newlines) {
            var line = line.trimmingCharacters(in: .whitespaces)
            // Netscape files mark HttpOnly cookies with a "#HttpOnly_" prefix
            // on the domain. Treating those lines as comments threw away
            // exactly the login cookies.
            var httpOnly = false
            if line.hasPrefix("#HttpOnly_") {
                httpOnly = true
                line = String(line.dropFirst("#HttpOnly_".count))
            }
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let fields = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            // domain, include-subdomains flag, path, secure, expiration, name, value
            guard fields.count >= 7 else { continue }
            // Expiration 0 means "session cookie", not 1 January 1970.
            let rawExpires = Double(fields[4])
            let expires = (rawExpires != nil && rawExpires! > 0) ? rawExpires : nil
            cookies.append(StoredCookie(
                name: fields[5],
                value: fields[6],
                domain: fields[0],
                path: fields[2],
                expiresDate: expires,
                isSecure: fields[3].uppercased() == "TRUE",
                isHTTPOnly: httpOnly,
                sameSite: nil,
                hostOnly: fields[1].uppercased() != "TRUE",
                session: expires == nil
            ))
        }
        return cookies
    }

    private static func parseRawHeaderCookies(_ text: String) -> [StoredCookie] {
        var cookies: [StoredCookie] = []
        for part in text.components(separatedBy: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<equals]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            cookies.append(StoredCookie(name: name, value: value, domain: ".muse.ai", path: "/"))
        }
        return cookies
    }

    // MARK: - Backup export / import

    static func exportData(accounts: [MuseAccount]) -> Data? {
        let formatter = ISO8601DateFormatter()
        let backup = PlainCookieBackup(
            exportedAt: formatter.string(from: Date()),
            accounts: accounts.map { account in
                PlainCookieBackupAccount(name: account.name, email: account.email, cookies: account.cookies)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(backup)
    }

    /// Decodes a backup file, skipping accounts whose name or email already exists.
    /// Returns the accounts to add and how many duplicates were skipped.
    static func importData(_ data: Data, existing: [MuseAccount]) -> (added: [MuseAccount], skipped: Int) {
        guard let backup = try? JSONDecoder().decode(PlainCookieBackup.self, from: data) else {
            return ([], 0)
        }
        var added: [MuseAccount] = []
        var skipped = 0
        var knownNames = Set(existing.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() })
        var knownEmails = Set(existing.compactMap { $0.email?.trimmingCharacters(in: .whitespaces).lowercased() })
        for item in backup.accounts {
            let nameKey = item.name.trimmingCharacters(in: .whitespaces).lowercased()
            let emailKey = item.email?.trimmingCharacters(in: .whitespaces).lowercased()
            if knownNames.contains(nameKey) || (emailKey != nil && knownEmails.contains(emailKey!)) {
                skipped += 1
                continue
            }
            knownNames.insert(nameKey)
            if let emailKey = emailKey {
                knownEmails.insert(emailKey)
            }
            added.append(MuseAccount(
                name: item.name,
                email: item.email,
                colorHex: accountPalette[(existing.count + added.count) % accountPalette.count],
                cookies: item.cookies
            ))
        }
        return (added, skipped)
    }
}

// MARK: - Encrypted backup (.musebackup)

/// Password-protected backup, byte-compatible with the desktop apps:
/// the envelope and payload below mirror `EncryptedBackupEnvelope` /
/// `BackupPayload` in macos/Sources/CookieAndCrypto.swift (and the
/// Windows crypto_backup.rs, which reads the same fields), so a
/// .musebackup exported here imports on Mac/Windows and vice versa.
///
/// Envelope: format "muse-switcher-backup-v1", kdf "pbkdf2-sha256",
/// PBKDF2-HMAC-SHA256 (120,000 iterations on export, the envelope's
/// own count on import), 16-byte random salt, AES-256-GCM with a
/// 12-byte nonce; salt/iv/tag/ciphertext are base64 strings.
/// Payload: version, exportedAtMs, accounts (desktop account
/// records), accountCookies keyed by account id, groupChats
/// (desktop group records, thread bindings and message hop depth
/// included), plus externalAgents / skills / plugins /
/// siteAdapterOverrides, which iOS does not have and exports empty
/// (desktop decodes them as required arrays, so they must exist).
///
/// Per Gregorious's standing decision, auto-approve mode and proxy
/// settings are local to each device: export always writes
/// autoApprove off and no proxyUrl, and import ignores both fields
/// even when a desktop backup carries them. Imported accounts
/// start with auto-approve OFF and no proxy, exactly like the
/// plain JSON import.
enum EncryptedBackup {

    enum BackupError: LocalizedError {
        case shortPassword
        case unsupportedFormat
        case corrupted
        case wrongPassword

        var errorDescription: String? {
            switch self {
            case .shortPassword:
                return L("The backup password must be at least 4 characters.")
            case .unsupportedFormat:
                return L("This is not a .musebackup file.")
            case .corrupted:
                return L("The backup file is corrupted.")
            case .wrongPassword:
                return L("Decryption failed: wrong password or corrupted file.")
            }
        }
    }

    struct ImportResult {
        var addedAccounts: [MuseAccount]
        var skippedAccounts: Int
        var totalCookies: Int
        var groups: [GroupChatGroup]
    }

    /// Cheap sniff for the file picker flow: does this data look
    /// like an encrypted envelope (vs the plain JSON backup)?
    static func isEncryptedBackup(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
            return false
        }
        return envelope.format == "muse-switcher-backup-v1"
    }

    static func exportData(
        accounts: [MuseAccount],
        groups: [GroupChatGroup],
        includeGroups: Bool,
        password: String
    ) throws -> Data {
        let pass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard pass.count >= 4 else { throw BackupError.shortPassword }

        let exportedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        var accountCookies: [String: [StoredCookie]] = [:]
        for account in accounts {
            accountCookies[account.id.uuidString] = account.cookies
        }
        let payload = Payload(
            version: 1,
            exportedAtMs: exportedAtMs,
            accounts: accounts.map { account in
                PayloadAccount(
                    id: account.id.uuidString,
                    alias: account.name,
                    email: account.email,
                    createdAtMs: Int64(account.createdAt.timeIntervalSince1970 * 1000),
                    authState: account.isLoggedIn ? "authenticated" : "unknown"
                )
            },
            accountCookies: accountCookies,
            groupChats: includeGroups ? groups.filter { !$0.isArchive }.map(payloadGroup(from:)) : [],
            externalAgents: [],
            skills: [],
            plugins: [],
            siteAdapterOverrides: []
        )

        var salt = Data(count: 16)
        let randomStatus = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, 16, buffer.baseAddress!)
        }
        guard randomStatus == errSecSuccess else { throw BackupError.corrupted }
        let iterations = 120_000
        let key = try pbkdf2Sha256(password: pass, salt: salt, iterations: iterations)
        let plaintext = try JSONEncoder().encode(payload)
        let nonce = AES.GCM.Nonce()
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
        let envelope = Envelope(
            format: "muse-switcher-backup-v1",
            kdf: "pbkdf2-sha256",
            iterations: iterations,
            salt: salt.base64EncodedString(),
            iv: Data(nonce).base64EncodedString(),
            tag: sealed.tag.base64EncodedString(),
            ciphertext: sealed.ciphertext.base64EncodedString(),
            exportedAtMs: exportedAtMs,
            summary: Envelope.Summary(
                accountCount: payload.accounts.count,
                cookieAccountCount: accountCookies.values.filter { !$0.isEmpty }.count,
                groupCount: payload.groupChats.count,
                skillCount: 0,
                pluginCount: 0
            )
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    /// Decrypts and converts a desktop-format payload. Accounts
    /// whose id, name or email already exist are skipped (the same
    /// dedup as the plain JSON import); new accounts keep the
    /// payload's UUID when it parses, so group members and a later
    /// desktop re-import still line up. Group member ids are
    /// remapped through skipped accounts to the existing account.
    static func importData(
        _ data: Data,
        password: String,
        existing: [MuseAccount]
    ) throws -> ImportResult {
        let pass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard pass.count >= 4 else { throw BackupError.shortPassword }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.format == "muse-switcher-backup-v1" else {
            throw BackupError.unsupportedFormat
        }
        guard let salt = Data(base64Encoded: envelope.salt),
              let iv = Data(base64Encoded: envelope.iv),
              let tag = Data(base64Encoded: envelope.tag),
              let ciphertext = Data(base64Encoded: envelope.ciphertext) else {
            throw BackupError.corrupted
        }
        let key = try pbkdf2Sha256(
            password: pass, salt: salt, iterations: max(10_000, envelope.iterations))
        let payload: Payload
        do {
            let box = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: iv), ciphertext: ciphertext, tag: tag)
            let plain = try AES.GCM.open(box, using: key)
            payload = try JSONDecoder().decode(Payload.self, from: plain)
        } catch {
            throw BackupError.wrongPassword
        }

        var added: [MuseAccount] = []
        var skipped = 0
        var totalCookies = 0
        // Keyed by the payload's account id string: desktop ids
        // are not guaranteed to be UUIDs.
        var idMap: [String: UUID] = [:]
        var knownIDs = Set(existing.map { $0.id })
        var knownNames = Set(existing.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() })
        var knownEmails = Set(existing.compactMap { $0.email?.trimmingCharacters(in: .whitespaces).lowercased() })
        for record in payload.accounts {
            let payloadID = UUID(uuidString: record.id)
            let nameKey = record.alias.trimmingCharacters(in: .whitespaces).lowercased()
            let emailKey = record.email?.trimmingCharacters(in: .whitespaces).lowercased()
            let duplicate = existing.first { account in
                (payloadID != nil && account.id == payloadID)
                    || account.name.trimmingCharacters(in: .whitespaces).lowercased() == nameKey
                    || (emailKey != nil
                        && account.email?.trimmingCharacters(in: .whitespaces).lowercased() == emailKey)
            } ?? added.first { account in
                (payloadID != nil && account.id == payloadID)
                    || account.name.trimmingCharacters(in: .whitespaces).lowercased() == nameKey
            }
            if let duplicate {
                skipped += 1
                idMap[record.id] = duplicate.id
                continue
            }
            if knownNames.contains(nameKey)
                || (emailKey != nil && knownEmails.contains(emailKey!)) {
                skipped += 1
                continue
            }
            let cookies = payload.accountCookies[record.id] ?? []
            let newID = (payloadID != nil && !knownIDs.contains(payloadID!))
                ? payloadID! : UUID()
            idMap[record.id] = newID
            knownIDs.insert(newID)
            knownNames.insert(nameKey)
            if let emailKey { knownEmails.insert(emailKey) }
            totalCookies += cookies.count
            added.append(MuseAccount(
                id: newID,
                name: record.alias,
                email: record.email,
                colorHex: accountPalette[(existing.count + added.count) % accountPalette.count],
                cookies: cookies,
                createdAt: record.createdAtMs.map {
                    Date(timeIntervalSince1970: TimeInterval($0) / 1000)
                } ?? Date()
            ))
        }

        let liveIDs = knownIDs
        let groups = payload.groupChats.compactMap { record in
            group(from: record, idMap: idMap, liveIDs: liveIDs)
        }
        return ImportResult(
            addedAccounts: added,
            skippedAccounts: skipped,
            totalCookies: totalCookies,
            groups: groups
        )
    }

    // MARK: - Key derivation (desktop-identical)

    private static func pbkdf2Sha256(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        var derived = Data(count: 32)
        let passwordData = Data(password.utf8)
        let status = derived.withUnsafeMutableBytes { outBuffer in
            salt.withUnsafeBytes { saltBuffer in
                passwordData.withUnsafeBytes { passwordBuffer in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBuffer.baseAddress?.assumingMemoryBound(to: Int8.self),
                        passwordData.count,
                        saltBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        outBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw BackupError.corrupted }
        return SymmetricKey(data: derived)
    }

    // MARK: - Group conversion

    private static func payloadGroup(from group: GroupChatGroup) -> PayloadGroup {
        PayloadGroup(
            id: group.id.uuidString,
            name: group.name,
            members: group.members.map {
                PayloadMemberKey(kind: "muse", id: $0.accountID.uuidString)
            },
            createdAtMs: Int64(group.createdAt.timeIntervalSince1970 * 1000),
            messages: group.messages.map { message in
                PayloadMessage(
                    id: message.id.uuidString,
                    role: message.isUser ? "user" : "assistant",
                    sender: message.accountID.map {
                        PayloadMemberKey(kind: "muse", id: $0.uuidString)
                    },
                    senderName: message.senderName,
                    content: message.content,
                    createdAtMs: Int64(message.date.timeIntervalSince1970 * 1000),
                    status: desktopStatus(message.status),
                    targets: message.targets.map {
                        PayloadMemberKey(kind: "muse", id: $0.uuidString)
                    },
                    error: message.error,
                    stageLabel: message.stageLabel,
                    hopDepth: message.hopDepth,
                    autoRoutedChannel: nil,
                    attachments: message.attachments?.map {
                        PayloadAttachment(id: $0.id.uuidString, kind: "image",
                                          mimeType: $0.mimeType, dataUrl: $0.dataUrl,
                                          name: $0.name, sizeBytes: nil)
                    },
                    quote: message.quoteSnippet.map {
                        PayloadQuote(messageId: message.quoteMessageID?.uuidString ?? "",
                                     senderName: message.quoteSenderName ?? "",
                                     snippet: $0)
                    }
                )
            },
            sharedContext: group.sharedContext,
            sharedSkills: group.skills.map {
                PayloadSharedSkill(
                    id: $0.id.uuidString,
                    name: $0.name,
                    description: $0.description,
                    content: $0.content,
                    enabled: $0.enabled,
                    globalSkillId: nil
                )
            },
            memberRoles: group.members.compactMap { member in
                guard let role = member.role,
                      !role.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return PayloadMemberRole(
                    member: PayloadMemberKey(kind: "muse", id: member.accountID.uuidString),
                    role: role
                )
            },
            workflowMode: group.workflowMode.rawValue,
            maxRelayHops: group.maxRelayHops,
            threadBindings: group.threadBindings.compactMap { binding in
                // Stored as "muse:<uuid>"; anything else is not a
                // member this device can route and does not ship.
                let parts = binding.member.split(separator: ":", maxSplits: 1)
                guard parts.count == 2, parts[0] == "muse" else { return nil }
                return PayloadThreadBinding(
                    member: PayloadMemberKey(kind: "muse", id: String(parts[1])),
                    threadUrl: binding.threadUrl,
                    updatedAtMs: binding.updatedAtMs
                )
            }
        )
    }

    private static func group(
        from record: PayloadGroup,
        idMap: [String: UUID],
        liveIDs: Set<UUID>
    ) -> GroupChatGroup? {
        func mappedID(_ key: PayloadMemberKey) -> UUID? {
            guard key.kind == "muse" else { return nil }
            if let mapped = idMap[key.id] {
                return liveIDs.contains(mapped) ? mapped : nil
            }
            guard let raw = UUID(uuidString: key.id), liveIDs.contains(raw) else {
                return nil
            }
            return raw
        }
        let rolesByMember = Dictionary(
            record.memberRoles.compactMap { entry -> (UUID, String)? in
                guard let id = mappedID(entry.member) else { return nil }
                return (id, entry.role)
            },
            uniquingKeysWith: { first, _ in first }
        )
        var seenMembers = Set<UUID>()
        let members = record.members.compactMap { key -> GroupChatMember? in
            guard let id = mappedID(key), seenMembers.insert(id).inserted else { return nil }
            return GroupChatMember(accountID: id, role: rolesByMember[id])
        }
        guard !members.isEmpty else { return nil }
        return GroupChatGroup(
            id: UUID(uuidString: record.id) ?? UUID(),
            name: record.name,
            members: members,
            sharedContext: record.sharedContext,
            skills: record.sharedSkills.map {
                GroupSharedSkill(
                    id: UUID(uuidString: $0.id) ?? UUID(),
                    name: $0.name,
                    description: $0.description,
                    content: $0.content,
                    enabled: $0.enabled
                )
            },
            workflowMode: GroupWorkflowMode(rawValue: record.workflowMode) ?? .parallel,
            maxRelayHops: max(1, min(3, record.maxRelayHops)),
            threadBindings: record.threadBindings.compactMap { binding in
                guard let id = mappedID(binding.member) else { return nil }
                return GroupThreadBinding(
                    member: "muse:\(id.uuidString)",
                    threadUrl: binding.threadUrl,
                    updatedAtMs: binding.updatedAtMs
                )
            },
            messages: record.messages.map { message in
                GroupChatMessage(
                    id: UUID(uuidString: message.id) ?? UUID(),
                    isUser: message.role == "user",
                    accountID: message.sender.flatMap { mappedID($0) },
                    senderName: message.senderName,
                    colorHex: nil,
                    content: message.content,
                    date: Date(timeIntervalSince1970: TimeInterval(message.createdAtMs) / 1000),
                    status: iosStatus(message.status),
                    targets: message.targets.compactMap { mappedID($0) },
                    error: message.error,
                    stageLabel: message.stageLabel,
                    hopDepth: message.hopDepth,
                    autoRouted: message.autoRoutedChannel != nil,
                    quoteMessageID: message.quote.flatMap { UUID(uuidString: $0.messageId) },
                    quoteSenderName: message.quote?.senderName,
                    quoteSnippet: message.quote?.snippet,
                    attachments: message.attachments?.map {
                        GroupChatAttachment(id: UUID(uuidString: $0.id) ?? UUID(),
                                            mimeType: $0.mimeType, dataUrl: $0.dataUrl,
                                            name: $0.name)
                    }
                )
            },
            createdAt: Date(timeIntervalSince1970: TimeInterval(record.createdAtMs) / 1000),
            isArchive: false
        )
    }

    private static func desktopStatus(_ status: GroupChatStatus) -> String {
        switch status {
        case .done: return "done"
        case .failed, .timedOut, .cancelled: return "error"
        case .stopped: return "stopped"
        case .needsLogin: return "needs_auth"
        case .queued, .preparing, .sending, .waiting: return "done"
        }
    }

    private static func iosStatus(_ status: String) -> GroupChatStatus {
        switch status {
        case "done": return .done
        case "error": return .failed
        case "needs_auth": return .needsLogin
        case "queued", "sending", "streaming": return .cancelled
        case "stopped": return .stopped
        default: return .done
        }
    }

    // MARK: - Wire format (desktop field names, tolerant decode)

    private struct Envelope: Codable {
        struct Summary: Codable {
            var accountCount: Int
            var cookieAccountCount: Int
            var groupCount: Int
            var skillCount: Int
            var pluginCount: Int

            init(accountCount: Int, cookieAccountCount: Int, groupCount: Int, skillCount: Int, pluginCount: Int) {
                self.accountCount = accountCount
                self.cookieAccountCount = cookieAccountCount
                self.groupCount = groupCount
                self.skillCount = skillCount
                self.pluginCount = pluginCount
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                accountCount = (try? container.decodeIfPresent(Int.self, forKey: .accountCount)) ?? 0
                cookieAccountCount = (try? container.decodeIfPresent(Int.self, forKey: .cookieAccountCount)) ?? 0
                groupCount = (try? container.decodeIfPresent(Int.self, forKey: .groupCount)) ?? 0
                skillCount = (try? container.decodeIfPresent(Int.self, forKey: .skillCount)) ?? 0
                pluginCount = (try? container.decodeIfPresent(Int.self, forKey: .pluginCount)) ?? 0
            }
        }

        var format: String
        var kdf: String
        var iterations: Int
        var salt: String
        var iv: String
        var tag: String
        var ciphertext: String
        var exportedAtMs: Int64
        var summary: Summary

        enum CodingKeys: String, CodingKey {
            case format, kdf, iterations, salt, iv, tag, ciphertext
            case exportedAtMs, createdAtMs, summary
        }

        init(format: String, kdf: String, iterations: Int, salt: String, iv: String,
             tag: String, ciphertext: String, exportedAtMs: Int64, summary: Summary) {
            self.format = format
            self.kdf = kdf
            self.iterations = iterations
            self.salt = salt
            self.iv = iv
            self.tag = tag
            self.ciphertext = ciphertext
            self.exportedAtMs = exportedAtMs
            self.summary = summary
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            format = try container.decode(String.self, forKey: .format)
            kdf = (try? container.decode(String.self, forKey: .kdf)) ?? "pbkdf2-sha256"
            iterations = (try? container.decode(Int.self, forKey: .iterations)) ?? 120_000
            salt = try container.decode(String.self, forKey: .salt)
            iv = try container.decode(String.self, forKey: .iv)
            tag = try container.decode(String.self, forKey: .tag)
            ciphertext = try container.decode(String.self, forKey: .ciphertext)
            exportedAtMs = (try? container.decode(Int64.self, forKey: .exportedAtMs))
                ?? (try? container.decode(Int64.self, forKey: .createdAtMs))
                ?? 0
            summary = (try? container.decode(Summary.self, forKey: .summary))
                ?? Summary(accountCount: 0, cookieAccountCount: 0, groupCount: 0, skillCount: 0, pluginCount: 0)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(format, forKey: .format)
            try container.encode(kdf, forKey: .kdf)
            try container.encode(iterations, forKey: .iterations)
            try container.encode(salt, forKey: .salt)
            try container.encode(iv, forKey: .iv)
            try container.encode(tag, forKey: .tag)
            try container.encode(ciphertext, forKey: .ciphertext)
            try container.encode(exportedAtMs, forKey: .exportedAtMs)
            try container.encode(summary, forKey: .summary)
        }
    }

    private struct Payload: Codable {
        var version: Int
        var exportedAtMs: Int64
        var accounts: [PayloadAccount]
        var accountCookies: [String: [StoredCookie]]
        var groupChats: [PayloadGroup]
        var externalAgents: [PayloadStub]
        var skills: [PayloadStub]
        var plugins: [PayloadStub]
        var siteAdapterOverrides: [PayloadStub]

        enum CodingKeys: String, CodingKey {
            case version, exportedAtMs, accounts, accountCookies, groupChats
            case externalAgents, skills, plugins, siteAdapterOverrides
        }

        init(version: Int, exportedAtMs: Int64, accounts: [PayloadAccount],
             accountCookies: [String: [StoredCookie]], groupChats: [PayloadGroup],
             externalAgents: [PayloadStub], skills: [PayloadStub],
             plugins: [PayloadStub], siteAdapterOverrides: [PayloadStub]) {
            self.version = version
            self.exportedAtMs = exportedAtMs
            self.accounts = accounts
            self.accountCookies = accountCookies
            self.groupChats = groupChats
            self.externalAgents = externalAgents
            self.skills = skills
            self.plugins = plugins
            self.siteAdapterOverrides = siteAdapterOverrides
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = (try? container.decodeIfPresent(Int.self, forKey: .version)) ?? 1
            exportedAtMs = (try? container.decodeIfPresent(Int64.self, forKey: .exportedAtMs)) ?? 0
            accounts = (try? container.decodeIfPresent([PayloadAccount].self, forKey: .accounts)) ?? []
            accountCookies = (try? container.decodeIfPresent(
                [String: [StoredCookie]].self, forKey: .accountCookies)) ?? [:]
            groupChats = (try? container.decodeIfPresent([PayloadGroup].self, forKey: .groupChats)) ?? []
            externalAgents = (try? container.decodeIfPresent([PayloadStub].self, forKey: .externalAgents)) ?? []
            skills = (try? container.decodeIfPresent([PayloadStub].self, forKey: .skills)) ?? []
            plugins = (try? container.decodeIfPresent([PayloadStub].self, forKey: .plugins)) ?? []
            siteAdapterOverrides = (try? container.decodeIfPresent(
                [PayloadStub].self, forKey: .siteAdapterOverrides)) ?? []
        }
    }

    /// Placeholder for payload sections iOS does not model: extra
    /// keys are ignored on decode, and export writes empty arrays.
    private struct PayloadStub: Codable {
        var id: String?
    }

    /// Desktop `MuseAccountRecord`. Export writes every field
    /// desktop's decoder reads; import only needs id/alias/email
    /// and deliberately ignores proxyUrl and the auto-approve
    /// fields (local per device).
    private struct PayloadAccount: Codable {
        var id: String
        var alias: String
        var email: String?
        var displayName: String?
        var note: String
        var createdAtMs: Int64?
        var autoAlias: Bool
        var proxyUrl: String?
        var timezone: String?
        var avatarUrl: String?
        var quotaText: String?
        var quotaPercent: Int?
        var authState: String
        var cookieExpiresAtMs: Int64?
        var cookieSessionOnly: Bool
        var lastSyncedAtMs: Int64?
        var pinned: Bool
        var tags: [String]
        var emailLocked: Bool
        var autoApprove: Bool
        var autoApproveMode: String
        var dataStoreId: String?

        init(id: String, alias: String, email: String?, createdAtMs: Int64, authState: String) {
            self.id = id
            self.alias = alias
            self.email = email
            self.displayName = nil
            self.note = ""
            self.createdAtMs = createdAtMs
            self.autoAlias = false
            self.proxyUrl = nil
            self.timezone = nil
            self.avatarUrl = nil
            self.quotaText = nil
            self.quotaPercent = nil
            self.authState = authState
            self.cookieExpiresAtMs = nil
            self.cookieSessionOnly = false
            self.lastSyncedAtMs = nil
            self.pinned = false
            self.tags = []
            self.emailLocked = false
            self.autoApprove = false
            self.autoApproveMode = "off"
            self.dataStoreId = nil
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            alias = (try? container.decode(String.self, forKey: .alias)) ?? "Account"
            email = try container.decodeIfPresent(String.self, forKey: .email)
            displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
            note = (try? container.decodeIfPresent(String.self, forKey: .note)) ?? ""
            createdAtMs = try container.decodeIfPresent(Int64.self, forKey: .createdAtMs)
            autoAlias = (try? container.decodeIfPresent(Bool.self, forKey: .autoAlias)) ?? false
            proxyUrl = try container.decodeIfPresent(String.self, forKey: .proxyUrl)
            timezone = try container.decodeIfPresent(String.self, forKey: .timezone)
            avatarUrl = try container.decodeIfPresent(String.self, forKey: .avatarUrl)
            quotaText = try container.decodeIfPresent(String.self, forKey: .quotaText)
            quotaPercent = try container.decodeIfPresent(Int.self, forKey: .quotaPercent)
            authState = (try? container.decodeIfPresent(String.self, forKey: .authState)) ?? "unknown"
            cookieExpiresAtMs = try container.decodeIfPresent(Int64.self, forKey: .cookieExpiresAtMs)
            cookieSessionOnly = (try? container.decodeIfPresent(Bool.self, forKey: .cookieSessionOnly)) ?? false
            lastSyncedAtMs = try container.decodeIfPresent(Int64.self, forKey: .lastSyncedAtMs)
            pinned = (try? container.decodeIfPresent(Bool.self, forKey: .pinned)) ?? false
            tags = (try? container.decodeIfPresent([String].self, forKey: .tags)) ?? []
            emailLocked = (try? container.decodeIfPresent(Bool.self, forKey: .emailLocked)) ?? false
            autoApprove = false
            autoApproveMode = "off"
            dataStoreId = nil
        }
    }

    private struct PayloadMemberKey: Codable {
        var kind: String
        var id: String
    }

    private struct PayloadMemberRole: Codable {
        var member: PayloadMemberKey
        var role: String
    }

    private struct PayloadSharedSkill: Codable {
        var id: String
        var name: String
        var description: String
        var content: String
        var enabled: Bool
        var globalSkillId: String?

        enum CodingKeys: String, CodingKey {
            case id, name, description, content, enabled, globalSkillId
        }

        init(id: String, name: String, description: String, content: String,
             enabled: Bool, globalSkillId: String?) {
            self.id = id
            self.name = name
            self.description = description
            self.content = content
            self.enabled = enabled
            self.globalSkillId = globalSkillId
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
            name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
            description = (try? container.decodeIfPresent(String.self, forKey: .description)) ?? ""
            content = (try? container.decodeIfPresent(String.self, forKey: .content)) ?? ""
            enabled = (try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
            globalSkillId = try container.decodeIfPresent(String.self, forKey: .globalSkillId)
        }
    }

    private struct PayloadMessage: Codable {
        var id: String
        var role: String
        var sender: PayloadMemberKey?
        var senderName: String
        var content: String
        var createdAtMs: Int64
        var status: String
        var targets: [PayloadMemberKey]
        var error: String?
        var stageLabel: String?
        var hopDepth: Int?
        var autoRoutedChannel: String?
        var attachments: [PayloadAttachment]?
        var quote: PayloadQuote?

        enum CodingKeys: String, CodingKey {
            case id, role, sender, senderName, content, createdAtMs, status
            case targets, error, stageLabel, hopDepth, autoRoutedChannel
            case attachments, quote
        }

        init(id: String, role: String, sender: PayloadMemberKey?, senderName: String,
             content: String, createdAtMs: Int64, status: String,
             targets: [PayloadMemberKey], error: String?, stageLabel: String?,
             hopDepth: Int?, autoRoutedChannel: String?,
             attachments: [PayloadAttachment]? = nil, quote: PayloadQuote? = nil) {
            self.id = id
            self.role = role
            self.sender = sender
            self.senderName = senderName
            self.content = content
            self.createdAtMs = createdAtMs
            self.status = status
            self.targets = targets
            self.error = error
            self.stageLabel = stageLabel
            self.hopDepth = hopDepth
            self.autoRoutedChannel = autoRoutedChannel
            self.attachments = attachments
            self.quote = quote
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
            role = (try? container.decodeIfPresent(String.self, forKey: .role)) ?? "assistant"
            sender = try container.decodeIfPresent(PayloadMemberKey.self, forKey: .sender)
            senderName = (try? container.decodeIfPresent(String.self, forKey: .senderName)) ?? ""
            content = (try? container.decodeIfPresent(String.self, forKey: .content)) ?? ""
            createdAtMs = (try? container.decodeIfPresent(Int64.self, forKey: .createdAtMs)) ?? 0
            status = (try? container.decodeIfPresent(String.self, forKey: .status)) ?? "done"
            targets = (try? container.decodeIfPresent([PayloadMemberKey].self, forKey: .targets)) ?? []
            error = try container.decodeIfPresent(String.self, forKey: .error)
            stageLabel = try container.decodeIfPresent(String.self, forKey: .stageLabel)
            hopDepth = try container.decodeIfPresent(Int.self, forKey: .hopDepth)
            autoRoutedChannel = try container.decodeIfPresent(String.self, forKey: .autoRoutedChannel)
            attachments = try container.decodeIfPresent([PayloadAttachment].self, forKey: .attachments)
            quote = try container.decodeIfPresent(PayloadQuote.self, forKey: .quote)
        }
    }

    private struct PayloadAttachment: Codable {
        var id: String
        var kind: String?
        var mimeType: String
        var dataUrl: String
        var name: String?
        var sizeBytes: Int?
    }

    private struct PayloadQuote: Codable {
        var messageId: String
        var senderName: String
        var snippet: String
    }

    private struct PayloadThreadBinding: Codable {
        var member: PayloadMemberKey
        var threadUrl: String
        var updatedAtMs: Int64
    }

    /// Desktop `GroupChatRecord`, thread bindings included: a group
    /// imported from desktop keeps routing each member to its
    /// dedicated thread on iOS too.
    private struct PayloadGroup: Codable {
        var id: String
        var name: String
        var members: [PayloadMemberKey]
        var createdAtMs: Int64
        var messages: [PayloadMessage]
        var sharedContext: String
        var sharedSkills: [PayloadSharedSkill]
        var memberRoles: [PayloadMemberRole]
        var workflowMode: String
        var maxRelayHops: Int
        var threadBindings: [PayloadThreadBinding]

        enum CodingKeys: String, CodingKey {
            case id, name, members, createdAtMs, messages, sharedContext
            case sharedSkills, memberRoles, workflowMode, maxRelayHops, threadBindings
        }

        init(id: String, name: String, members: [PayloadMemberKey], createdAtMs: Int64,
             messages: [PayloadMessage], sharedContext: String,
             sharedSkills: [PayloadSharedSkill], memberRoles: [PayloadMemberRole],
             workflowMode: String, maxRelayHops: Int,
             threadBindings: [PayloadThreadBinding]) {
            self.id = id
            self.name = name
            self.members = members
            self.createdAtMs = createdAtMs
            self.messages = messages
            self.sharedContext = sharedContext
            self.sharedSkills = sharedSkills
            self.memberRoles = memberRoles
            self.workflowMode = workflowMode
            self.maxRelayHops = maxRelayHops
            self.threadBindings = threadBindings
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? id
            members = (try? container.decodeIfPresent([PayloadMemberKey].self, forKey: .members)) ?? []
            createdAtMs = (try? container.decodeIfPresent(Int64.self, forKey: .createdAtMs)) ?? 0
            messages = (try? container.decodeIfPresent([PayloadMessage].self, forKey: .messages)) ?? []
            sharedContext = (try? container.decodeIfPresent(String.self, forKey: .sharedContext)) ?? ""
            sharedSkills = (try? container.decodeIfPresent([PayloadSharedSkill].self, forKey: .sharedSkills)) ?? []
            memberRoles = (try? container.decodeIfPresent([PayloadMemberRole].self, forKey: .memberRoles)) ?? []
            workflowMode = (try? container.decodeIfPresent(String.self, forKey: .workflowMode)) ?? "parallel"
            maxRelayHops = (try? container.decodeIfPresent(Int.self, forKey: .maxRelayHops)) ?? 2
            threadBindings = (try? container.decodeIfPresent(
                [PayloadThreadBinding].self, forKey: .threadBindings)) ?? []
        }
    }
}
