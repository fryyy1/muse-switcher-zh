import Foundation
import Combine

/// Persistent groups on disk: Application Support/group-chats-v2.json,
/// `{ "version": 2, "groups": [...] }`, written atomically with the
/// default JSON coder (dates as numbers, same as accounts.json and the
/// old history). A separate file from accounts.json on purpose — a
/// transcript problem must never be able to take the logins with it.
/// Prompts, replies, names and times only; never cookies or tokens.
///
/// The first group-chat build kept a flat list of finished sessions in
/// group-chats.json. The first time this store runs without a v2 file,
/// that history becomes one archived group, "Previous sessions", so
/// nothing the user already had disappears in the upgrade. The old file
/// is left exactly where it is.
///
/// Limits are desktop's (AppController.swift createGroupChat /
/// updateGroupChat / updateGroupKnowledge): names trimmed and cut to 32
/// characters, relay hops clamped to 1-3, shared context capped at 8000
/// characters. They are enforced in `createGroup` and `updateGroup`
/// only — `mutateGroup` is the engine's hot path while replies stream
/// in, and it must not second-guess what the engine writes (desktop's
/// append-a-summary path, for one, keeps the LAST 8000 characters of
/// the context, not the first).
@MainActor
final class GroupChatStore: ObservableObject {
    /// One store for the Sesi tab and for backup import/export,
    /// so an imported group shows up without an app restart.
    static let shared = GroupChatStore()

    @Published private(set) var groups: [GroupChatGroup] = []

