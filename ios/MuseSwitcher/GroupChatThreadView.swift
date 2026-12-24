import SwiftUI
import UIKit
import PhotosUI

/// One group chat, as an actual chat: the feed flows oldest to newest, the
/// composer sits at the bottom with the desktop's target chips above it
/// ("@All members", "@Muse auto-select", one chip per member), and typing
/// "@" opens a mention picker — the one place this deliberately beats the
/// desktop, which has no autocomplete at all and makes you spell member
/// names from memory.
///
/// Parity notes, where they are not obvious:
/// - Chips are state, not text. Tapping "@Fallahi" selects a target; it
///   never inserts anything into the draft. The selection survives sending
///   (desktop keeps it too) and only resets when the group changes.
/// - Mentions typed in the text are the other targeting route, exactly as
///   on desktop; the picker just spells them for you, spaces and all.
/// - One deliberate fix over desktop: a send that fails keeps the draft.
///   The desktop clears the box before it knows whether the send worked.
///
/// The view owns no group data. Every render re-reads the group from the
/// store, so engine updates stream straight into the feed, a group deleted
/// underneath us becomes an empty state instead of a crash, and the few
/// writes made here (mode, shared context) start from a fresh copy read in
/// the same synchronous step — never a stale one that could clobber a
/// reply the engine just stored.
struct GroupChatThreadView: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let groupID: UUID
    @ObservedObject var engine: GroupChatEngine
    @ObservedObject var groupStore: GroupChatStore
    let onContinue: (UUID) -> Void

    @EnvironmentObject private var store: AccountStore
    @State private var draft: String = ""
    @State private var chipTargetIDs: [UUID] = []
    @State private var autoClaude: Bool = false
    @State private var pinnedToBottom: Bool = true
    @State private var notice: String?
    @State private var showingInfo: Bool = false
    @State private var showingAlert: Bool = false
    @State private var alertTitle: String = ""
    @State private var alertText: String = ""
    @FocusState private var composerFocused: Bool
    @State private var discussionRounds: Int = 1
    @State private var quoteMessage: GroupChatMessage?
    @State private var pendingAttachments: [GroupChatAttachment] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var shareFile: ShareFileItem?
    @State private var searchText: String = ""
    @State private var compareView: Bool = false
    @State private var adoptedIDs: Set<UUID> = []

    private static let bottomID = "group-thread-bottom"
    private static let allModes: [GroupWorkflowMode] = [.parallel, .review, .a2aRelay, .commander]

    var body: some View {
        Group {
            if let group = groupStore.group(id: groupID) {
                thread(group)
            } else {
                // Deleted from another screen (or a stale navigation
                // path). Nothing to show, and nothing to crash over.
                ContentUnavailableView(
                    L("Group no longer exists"),
                    systemImage: "person.2.slash",
                    description: Text(L("It may have been deleted. Go back to see your other group chats."))
                )
            }
        }
        .alert(alertTitle, isPresented: $showingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertText)
        }
        .sheet(isPresented: $showingInfo) {
            GroupChatInfoSheet()
        }
        .sheet(item: $shareFile) { item in
            ShareSheet(items: [item.url])
        }
    }

    // MARK: - Derived state

    private var isRunningThisGroup: Bool {
        engine.isRunning && engine.runningGroupID == groupID
    }

    private var isRunningOtherGroup: Bool {
        engine.isRunning && engine.runningGroupID != groupID
    }

    /// Members whose account still exists, in group order. Missing members
    /// keep their old messages (snapshot avatar) but get no chip and no
    /// mention entry — you cannot send to an account that is gone.
    private func aliveMembers(_ group: GroupChatGroup) -> [AliveMember] {
        group.members.compactMap { member in
            store.account(id: member.accountID).map { AliveMember(member: member, account: $0) }
        }
    }

    // MARK: - Thread

    private func thread(_ group: GroupChatGroup) -> some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if !group.isArchive {
                    modeBar(group)
                }
                if !group.messages.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(L("Search messages"), text: $searchText)
                            .textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    .padding(.horizontal, 16).padding(.top, 8)
                }
                feed(group, proxy: proxy)
                if group.isArchive {
                    archiveBar
                } else {
                    composer(group)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(group.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        if !group.isArchive {
                            Button {
                                saveThisRound(group)
                            } label: {
                                Label(L("Save this round"), systemImage: "pin")
                            }
                            .disabled(GroupChatLogic.summarizeLatestRound(messages: group.messages) == nil)
                        }
                        if !group.messages.isEmpty {
                            Button {
                                sharePNG(group, latestRoundOnly: true)
                            } label: {
                                Label(L("Share latest round as PNG"), systemImage: "photo")
                            }
                            Button {
                                sharePNG(group, latestRoundOnly: false)
                            } label: {
                                Label(L("Share all as long PNG"), systemImage: "photo.stack")
                            }
                        }
                        if !group.isArchive {
                            Menu {
                                ForEach(GroupTemplates.all) { template in
                                    Button {
                                        applyTemplate(template)
                                    } label: {
                                        Text(template.name(appLanguage))
                                    }
                                }
                            } label: {
                                Label(L("Apply scenario template"), systemImage: "rectangle.stack")
                            }
                        }
                        if !group.messages.isEmpty {
                            Button {
                                compareView.toggle()
                            } label: {
                                Label(L(compareView ? "List view" : "Compare view"), systemImage: "rectangle.split.2x1")
                            }
                            Button {
                                exportMarkdown(group)
                            } label: {
                                Label(L("Export as Markdown"), systemImage: "doc.text")
                            }
                        }
                        Button {
                            showingInfo = true
                        } label: {
                            Label(L("How group chats work"), systemImage: "info.circle")
                        }
                    } label: {
                        Label(L("More"), systemImage: "ellipsis.circle")
                    }
                }
            }
            .onAppear {
                pruneChips(group)
            }
            .onChange(of: groupID) { _, _ in
                // A different group is a different conversation: targets,
                // draft and scroll pin all start over.
                chipTargetIDs = []
                autoClaude = false
                draft = ""
                notice = nil
                pinnedToBottom = true
            }
            .onChange(of: group.members.map(\.accountID)) { _, memberIDs in
                chipTargetIDs = chipTargetIDs.filter { memberIDs.contains($0) }
            }
            .onChange(of: group.messages.count) { _, _ in
                // Follow new messages when the user is at the bottom, and
                // always follow their own — sending from halfway up the
                // history should still show what you just sent.
                let lastIsMine = groupStore.group(id: groupID)?.messages.last?.isUser ?? false
                if pinnedToBottom || lastIsMine {
                    pinnedToBottom = true
                    scrollToBottom(proxy, animated: true)
                }
            }
            .onChange(of: streamFingerprint(group)) { _, _ in
                // Replies growing in place. No animation: animating every
                // streamed chunk reads as jitter, not smoothness.
                if pinnedToBottom {
                    scrollToBottom(proxy, animated: false)
                }
            }
        }
    }

    /// Cheap "something in the feed changed size" signal: content and
    /// progress lengths plus status words, so a reply streaming in, a
    /// status flipping to done, or a progress line appearing all count.
    /// `utf8.count` on purpose — `String.count` walks the whole string,
    /// and this runs on every render of a feed full of long replies.
    private func streamFingerprint(_ group: GroupChatGroup) -> Int {
        let messages = group.messages.reduce(0) { total, message in
            total + message.content.utf8.count + message.status.label.utf8.count
        }
        let progress = engine.progressByMessage.values.reduce(0) { $0 + $1.utf8.count }
        return messages + progress
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        // One beat for the new content to lay out; scrolling in the same
        // render that added it lands at the old bottom.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            if animated {
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
        }
    }

    // MARK: - Mode bar

    /// Desktop's workflow bar, shrunk to one row: the mode (and hop limit
    /// for A2A) behind a menu, its one-line explanation under it, member
    /// count on the right. The editor can set the same things; this is the
    /// quick switch, and it writes through the store the same way.
    private func modeBar(_ group: GroupChatGroup) -> some View {
        let missing = group.members.count - aliveMembers(group).count
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Menu {
                    Section {
                        ForEach(Self.allModes, id: \.self) { mode in
                            Button {
                                setMode(mode)
                            } label: {
                                if mode == group.workflowMode {
                                    Label(L(mode.label), systemImage: "checkmark")
                                } else {
                                    Text(L(mode.label))
                                }
                            }
                        }
                    } header: {
                        Text(L("Collaboration mode"))
                    }
                    if group.workflowMode == .a2aRelay {
                        Section {
                            ForEach(1...3, id: \.self) { hops in
                                Button {
                                    setMaxRelayHops(hops)
                                } label: {
                                    if hops == group.maxRelayHops {
                                        Label(hops == 1 ? L("1 hop") : String(format: L("%@ hops"), "\(hops)"), systemImage: "checkmark")
                                    } else {
                                        Text(hops == 1 ? L("1 hop") : String(format: L("%@ hops"), "\(hops)"))
                                    }
                                }
                            }
                        } header: {
                            Text(L("Handoff limit"))
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: modeIcon(group.workflowMode))
                        Text(modeTitle(group))
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                    .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                }
                .disabled(isRunningThisGroup)
                .accessibilityLabel(String(format: L("Collaboration mode: %@"), modeTitle(group)))

                Spacer(minLength: 8)

                Text(missing > 0
                     ? String(format: L("%@ members · %@ missing"), "\(group.members.count)", "\(missing)")
                     : String(format: L("%@ members"), "\(group.members.count)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(missing > 0 ? Color.orange : Color.secondary)
                    .lineLimit(1)

                Button {
                    showingInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(L("How group chats work"))
            }
            Text(modeHint(group.workflowMode))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func modeTitle(_ group: GroupChatGroup) -> String {
        group.workflowMode == .a2aRelay
            ? "\(L(group.workflowMode.label)) · \(String(format: L("%@ hops"), "\(group.maxRelayHops)"))"
            : L(group.workflowMode.label)
    }

    private func modeIcon(_ mode: GroupWorkflowMode) -> String {
        switch mode {
        case .parallel: return "person.2"
        case .review: return "checklist"
        case .a2aRelay: return "arrow.left.arrow.right"
        case .commander: return "person.badge.shield.checkmark"
        }
    }

    private func modeHint(_ mode: GroupWorkflowMode) -> String {
        switch mode {
        case .parallel:
            return L("All target members respond in parallel.")
        case .review:
            return L("First member drafts → middle members cross-review → last member finalizes.")
        case .a2aRelay:
            return L("Members can @ another member in a reply to hand off automatically. Target one member to start a relay — @all leaves nobody to hand off to.")
        case .commander:
            return L("First target is commander: it assigns sub-tasks, the rest execute in parallel, then the commander synthesizes. Member order matters.")
        }
    }

    // MARK: - Feed

    private func feed(_ group: GroupChatGroup, proxy: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if group.messages.isEmpty {
                    emptyState(group)
                } else if compareView {
                    compareFeed(group)
                } else {
                    ForEach(visibleMessages(group)) { message in
                        GroupMessageRow(
                            message: message,
                            account: message.accountID.flatMap { store.account(id: $0) },
                            targetSummary: targetSummary(for: message, in: group),
                            progress: engine.progressByMessage[message.id],
                            isArchive: group.isArchive,
                            isEngineRunning: engine.isRunning,
                            onContinue: onContinue,
                            onSaveContext: { saveContext(message) },
                            onRetry: { retry(message) },
                            onQuote: group.isArchive ? nil : { quoteMessage = message; composerFocused = true },
                            isAdopted: adoptedIDs.contains(message.id),
                            onAdopt: group.isArchive ? nil : { adopt(message) }
                        )
                        .id(message.id)
                    }
                }
                // The bottom sentinel: scroll target, and the signal that
                // the user came back down. Unpinning is left to the drag
                // gesture below, because this view also disappears when a
                // streaming reply pushes it off screen — and that is
                // exactly when we must NOT stop following.
                Color.clear
                    .frame(height: 1)
                    .id(Self.bottomID)
                    .onAppear { pinnedToBottom = true }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .simultaneousGesture(
            // Finger travelling down = reading older messages. From that
            // moment the feed stops chasing the bottom until the user
            // scrolls back down or taps the jump button.
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    if value.translation.height > 24 {
                        pinnedToBottom = false
                    }
                }
        )
        .overlay(alignment: .bottomTrailing) {
            if !pinnedToBottom && !group.messages.isEmpty {
                Button {
                    pinnedToBottom = true
                    scrollToBottom(proxy, animated: true)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(.regularMaterial))
                        .overlay(Circle().stroke(Color.primary.opacity(0.1), lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
                }
                .padding(14)
                .accessibilityLabel(L("Jump to latest message"))
            }
        }
    }

    private func visibleMessages(_ group: GroupChatGroup) -> [GroupChatMessage] {
        var msgs = group.messages
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            msgs = msgs.filter {
                $0.content.lowercased().contains(q) || $0.senderName.lowercased().contains(q)
            }
        }
        return msgs
    }


    /// Compare view: each round's replies as side-by-side columns you
    /// swipe horizontally (a phone cannot honestly fit two full replies
    /// at once), Adopt prominent on every column. Never blank: a round
    /// with no replies, or a search with no matches, says so explicitly
    /// instead of the feed silently vanishing.
    @ViewBuilder
    private func compareFeed(_ group: GroupChatGroup) -> some View {
        let turns = compareTurns(group)
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Compare view — replies side by side"))
                .font(.subheadline.weight(.bold))
            Text(L("Swipe sideways to see every reply. Tap Adopt to make one the shared baseline for the next round."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor.opacity(0.4), lineWidth: 1))

        if !turns.contains(where: { !$0.replies.isEmpty }) {
            VStack(spacing: 6) {
                Image(systemName: "rectangle.split.2x1")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? L("No member replies yet. Send a question and replies will appear side by side here.")
                     : L("No replies match the search. Clear the search to see replies side by side."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else {
            ForEach(turns) { turn in
                if let user = turn.userMessage {
                    messageRow(user, group: group)
                }
                if turn.replies.isEmpty {
                    Text(L("Waiting for member replies…"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(turn.replies) { message in
                                messageRow(message, group: group, isCompare: true)
                                    .frame(width: 300)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollClipDisabled()
                }
            }
        }
    }

    private struct CompareTurn: Identifiable {
        let id: UUID
        var userMessage: GroupChatMessage?
        var replies: [GroupChatMessage]
    }

    private func compareTurns(_ group: GroupChatGroup) -> [CompareTurn] {
        var turns: [CompareTurn] = []
        for message in visibleMessages(group) {
            if message.isUser {
                turns.append(CompareTurn(id: message.id, userMessage: message, replies: []))
            } else if turns.isEmpty {
                turns.append(CompareTurn(id: message.id, userMessage: nil, replies: [message]))
            } else {
                turns[turns.count - 1].replies.append(message)
            }
        }
        return turns
    }

    private func messageRow(_ message: GroupChatMessage, group: GroupChatGroup, isCompare: Bool = false) -> some View {
        GroupMessageRow(
            message: message,
            account: message.accountID.flatMap { store.account(id: $0) },
            targetSummary: targetSummary(for: message, in: group),
            progress: engine.progressByMessage[message.id],
            isArchive: group.isArchive,
            isEngineRunning: engine.isRunning,
            onContinue: onContinue,
            onSaveContext: { saveContext(message) },
            onRetry: { retry(message) },
            onQuote: group.isArchive ? nil : { quoteMessage = message; composerFocused = true },
            isAdopted: adoptedIDs.contains(message.id),
            onAdopt: group.isArchive ? nil : { adopt(message) },
            isCompare: isCompare
        )
    }

    private func adopt(_ message: GroupChatMessage) {
        guard !adoptedIDs.contains(message.id), !message.content.isEmpty else { return }
        adoptedIDs.insert(message.id)
        let baseline = L("Adopted baseline")
        let excerpt = String(message.content.prefix(1200))
        appendSharedContext("[\(baseline) · \(message.senderName)] \(excerpt)")
    }

    private func exportMarkdown(_ group: GroupChatGroup) {
        var md = "# \(group.name)\n\n"
        for message in group.messages {
            md += "## \(message.senderName)\n\n\(message.content)\n\n"
        }
        let name = group.name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name).md")
        do {
            try md.write(to: url, atomically: true, encoding: .utf8)
            shareFile = ShareFileItem(url: url)
        } catch {
            showNotice(L("Export failed"))
        }
    }

    private func emptyState(_ group: GroupChatGroup) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: -10) {
                ForEach(aliveMembers(group).prefix(6)) { alive in
                    AccountAvatar(account: alive.account, size: 44, showsStatus: false)
                        .overlay(Circle().stroke(Color(uiColor: .systemGroupedBackground), lineWidth: 2))
                }
            }
            Text(group.isArchive ? L("Nothing was kept from this chat") : L("Ask a question below"))
                .font(.headline)
            Text(group.isArchive
                 ? L("This archived entry has no messages.")
                 : L("Type @ to mention a specific member, use @Muse auto-select to route by remaining quota, or send to all members — no mention means everyone answers."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 40)
    }

    /// "To Fallahi, Greg" under your own bubble — only when the message
    /// went to some of the group. Everyone is the default and saying so
    /// under every message is noise. Deleted targets simply drop out of
    /// the list; their replies still carry their snapshot names.
    private func targetSummary(for message: GroupChatMessage, in group: GroupChatGroup) -> String? {
        guard message.isUser, !message.targets.isEmpty else { return nil }
        if Set(message.targets) == Set(group.members.map(\.accountID)) { return nil }
        let names = message.targets.compactMap { store.account(id: $0)?.name }
        guard !names.isEmpty else { return nil }
        return String(format: L("To %@"), names.joined(separator: ", "))
    }

    private var archiveBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "archivebox")
                .foregroundStyle(.secondary)
            Text(L("Archived group chat — read-only. It is kept for the answers, not for sending; start a new group to ask these accounts again."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Composer, chips and mention picker

extension GroupChatThreadView {

    private func composer(_ group: GroupChatGroup) -> some View {
        let alive = aliveMembers(group)
        let token = isRunningThisGroup ? nil : mentionToken()
        let candidates = token.map { mentionCandidates(alive: alive, query: $0.query) } ?? []
        return VStack(spacing: 8) {
            if let notice {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(notice)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }

            if isRunningThisGroup {
                runningBar
            } else if isRunningOtherGroup {
                composerNote(
                    "hourglass",
                    "Another group chat is running. Draft here if you like — sending unlocks when that round finishes."
                )
            } else if alive.isEmpty {
                composerNote(
                    "person.2.slash",
                    "None of this group's accounts still exist, so there is nobody to send to. Edit the group to add accounts back."
                )
            }

            if let token, !candidates.isEmpty {
                mentionPicker(candidates, token: token)
            }

            if let quoteMessage {
                HStack(spacing: 8) {
                    Image(systemName: "quote.opening").foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(format: L("Replying to %@"), quoteMessage.senderName))
                            .font(.caption.weight(.bold))
                        Text(String(quoteMessage.content.prefix(120)))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Button { self.quoteMessage = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(L("Clear quote"))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.09)))
            }
            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { attachment in
                            ZStack(alignment: .topTrailing) {
                                if let image = attachmentImage(attachment) {
                                    Image(uiImage: image)
                                        .resizable().scaledToFill()
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                Button {
                                    pendingAttachments.removeAll { $0.id == attachment.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.white, .black.opacity(0.55))
                                }
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 4, matching: .images) {
                    Label(L("Photo"), systemImage: "photo.badge.plus")
                        .font(.caption.weight(.semibold))
                }
                .disabled(isRunningThisGroup)
                Menu {
                    ForEach(1...3, id: \.self) { rounds in
                        Button {
                            discussionRounds = rounds
                        } label: {
                            if rounds == discussionRounds {
                                Label(rounds == 1 ? L("1 round") : String(format: L("%@ rounds"), "\(rounds)"), systemImage: "checkmark")
                            } else {
                                Text(rounds == 1 ? L("1 round") : String(format: L("%@ rounds"), "\(rounds)"))
                            }
                        }
                    }
                } label: {
                    Label(discussionRounds == 1 ? L("1 round") : String(format: L("%@ rounds"), "\(discussionRounds)"),
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                }
                .disabled(isRunningThisGroup || group.workflowMode == .a2aRelay)
                Spacer(minLength: 0)
                if discussionRounds > 1 {
                    Text(L("Members reply to each other each extra round — quota multiplies."))
                        .font(.caption2).foregroundStyle(.orange).lineLimit(2)
                }
            }
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                Task { await loadPhotos(items) }
            }

            chipRow(alive)
                .disabled(isRunningThisGroup || alive.isEmpty)
                .opacity(isRunningThisGroup || alive.isEmpty ? 0.5 : 1)

            inputRow(group, alive: alive)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .animation(.easeInOut(duration: 0.15), value: candidates.map(\.id))
    }

    private var runningBar: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(String(format: L("Working — keep this screen open. Up to %@ accounts answer at once, the rest queue. The composer unlocks when the round ends."), "\(GroupChatEngine.maxConcurrent)"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(role: .destructive) {
                engine.cancel()
            } label: {
                Label(L("Stop"), systemImage: "stop.circle")
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func composerNote(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.top, 1)
            Text(L(text))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Chips

    /// The desktop chip row, same semantics: "@All members" is what an
    /// empty selection means (tapping it clears everything), the auto
    /// chip and member chips toggle independently, and none of them touch
    /// the draft text.
    private func chipRow(_ alive: [AliveMember]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(
                    title: L("@All members"),
                    systemImage: "person.2",
                    account: nil,
                    isActive: chipTargetIDs.isEmpty && !autoClaude
                ) {
                    chipTargetIDs = []
                    autoClaude = false
                }
                chip(
                    title: L("@Muse auto-select"),
                    systemImage: "bolt.fill",
                    account: nil,
                    isActive: autoClaude
                ) {
                    autoClaude.toggle()
                }
                ForEach(alive) { member in
                    chip(
                        title: "@\(member.account.name)",
                        systemImage: nil,
                        account: member.account,
                        isActive: chipTargetIDs.contains(member.account.id)
                    ) {
                        toggleChip(member.account.id)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
        }
    }

    private func chip(
        title: String,
        systemImage: String?,
        account: MuseAccount?,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let account {
                    AccountAvatar(account: account, size: 18, showsStatus: false)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption2.weight(.bold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Color.white : Color.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(isActive ? Color.accentColor : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule().stroke(isActive ? Color.clear : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    private func toggleChip(_ accountID: UUID) {
        if let index = chipTargetIDs.firstIndex(of: accountID) {
            chipTargetIDs.remove(at: index)
        } else {
            chipTargetIDs.append(accountID)
        }
    }

    private func pruneChips(_ group: GroupChatGroup) {
        let memberIDs = group.members.map(\.accountID)
        chipTargetIDs = chipTargetIDs.filter { memberIDs.contains($0) }
    }

    // MARK: Mention picker

    /// The "@…" being typed at the very end of the draft, if there is one.
    ///
    /// End of text only, honestly: iOS 17's TextEditor does not expose the
    /// cursor, so a mention typed into the middle of an existing draft
    /// gets no picker (it still works when sent — the parser reads the
    /// whole text). What is handled properly:
    /// - An email never triggers it: a letter, digit or "_" right before
    ///   the "@" means it belongs to a word, not a mention.
    /// - The query may contain spaces, because member names do. Typing
    ///   "@Fallahi Ba" keeps filtering instead of dismissing the picker
    ///   at the space, which is where naive implementations give up.
    /// - A newline ends it, and so does a query so long it cannot be a
    ///   name any more.
    private func mentionToken() -> MentionToken? {
        guard let at = draft.lastIndex(of: "@") else { return nil }
        if at > draft.startIndex {
            let before = draft[draft.index(before: at)]
            if before.isLetter || before.isNumber || before == "_" { return nil }
        }
        let query = String(draft[draft.index(after: at)...])
        if query.contains("\n") || query.count > 60 { return nil }
        return MentionToken(atIndex: at, query: query)
    }

    /// Who the query could still mean. Members first — mentioning a person
    /// is why you typed "@" — then @all and @Muse.
    ///
    /// Matching: a query without spaces may hit anywhere in a name
    /// ("@bag" finds "Fallahi Bagaskara"); once it contains a space it
    /// must be a prefix of the full name. That second rule is what makes
    /// the picker get out of the way: "@Fallahi please check this" is a
    /// finished sentence, not a name being typed, and no name starts
    /// with it. @all and @Muse only ever match as prefixes, so "@l"
    /// does not offer @all.
    private func mentionCandidates(alive: [AliveMember], query: String) -> [MentionCandidate] {
        let needle = query.lowercased()
        func memberMatches(_ name: String) -> Bool {
            if needle.isEmpty { return true }
            let haystack = name.lowercased()
            return needle.contains(" ") ? haystack.hasPrefix(needle) : haystack.contains(needle)
        }
        var result: [MentionCandidate] = alive
            .filter { memberMatches($0.account.name) }
            .map { .member($0) }
        if "all".hasPrefix(needle) { result.append(.all) }
        if "muse".hasPrefix(needle) { result.append(.muse) }
        return result
    }

    private func mentionPicker(_ candidates: [MentionCandidate], token: MentionToken) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                    Button {
                        insertMention(candidate.insertedName, replacing: token)
                    } label: {
                        mentionRow(candidate)
                    }
                    .buttonStyle(.plain)
                    if index < candidates.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
        }
        .frame(maxHeight: 216)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 3)
    }

    private func mentionRow(_ candidate: MentionCandidate) -> some View {
        HStack(spacing: 10) {
            switch candidate {
            case .member(let alive):
                AccountAvatar(account: alive.account, size: 32, showsStatus: false)
            case .all:
                mentionIcon("person.2.fill", color: .indigo)
            case .muse:
                mentionIcon("bolt.fill", color: .blue)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("@\(candidate.insertedName)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(candidate.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func mentionIcon(_ systemImage: String, color: Color) -> some View {
        Circle()
            .fill(color.opacity(0.15))
            .frame(width: 32, height: 32)
            .overlay(
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(color)
            )
    }

    /// Replace the half-typed token with the exact name plus a space, so
    /// "@Fallahi Ba" becomes "@Fallahi Bagaskara " — the parser downstream
    /// sees the full name it needs, spaces included, and the user just
    /// keeps typing the question.
    private func insertMention(_ name: String, replacing token: MentionToken) {
        draft = String(draft[..<token.atIndex]) + "@\(name) "
        composerFocused = true
    }

    // MARK: Input

    private func inputRow(_ group: GroupChatGroup, alive: [AliveMember]) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(L("Message the group… @member, @all, or @Muse"))
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft)
                    .font(.body)
                    .focused($composerFocused)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .frame(height: editorHeight)
            }
            .background(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
            )
            .disabled(isRunningThisGroup || alive.isEmpty)
            .opacity(isRunningThisGroup ? 0.55 : 1)

            Button {
                send(group)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(canSend(alive: alive) ? Color.accentColor : Color(uiColor: .systemGray3)))
            }
            .disabled(!canSend(alive: alive))
            .padding(.bottom, 1)
            .accessibilityLabel(L("Send to group"))
        }
    }

    private func canSend(alive: [AliveMember]) -> Bool {
        !engine.isRunning
            && !alive.isEmpty
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// TextEditor is greedy and does not grow with its content, so the
    /// height is estimated: explicit newlines plus soft wrapping at
    /// roughly 36 characters a line, one to five lines, then it scrolls
    /// inside itself like every other chat composer.
    private var editorHeight: CGFloat {
        let lines = draft.components(separatedBy: "\n").reduce(0) { total, line in
            total + max(1, (line.count + 35) / 36)
        }
        return CGFloat(min(max(lines, 1), 5)) * 22 + 18
    }

    // MARK: Actions

    private func send(_ group: GroupChatGroup) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !engine.isRunning else { return }
        // Chips re-checked against the group as it is now: a member
        // removed in the editor a moment ago must not be sent to.
        let memberIDs = group.members.map(\.accountID)
        let targets = chipTargetIDs.filter { memberIDs.contains($0) }
        if let error = engine.send(
            groupID: groupID,
            text: text,
            chipTargetIDs: targets,
            autoClaude: autoClaude,
            accounts: store,
            groups: groupStore,
            discussionRounds: group.workflowMode == .a2aRelay ? 1 : discussionRounds,
            quote: quoteMessage,
            attachments: pendingAttachments
        ) {
            // The draft stays exactly as typed. Losing a long question to
            // a validation error is the desktop behaviour we came here
            // to fix, not copy.
            showAlert(title: L("Not sent"), text: "\(error)\n\n\(L("Your draft is still here."))")
        } else {
            draft = ""
            quoteMessage = nil
            pendingAttachments = []
            photoItems = []
            pinnedToBottom = true
            composerFocused = false
            // Chips deliberately keep their selection, like desktop:
            // asking the same two members a follow-up is the common case.
        }
    }

    private func attachmentImage(_ attachment: GroupChatAttachment) -> UIImage? {
        guard let comma = attachment.dataUrl.firstIndex(of: ","),
              let data = Data(base64Encoded: String(attachment.dataUrl[attachment.dataUrl.index(after: comma)...]))
        else { return nil }
        return UIImage(data: data)
    }

    @MainActor
    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        var loaded: [GroupChatAttachment] = []
        for item in items.prefix(4) {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { continue }
            let maxSide: CGFloat = 1280
            let scale = min(1, maxSide / max(image.size.width, image.size.height, 1))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            var quality: CGFloat = 0.72
            var jpeg = resized.jpegData(compressionQuality: quality)
            while let current = jpeg, current.count > 620_000, quality > 0.3 {
                quality -= 0.14
                jpeg = resized.jpegData(compressionQuality: quality)
            }
            guard let jpeg, jpeg.count <= 900_000 else { continue }
            loaded.append(GroupChatAttachment(
                mimeType: "image/jpeg",
                dataUrl: "data:image/jpeg;base64," + jpeg.base64EncodedString(),
                name: "image-\(loaded.count + 1).jpg"))
        }
        if !loaded.isEmpty {
            pendingAttachments = Array((pendingAttachments + loaded).prefix(4))
            showNotice(String(format: L("%@ photo(s) attached"), "\(loaded.count)"))
        }
        photoItems = []
    }

    private func applyTemplate(_ template: GroupScenarioTemplate) {
        guard var fresh = groupStore.group(id: groupID), !engine.isRunning else { return }
        fresh.workflowMode = .commander
        let roles = template.roles(appLanguage)
        for index in fresh.members.indices {
            fresh.members[index].role = roles[min(index, roles.count - 1)]
        }
        fresh.sharedContext = template.context(appLanguage)
        groupStore.updateGroup(fresh)
        groupStore.save()
        engine.invalidateKnowledge(groupID: groupID)
        showNotice(String(format: L("Template applied: %@"), template.name(appLanguage)))
    }

    /// Long PNG share (upstream share card, mobile renderer): emails and
    /// keys are always redacted; height is capped by truncating each
    /// message, never by dropping the newest round silently.
    private func sharePNG(_ group: GroupChatGroup, latestRoundOnly: Bool) {
        var messages = group.messages
        if latestRoundOnly, let lastUser = messages.lastIndex(where: { $0.isUser }) {
            messages = Array(messages[lastUser...])
        }
        messages = Array(messages.suffix(60))
        guard !messages.isEmpty else { return }
        let width: CGFloat = 900
        let padding: CGFloat = 44
        let titleFont = UIFont.systemFont(ofSize: 34, weight: .bold)
        let nameFont = UIFont.systemFont(ofSize: 24, weight: .semibold)
        let bodyFont = UIFont.systemFont(ofSize: 23)
        let smallFont = UIFont.systemFont(ofSize: 19)
        func height(of text: String, font: UIFont) -> CGFloat {
            let rect = (text as NSString).boundingRect(
                with: CGSize(width: width - padding * 2, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font], context: nil)
            return ceil(rect.height)
        }
        let title = GroupChatLogic.redactSensitiveText(group.name)
        var totalHeight = padding * 2 + height(of: title, font: titleFont) + 28
        var blocks: [(name: String, body: String)] = []
        for message in messages {
            let name = GroupChatLogic.redactSensitiveText(
                message.isUser ? L("Me") : message.senderName)
                + (message.stageLabel.map { " · \(L($0))" } ?? "")
            var body = GroupChatLogic.redactSensitiveText(String(message.content.prefix(2400)))
            if let quote = message.quoteSnippet, !quote.isEmpty {
                body = "> \(GroupChatLogic.redactSensitiveText(String(quote.prefix(300))))\n\n" + body
            }
            if let atts = message.attachments, !atts.isEmpty {
                body += "\n[\(atts.count) photo(s)]"
            }
            blocks.append((name, body))
            totalHeight += height(of: name, font: nameFont) + 6 + height(of: body, font: bodyFont) + 30
        }
        totalHeight += height(of: "Muse Switcher", font: smallFont)
        let cappedHeight = min(totalHeight, 16000)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: cappedHeight))
        let image = renderer.image { context in
            UIColor.systemBackground.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: cappedHeight))
            var y = padding
            (title as NSString).draw(
                in: CGRect(x: padding, y: y, width: width - padding * 2, height: height(of: title, font: titleFont)),
                withAttributes: [.font: titleFont, .foregroundColor: UIColor.label])
            y += height(of: title, font: titleFont) + 28
            for block in blocks {
                if y > cappedHeight - 80 { break }
                (block.name as NSString).draw(
                    in: CGRect(x: padding, y: y, width: width - padding * 2, height: height(of: block.name, font: nameFont)),
                    withAttributes: [.font: nameFont, .foregroundColor: UIColor.systemIndigo])
                y += height(of: block.name, font: nameFont) + 6
                (block.body as NSString).draw(
                    in: CGRect(x: padding, y: y, width: width - padding * 2, height: height(of: block.body, font: bodyFont)),
                    withAttributes: [.font: bodyFont, .foregroundColor: UIColor.label])
                y += height(of: block.body, font: bodyFont) + 30
            }
            ("Muse Switcher" as NSString).draw(
                at: CGPoint(x: padding, y: cappedHeight - padding),
                withAttributes: [.font: smallFont, .foregroundColor: UIColor.secondaryLabel])
        }
        guard let data = image.pngData() else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("group-share-\(Int(Date().timeIntervalSince1970)).png")
        do {
            try data.write(to: url, options: .atomic)
            shareFile = ShareFileItem(url: url)
        } catch {
            showAlert(title: L("Share failed"), text: error.localizedDescription)
        }
    }

    private func retry(_ message: GroupChatMessage) {
        if let error = engine.retry(
            groupID: groupID,
            messageID: message.id,
            accounts: store,
            groups: groupStore
        ) {
            showAlert(title: L("Could not retry"), text: error)
        } else {
            pinnedToBottom = true
        }
    }

    private func setMode(_ mode: GroupWorkflowMode) {
        guard var fresh = groupStore.group(id: groupID), fresh.workflowMode != mode else { return }
        fresh.workflowMode = mode
        fresh.maxRelayHops = min(max(fresh.maxRelayHops, 1), 3)
        groupStore.updateGroup(fresh)
        groupStore.save()
    }

    private func setMaxRelayHops(_ hops: Int) {
        guard var fresh = groupStore.group(id: groupID) else { return }
        fresh.maxRelayHops = min(max(hops, 1), 3)
        groupStore.updateGroup(fresh)
        groupStore.save()
    }

    /// Desktop's pin, byte for byte: "[Name] " plus the first 600
    /// characters of the reply.
    private func saveContext(_ message: GroupChatMessage) {
        appendSharedContext("[\(message.senderName)] \(String(message.content.prefix(600)))")
    }

    private func saveThisRound(_ group: GroupChatGroup) {
        guard let summary = GroupChatLogic.summarizeLatestRound(messages: group.messages) else { return }
        appendSharedContext(summary)
    }

    /// Append to the shared context the desktop way: blank line between
    /// entries, and when it outgrows 8,000 characters the OLDEST end is
    /// what falls off. Read-modify-write in one synchronous step on the
    /// main actor, so an engine update can never slip between the read
    /// and the write and be overwritten. The knowledge cache is dropped
    /// afterwards or members would keep answering from the old context.
    private func appendSharedContext(_ snippet: String) {
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var fresh = groupStore.group(id: groupID) else { return }
        let previous = fresh.sharedContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = previous.isEmpty ? trimmed : "\(previous)\n\n\(trimmed)"
        fresh.sharedContext = String(combined.suffix(8000))
        groupStore.updateGroup(fresh)
        groupStore.save()
        engine.invalidateKnowledge(groupID: groupID)
        showNotice(L("Saved to shared context"))
    }

    private func showNotice(_ text: String) {
        notice = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if notice == text { notice = nil }
        }
    }

    private func showAlert(title: String, text: String) {
        alertTitle = title
        alertText = text
        showingAlert = true
    }
}

// MARK: - Picker types

/// A member whose account still exists, paired so the role from the group
/// and the name/avatar from the store travel together.
private struct AliveMember: Identifiable {
    let member: GroupChatMember
    let account: MuseAccount
    var id: UUID { account.id }
}

private struct MentionToken {
    let atIndex: String.Index
    let query: String
}

private enum MentionCandidate: Identifiable {
    case member(AliveMember)
    case all
    case muse

    var id: String {
        switch self {
        case .member(let alive): return alive.account.id.uuidString
        case .all: return "mention-all"
        case .muse: return "mention-Muse"
        }
    }

    /// What lands in the draft after the "@" — for a member, their exact
    /// current name, which is the only spelling the parser promises to
    /// recognise.
    var insertedName: String {
        switch self {
        case .member(let alive): return alive.account.name
        case .all: return "all"
        case .muse: return "Muse"
        }
    }

    var subtitle: String {
        switch self {
        case .member(let alive):
            if let role = alive.member.role?.trimmingCharacters(in: .whitespacesAndNewlines),
               !role.isEmpty {
                return role
            }
            return alive.account.email ?? L("Member")
        case .all:
            return L("Everyone in the group")
        case .muse:
            return L("Auto-select by remaining quota")
        }
    }
}

// MARK: - Message row

/// One message. Yours is a gradient bubble on the right; a member's is a
/// full-width card, because replies are long, get selected and copied, and
/// carry status, stage and actions that a bubble would strangle.
private struct GroupMessageRow: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    let message: GroupChatMessage
    let account: MuseAccount?
    let targetSummary: String?
    let progress: String?
    let isArchive: Bool
    let isEngineRunning: Bool
    let onContinue: (UUID) -> Void
    let onSaveContext: () -> Void
    let onRetry: () -> Void
    var onQuote: (() -> Void)? = nil
    var isAdopted: Bool = false
    var onAdopt: (() -> Void)? = nil
    var isCompare: Bool = false

    @State private var copied = false

    var body: some View {
        if message.isUser {
            userBubble
        } else {
            assistantCard
        }
    }

    // MARK: Yours

    private var userBubble: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 4) {
                if let quote = message.quoteSnippet, !quote.isEmpty {
                    Text("\(L("Replying to")) \(message.quoteSenderName ?? ""): \(String(quote.prefix(160)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                if let atts = message.attachments, !atts.isEmpty {
                    Label(String(format: L("%@ photo(s)"), "\(atts.count)"), systemImage: "photo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AppTheme.heroGradient)
                    )
                    .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 2)
                Text([targetSummary, timeText].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: A member's

    private var assistantCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
            if let error = message.error?.trimmingCharacters(in: .whitespacesAndNewlines),
               !error.isEmpty {
                Label(
                    error,
                    systemImage: message.status == .needsLogin
                        ? "person.crop.circle.badge.exclamationmark"
                        : "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(message.status == .cancelled || message.status == .stopped ? Color.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
            if isCompare, !message.content.isEmpty, let onAdopt {
                Button {
                    onAdopt()
                } label: {
                    Label(L(isAdopted ? "Adopted" : "Adopt"), systemImage: isAdopted ? "star.fill" : "star")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isAdopted)
            }
            if showsActions {
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .appCard()
        // Queued reads as not-yet-started at arm's length, before you get
        // anywhere near the pill.
        .opacity(message.status == .queued ? 0.72 : 1)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            if let account {
                AccountAvatar(account: account, size: 36, showsStatus: false)
            } else {
                SnapshotAvatar(name: message.senderName, colorHex: message.colorHex, size: 36)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(message.senderName)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if account == nil {
                        Text(L("account deleted"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if !badges.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(badges, id: \.self) { badge in
                            Text(L(badge))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                .lineLimit(1)
                        }
                    }
                }
                Text(timeText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            GroupStatusPill(status: message.status)
        }
    }

    /// Stage ("Draft", "Review", "Final", a handoff label) and the
    /// auto-select marker, like the desktop badges. The raw hop depth only
    /// shows when there is no stage label to say it better — both at once
    /// would just repeat itself.
    private var badges: [String] {
        var result: [String] = []
        if let stage = message.stageLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !stage.isEmpty {
            result.append(stage)
        } else if let hop = message.hopDepth, hop > 0 {
            result.append(String(format: L("Handoff %@"), "\(hop)"))
        }
        if message.autoRouted {
            result.append(L("Auto-selected"))
        }
        return result
    }

    @ViewBuilder
    private var content: some View {
        if !message.content.isEmpty {
            GroupRichText(text: message.content)
            if !message.status.isTerminal, let progressText {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(progressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else if message.status == .queued {
            Label(
                String(format: L("Queued — starts when a slot frees up. Only %@ accounts run at once, so nobody is left fighting for memory."), "\(GroupChatEngine.maxConcurrent)"),
                systemImage: "hourglass"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } else if !message.status.isTerminal {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(progressText ?? "\(L(message.status.label))…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if (message.error ?? "").isEmpty {
            Text(L("No reply came back."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var progressText: String? {
        guard let progress else { return nil }
        let trimmed = progress.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: Actions

    private var canRetry: Bool {
        !isArchive && [.failed, .needsLogin, .timedOut, .stopped].contains(message.status)
    }

    private var showsActions: Bool {
        message.status.isTerminal && (!message.content.isEmpty || canRetry || account != nil)
    }

    /// A scrolling row rather than a plain HStack: Copy + Save context +
    /// Continue in account do not honestly fit a small iPhone, and
    /// truncating the labels to pretend otherwise helps nobody.
    private var actions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if canRetry {
                    Button {
                        onRetry()
                    } label: {
                        Label(L("Retry"), systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isEngineRunning)
                }
                if !message.content.isEmpty {
                    Button {
                        UIPasteboard.general.string = message.content
                        copied = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_600_000_000)
                            copied = false
                        }
                    } label: {
                        Label(copied ? L("Copied") : L("Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if let onQuote {
                        Button {
                            onQuote()
                        } label: {
                            Label(L("Quote"), systemImage: "quote.opening")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    if let onAdopt {
                        Button {
                            onAdopt()
                        } label: {
                            Label(L(isAdopted ? "Adopted" : "Adopt"), systemImage: isAdopted ? "star.fill" : "star")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isAdopted)
                    }
                    if !isArchive {
                        Button {
                            onSaveContext()
                        } label: {
                            Label(L("Save context"), systemImage: "pin")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                if let account {
                    Button {
                        onContinue(account.id)
                    } label: {
                        Label(L("Continue in account"), systemImage: "arrow.up.forward.app")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    // Not while anything is running: the pages are mounted
                    // behind this screen, and jumping into one account
                    // would strand the rest mid-answer.
                    .disabled(isEngineRunning)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var timeText: String {
        if Calendar.current.isDateInToday(message.date) {
            return message.date.formatted(date: .omitted, time: .shortened)
        }
        return message.date.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - The honest notes

/// Everything about group chats that would otherwise be discovered the
/// annoying way, one tap from the thread instead of buried in a README.
private struct GroupChatInfoSheet: View {
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Where your message goes", [
                        ("bubble.left.and.bubble.right",
                         "Into each account's chat that is already open — it does not start a new chat. An account sitting on a page without a chat box, like Spaces or settings, is taken to muse.ai home first."),
                        ("pencil.slash",
                         "An account with an unsent draft in its chat box is skipped, never overwritten. Its card says so, and Retry works once you have sent or cleared that draft."),
                        ("iphone",
                         "Keep this screen open while a round runs. The accounts' pages stay alive behind it; leaving can strand answers halfway."),
                        ("hourglass",
                         String(format: L("At most %@ accounts run at the same time — every one is a full desktop muse.ai, which is real memory on a phone. The rest queue and start as slots free up."), "\(GroupChatEngine.maxConcurrent)")),
                        ("gauge",
                         "Every account that answers spends its own quota.")
                    ])
                    section("Who answers", [
                        ("at",
                         "No mention and no chips selected means all members. Chips above the composer pick targets without touching your text; mentions in the text work too — type @ and choose, names with spaces included."),
                        ("bolt",
                         "@Muse auto-select routes to the member with the most quota left, instead of asking everyone."),
                        ("arrow.left.arrow.right",
                         "A2A handoff needs someone left to hand off to: @all will not relay, because everyone is already in. Target one member to start a relay, and they can @ the next member themselves.")
                    ])
                    section("Modes and context", [
                        ("person.2",
                         "Parallel: all target members answer the same question. Review flow: the first member drafts, the middle members cross-review, the last one finalizes — member order is the pipeline."),
                        ("pin",
                         "Save context keeps the start of a reply in the group's shared context, and Save this round keeps a summary of the latest answers. Members are given that context with later messages; the oldest entries fall off once it grows past 8,000 characters.")
                    ])
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(L("How group chats work"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func section(_ title: String, _ notes: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L(title))
                .font(.headline)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: note.0)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 18)
                            .padding(.top, 2)
                        Text(L(note.1))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .appCard()
        }
    }
}


private struct ShareFileItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