    private let fileURL: URL
    private let legacyURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.fileURL = support.appendingPathComponent("group-chats-v2.json")
        self.legacyURL = support.appendingPathComponent("group-chats.json")
        load()
    }

    func group(id: UUID) -> GroupChatGroup? {
        groups.first { $0.id == id }
    }

    /// A new group at the end of the list, desktop's defaults (parallel,
    /// 2 relay hops, no knowledge yet). Desktop throws on an empty name;
    /// this cannot, so a blank name becomes "Group chat" — the UI is
    /// expected to ask properly, this is only the floor. Duplicate
    /// member IDs collapse, order kept.
    @discardableResult
    func createGroup(name: String, memberIDs: [UUID]) -> GroupChatGroup {
        var seen = Set<UUID>()
        let unique = memberIDs.filter { seen.insert($0).inserted }
        let group = GroupChatGroup(
            name: Self.cleanedName(name) ?? "Group chat",
            members: unique.map { GroupChatMember(accountID: $0) }
        )
        groups.append(group)
        save()
        return group
    }

    /// Replaces the group with the same ID, limits enforced. A blank
    /// name keeps the name already stored rather than wiping it.
    /// Unknown ID: nothing happens — creating is `createGroup`'s job,
    /// and silently resurrecting a deleted group would be worse.
    func updateGroup(_ group: GroupChatGroup) {
        guard let index = groups.firstIndex(where: { $0.id == group.id }) else { return }
        var cleaned = group
        cleaned.name = Self.cleanedName(group.name) ?? groups[index].name
        cleaned.maxRelayHops = max(1, min(3, group.maxRelayHops))
        cleaned.sharedContext = String(group.sharedContext.prefix(8000))
        groups[index] = cleaned
        save()
    }

    /// Merges groups restored from an encrypted backup: a group
    /// whose id already exists is skipped, never overwritten, so
    /// importing the same file twice changes nothing. Returns how
    /// many groups were added.
    @discardableResult
    func importGroups(_ imported: [GroupChatGroup]) -> Int {
        var added = 0
        for group in imported where !groups.contains(where: { $0.id == group.id }) {
            var cleaned = group
            cleaned.name = Self.cleanedName(group.name) ?? "Group chat"
            cleaned.maxRelayHops = max(1, min(3, group.maxRelayHops))
            cleaned.sharedContext = String(group.sharedContext.prefix(8000))
            groups.append(cleaned)
            added += 1
        }
        if added > 0 { save() }
        return added
    }

    func deleteGroup(id: UUID) {
        groups.removeAll { $0.id == id }
        save()
    }

    /// In-place change, for the engine: appending messages, streaming a
    /// reply into one, flipping a status. `persist: false` updates the
    /// published state without touching the disk — a reply that changes
    /// every poll must not rewrite the whole file every poll; the engine
    /// persists when a message reaches a terminal state. Unknown ID
    /// (the group was deleted mid-round): nothing happens.
    func mutateGroup(id: UUID, persist: Bool = true, _ change: (inout GroupChatGroup) -> Void) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        change(&groups[index])
        if persist { save() }
    }

    /// Writes the whole file now, atomically.
    func save() {
        guard let data = try? JSONEncoder().encode(StoredGroups(version: 2, groups: groups)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func cleanedName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(32))
    }

    // MARK: - Loading and the one-time migration

    private struct StoredGroups: Codable {
        var version: Int
        var groups: [GroupChatGroup]
    }

    private func load() {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            if let data = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode(StoredGroups.self, from: data) {
                groups = decoded.groups
            } else {
                // Present but unreadable. Never just start empty over
                // it: the next save would destroy whatever might still
                // be recoverable. Move it aside, start clean, and do
                // NOT re-run the legacy migration — the archive group
                // was already made once, and a second copy appearing
                // out of nowhere would be its own bug.
                let stamp = Int(Date().timeIntervalSince1970)
                let aside = fileURL.deletingLastPathComponent()
                    .appendingPathComponent("group-chats-v2.unreadable-\(stamp).json")
                try? FileManager.default.moveItem(at: fileURL, to: aside)
                groups = []
            }
            return
        }
        // No v2 file yet: first run of this build. Bring the old flat
        // session history across if there is any, and write v2 straight
        // away so the migration can never run twice (deleting the
        // archive group later must stay deleted).
        if let archive = Self.migratedArchive(from: legacyURL) {
            groups = [archive]
            save()
        }
    }

    /// The old build's history entry, decoded with deliberately loose
    /// types of our own: status as a plain string and IDs as strings, so
    /// one value this build does not recognise cannot fail the whole
    /// file and lose every session with it.
    private struct LegacyEntry: Decodable {
        struct Result: Decodable {
            var accountID: String?
            var accountName: String
            var status: String
            var text: String
            var error: String?
        }

        var id: String?
        var date: Date
        var prompt: String
        var results: [Result]
    }

    /// One archived group holding every old session, oldest first (the
    /// old file is newest-first): each session becomes the user's prompt
    /// plus one message per account that was asked, partial replies and
    /// errors included. Members are the accounts that appear, in order
    /// of first appearance — some may since have been deleted, which is
    /// fine, the messages carry their own names. Nil when there is no
    /// old file, it cannot be read, or it holds no sessions.
    private static func migratedArchive(from url: URL) -> GroupChatGroup? {
        guard let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([LegacyEntry].self, from: data),
              !entries.isEmpty else { return nil }

        let ordered = entries.sorted { $0.date < $1.date }
        var members: [GroupChatMember] = []
        var messages: [GroupChatMessage] = []

        for entry in ordered {
            var targets: [UUID] = []
            for result in entry.results {
                guard let raw = result.accountID, let accountID = UUID(uuidString: raw) else { continue }
                if !targets.contains(accountID) { targets.append(accountID) }
                if !members.contains(where: { $0.accountID == accountID }) {
                    members.append(GroupChatMember(accountID: accountID))
                }
            }
            messages.append(GroupChatMessage(
                isUser: true,
                senderName: "Me",
                content: entry.prompt,
                date: entry.date,
                status: .done,
                targets: targets
            ))
            for result in entry.results {
                messages.append(GroupChatMessage(
                    isUser: false,
                    accountID: result.accountID.flatMap { UUID(uuidString: $0) },
                    senderName: result.accountName,
                    content: result.text,
                    date: entry.date,
                    status: migratedStatus(result.status, text: result.text),
                    error: result.error
                ))
            }
        }

        return GroupChatGroup(
            name: "Previous sessions",
            members: members,
            messages: messages,
            createdAt: ordered[0].date,
            isArchive: true
        )
    }

    /// Old status strings are this enum's raw values minus `queued`, so
    /// most map straight across. A session still marked preparing /
    /// sending / waiting in a history file ended long ago whatever it
    /// says, so it lands as cancelled instead of spinning forever in an
    /// archive. Anything unrecognised is done if a reply survived,
    /// failed if not.
    private static func migratedStatus(_ raw: String, text: String) -> GroupChatStatus {
        guard let status = GroupChatStatus(rawValue: raw) else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .failed : .done
        }
        return status.isTerminal ? status : .cancelled
    }
}
