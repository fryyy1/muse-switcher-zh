import Foundation
import UIKit
import WebKit

/// Group Chats for iPhone, at desktop parity: persistent groups,
/// @mentions, roles / shared context / skills, parallel, review and
/// A2A-relay workflows, and @Muse auto-routing. A port of the desktop
/// fork's group chat (v1.7.3: AppController.swift's `sendGroupMessage` /
/// `runReviewPipeline` / `runA2aChain` / `pickAutoChannel` /
/// `runMemberTurnWithFailover`, GroupEngine.swift's quota evaluation),
/// honest about what that feature actually is and what a phone can and
/// cannot do. The models and pure prompt/mention logic live in
/// GroupChatModels.swift, persistence in GroupChatStore.swift; this file
/// only runs turns.
///
/// How desktop really works, because the port follows it:
/// - There is no API. The prompt is typed into the composer of the chat
///   that is ALREADY OPEN in each account's WKWebView (React value-tracker
///   trick + input events, then the page's own Send button, Enter as
///   fallback) and the reply is read back out of the DOM. It is not a new
///   chat, on desktop either.
/// - Before sending, the script snapshots a baseline (existing message
///   texts/elements, prompt needles, busy-word counts, a MutationObserver)
///   into `window.__museGroupJobs[jobId]`. Native then polls a second
///   script: it finds the new user turn, extracts what came after it,
///   strips status chrome ("Thinking…", timestamps), and calls it done
///   when the text has been stable a while with no stop button / busy
///   words / DOM mutations / active chat POST. The script itself errors
///   at 95 s with no reply text (async agent), 20 s if the message never
///   left the composer, and reports 401/403/429 from the fetch hook when
///   it saw them.
/// - Routing is desktop's, quirks included: @all beats everything; valid
///   @mentions in the text beat the picked chips entirely; an auto
///   channel is skipped when the dispatch already contains a member of
///   that kind (on iPhone everyone is Muse, so "@Greg @Muse" is Greg
///   alone); and an empty dispatch — a lone misspelled mention included
///   — falls back to every eligible member.
///
/// What iOS does differently, and why:
/// - No member cap, but at most `maxConcurrent` turns run at once, in
///   waves; the rest sit at an honest `.queued`. Every participant is a
///   full desktop muse.ai in its own web content process, and iOS kills
///   web processes under memory pressure. Desktop runs everyone at once;
///   on a phone that would be a lie that ends in dead pages. Only the
///   running wave's web views are mounted, starts are staggered ~0.8 s
///   apart so cold page loads do not hit the network and CPU in the same
///   instant, and polls run every 700 ms instead of desktop's 450 ms
///   (the poll script scans the DOM; faster is needless heat).
/// - Memory: a web view this batch created cold is discarded when its
///   turn ends and a queue is still waiting, so a big group does not
///   accumulate a page per member. An account the user already had warm
///   is never thrown away, and a cold one is kept when nothing is queued
///   behind it (the user may want to open that chat). Discarding only
///   drops the page; the persistent login store is untouched.
/// - Desktop silently drops logged-out / errored accounts from the
///   eligible set. iOS has no trustworthy logged-out flag (the cookie
///   mirror proves little), so eligibility is just "the account still
///   exists" and a signed-out member fails its own turn as
///   `.needsLogin`, in the open.
/// - There are no external API/CLI agents on iPhone, so @api / @cli are
///   recognised by the parser and then ignored instead of desktop's
///   hard "no available members" error; a message mentioning only @api
///   falls through to the empty-dispatch rule like any other.
/// - One batch at a time. Desktop fires every send into unstructured
///   tasks and lets rounds pile up behind its per-account lock; on a
///   phone a second round would double the mounted pages or queue
///   invisibly, so `send` / `retry` while a batch runs return a clear
///   error for the UI instead.
/// - A web view sitting on Spaces / Library / settings has no composer.
///   Desktop just errors after ~10 s; on a phone, where the account is
///   almost always wherever the user left it, that would fail constantly,
///   so after a few seconds with no composer this navigates that account
///   to muse.ai home and tries again. That does move the account off
///   the page it was on.
/// - An unsent draft in the composer is never overwritten: desktop's
///   script replaces composer text blindly, so this probes first and
///   fails that turn with a clear message instead.
/// - Desktop auto-reloads and RESENDS once when a message looks stuck in
///   "sending". That can deliver the prompt twice, so iOS reports the
///   stall and lets the user look. No automatic resend, ever: a lost
///   evaluateJavaScript result is also checked against the in-page job
///   record before any retry, for the same reason. (Auto-route failover
///   is not a resend to the same account — it is desktop's one retry on
///   a DIFFERENT account, and only for jobs the router picked.)
/// - The fetch hook and rAF shim are evaluated into the page just before
///   sending instead of at document start (see GroupChatScripts). Both
///   degrade gracefully.
/// - Auto-routing reads only QuotaService's cached snapshots. Desktop
///   reads its stored quota detail the same way; neither asks the page
///   live before routing, so a stale reading can route to an account
///   that has since run dry — the turn then fails honestly and failover
///   gets its one try.
///
/// The web views are the accounts' own, from WebViewManager — same
/// persistent data store, same login, never a new session. While a batch
/// runs, the UI keeps `mountedWebViews` in the hierarchy at real size
/// behind its opaque UI and the idle timer is held off: an unmounted or
/// backgrounded WKWebView on iOS gets its timers and rendering throttled
/// or suspended outright, and pretending otherwise would produce mystery
/// timeouts.

@MainActor
final class GroupChatEngine: ObservableObject {
    /// Turns allowed in flight at once. Three full desktop muse.ai web
    /// views is already a lot for a phone; everyone else queues.
    static let maxConcurrent = 3

    /// Native ceiling per turn. The poll script gives up at 95 s when no
    /// reply text ever appears, but text that keeps changing (a long
    /// agent task streaming progress into the chat) can legitimately run
    /// past desktop's 180 s of polling, so iOS waits 5 minutes and then
    /// keeps whatever partial reply it has.
    private static let pollDeadlineSeconds: TimeInterval = 300

    /// Desktop's AUTO_ROUTE_COOLDOWN_MS: a failed account is routed
    /// around (not excluded — see pickAutoAccount) for two minutes.
    private static let cooldownSeconds: TimeInterval = 120

    /// Desktop's AUTO_ROUTE_STICKY_MAX_USED_PCT: at 85% used (15% left)
    /// an account counts as low and loses its stickiness.
    private static let stickyMaxUsedPercent = 85

    @Published private(set) var isRunning = false
    @Published private(set) var runningGroupID: UUID?
    /// Web views the UI must keep in the hierarchy, at real size, for as
    /// long as they are listed here. Only the running wave is ever here.
    @Published private(set) var mountedWebViews: [WKWebView] = []
    /// Transient page status ("Thinking…", "Searching…") per message,
    /// shown only while there is no real reply text yet. Never persisted.
    @Published private(set) var progressByMessage: [UUID: String] = [:]

    // MARK: - Batch state (one batch at a time, cleared on teardown)

    /// Everything a batch needs, captured at launch so no helper has to
    /// guess which stores are live. `id` identifies the batch: every
    /// state update from a turn is checked against it, so a cancelled
    /// batch's stragglers can never write into the next one.
    private struct BatchContext {
        let id: UUID
        let groupID: UUID
        let accounts: AccountStore
        let groups: GroupChatStore
        var attachments: [GroupChatAttachment] = []
    }

    private var activeBatch: BatchContext?
    private var batchTask: Task<Void, Never>?
    /// Unstructured child tasks (parallel jobs, A2A chains). Tracked
    /// because cancelling the batch task does not cancel them.
    private var childTasks: [Task<Void, Never>] = []
    private var childCancellers: [() -> Void] = []
    /// Assistant messages this batch owns, handoffs included as they are
    /// created. Cancel touches exactly these, never older rounds.
    private var batchMessageIDs: Set<UUID> = []
    private var sentMessageIDs: Set<UUID> = []
    private var sentAccountIDs: Set<UUID> = []
    private var webViewsByAccount: [UUID: WKWebView] = [:]

    private struct PageJob {
        let webView: WKWebView
        let jobID: String
    }
    /// In-page jobs by job ID, kept until the batch ends so cancel can
    /// disconnect every MutationObserver it started, failover's first
    /// account included. (A finished job also cleans itself up inside
    /// the poll script; deleting it twice is harmless.)
    private var pageJobs: [String: PageJob] = [:]

    /// Accounts with a turn in flight. This is both the per-account lock
    /// and the wave counter: the lock makes active accounts unique, so
    /// `count` IS the number of running turns.
    private var activeAccountIDs: Set<UUID> = []

    private struct PermitWaiter {
        let accountID: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }
    private var permitWaiters: [PermitWaiter] = []
    /// Next turn may not start before this; each granted turn pushes it
    /// 800 ms out, which staggers a wave's cold loads.
    private var nextStartAllowed = Date.distantPast

    // MARK: - Cross-batch routing / knowledge state (in memory only)

    /// Desktop's stickyChannelAccount, one channel on iOS: group → the
    /// account that last answered there. In memory, like desktop's.
    private var stickyAccountByGroup: [UUID: UUID] = [:]
    private var cooldownUntil: [UUID: Date] = [:]
    private var lastAssignedAt: [UUID: Date] = [:]
    /// Desktop's groupContextSynced: "groupID|accountID" → fingerprint of
    /// the knowledge (shared context, enabled skill names, role) that
    /// account has already been sent since the app started. In memory
    /// only, like desktop's — a relaunch re-sends knowledge once, which
    /// is the safe direction: the chat on the other side may be new.
    private var knowledgeSynced: [String: String] = [:]

    // MARK: - Small shared shapes

    /// A group member whose account still exists, with the account as it
    /// was when eligibility was read. Turns re-read the account before
    /// sending; this snapshot only routes and labels.
    private struct EligibleMember {
        let account: MuseAccount
        let role: String?
    }

    private struct Job {
        let accountID: UUID
        let messageID: UUID
        /// True only for a job @Muse routing picked — the only kind
        /// that may fail over to another account.
        let autoRouted: Bool
    }

    private struct TurnSuccess {
        let accountID: UUID
        let name: String
        let reply: String
    }

    private enum TurnOutcome {
        case success(TurnSuccess)
        case failed
        case cancelled
    }

    // MARK: - Public API

    /// Sends one round. Returns nil when the batch started, or an English
    /// message for the UI when it did not (already running, empty group,
    /// every quota exhausted, …). On refusal nothing is added to the
    /// transcript — desktop throws before appending the user message
    /// too, including when auto-routing finds nobody usable.
    @discardableResult
    func send(groupID: UUID, text: String, chipTargetIDs: [UUID], autoClaude: Bool, accounts: AccountStore, groups: GroupChatStore, discussionRounds: Int = 1, quote: GroupChatMessage? = nil, attachments: [GroupChatAttachment] = []) -> String? {
        guard !isRunning, activeBatch == nil else {
            return "Another group chat round is still running. Wait for it to finish, or cancel it first."
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "The message is empty."
        }
        guard let group = groups.group(id: groupID) else {
            return "This group no longer exists."
        }
        guard !group.isArchive else {
            return "This archive is read-only."
        }
        let eligible = eligibleMembers(of: group, accounts: accounts)
        guard !eligible.isEmpty else {
            return "This group has no members whose accounts still exist."
        }

        // Desktop's dispatch resolution (AppController.swift:3204-3225).
        let parsed = GroupChatLogic.parseMentions(
            text,
            members: eligible.map { (id: $0.account.id, name: $0.account.name) }
        )
        var dispatch: [(member: EligibleMember, autoRouted: Bool)] = []
        if parsed.mentionAll {
            dispatch = eligible.map { ($0, false) }
        } else {
            // Valid text mentions beat the chips entirely; chips are only
            // consulted when the text named nobody.
            let explicitIDs = !parsed.memberIDs.isEmpty ? parsed.memberIDs : chipTargetIDs
            for id in explicitIDs {
                if let hit = eligible.first(where: { $0.account.id == id }),
                   !dispatch.contains(where: { $0.member.account.id == id }) {
                    dispatch.append((hit, false))
                }
            }
            // @muse in the text or the auto chip. Desktop skips a channel
            // the dispatch already represents, and on iPhone every member
            // is Muse — so auto only ever fires on an empty dispatch.
            // @api / @cli have no agents here and are simply ignored.
            let wantsAuto = autoClaude || parsed.channels.contains("muse")
            if wantsAuto && dispatch.isEmpty {
                guard let picked = pickAutoAccount(groupID: groupID, eligible: eligible, excluded: []) else {
                    return "All Muse accounts in this group have exhausted their quota, based on the last quota reading, so @Muse has nobody to route to."
                }
                dispatch.append((picked, true))
            }
            if dispatch.isEmpty {
                // Desktop's fallback, lone misspelled mention included.
                dispatch = eligible.map { ($0, false) }
            }
        }

        // The user message (text exactly as typed, targets as resolved)
        // plus one queued placeholder per target, persisted before any
        // turn starts — a crash mid-round leaves an honest transcript.
        let cappedAttachments = Array(attachments.prefix(4)).filter {
            $0.dataUrl.hasPrefix("data:image/") && $0.dataUrl.count <= 900_000
        }
        let quoteSnippet = quote.map { String($0.content.prefix(600)) }
        let effectiveText: String = {
            guard let quote, let quoteSnippet, !quoteSnippet.isEmpty else { return text }
            return "[Replying to \(quote.senderName)]\n> \(quoteSnippet.replacingOccurrences(of: "\n", with: "\n> "))\n\n\(text)"
        }()
        let rounds = min(max(discussionRounds, 1), 3)
        let now = Date()
        var newMessages: [GroupChatMessage] = [
            GroupChatMessage(
                isUser: true,
                senderName: "Me",
                content: text,
                date: now,
                status: .done,
                targets: dispatch.map { $0.member.account.id },
                quoteMessageID: quote?.id,
                quoteSenderName: quote?.senderName,
                quoteSnippet: quoteSnippet,
                attachments: cappedAttachments.isEmpty ? nil : cappedAttachments
            )
        ]
        var jobs: [Job] = []
        let total = dispatch.count
        let isCommander = group.workflowMode == .commander && total >= 2
        // Commander creates worker/synthesis messages as stages start
        // (the commander speaks twice); only its dispatch placeholder
        // exists up front.
        let initialDispatch = isCommander ? Array(dispatch.prefix(1)) : dispatch
        for (index, item) in initialDispatch.enumerated() {
            var stage: String? = nil
            if isCommander {
                stage = "Commander dispatch"
            } else if group.workflowMode == .review && total >= 2 {
                if index == 0 { stage = "Initial draft" }
                else if index == total - 1 && total >= 3 { stage = "Final synthesis" }
                else { stage = "Cross review" }
            }
            let message = GroupChatMessage(
                accountID: item.member.account.id,
                senderName: item.member.account.name,
                colorHex: item.member.account.colorHex,
                date: now.addingTimeInterval(Double(index + 1) / 1000),
                status: .queued,
                stageLabel: stage,
                hopDepth: 0,
                autoRouted: item.autoRouted
            )
            newMessages.append(message)
            jobs.append(Job(accountID: item.member.account.id, messageID: message.id, autoRouted: item.autoRouted))
        }
        groups.mutateGroup(id: groupID, persist: true) { $0.messages.append(contentsOf: newMessages) }

        let context = BatchContext(id: UUID(), groupID: groupID, accounts: accounts, groups: groups, attachments: cappedAttachments)
        let mode = group.workflowMode
        let dispatchSnapshot = dispatch
        launch(context: context, messageIDs: Set(jobs.map { $0.messageID })) { [weak self] in
            guard let self else { return }
            var firstRound: [(author: String, text: String)] = []
            if isCommander {
                firstRound = await self.runCommanderPipeline(
                    context: context, dispatch: dispatchSnapshot,
                    commanderJob: jobs[0], rawText: effectiveText)
            } else if mode == .review && jobs.count >= 2 {
                firstRound = await self.runReviewPipeline(context: context, jobs: jobs, rawText: effectiveText)
            } else if mode == .a2aRelay {
                // Visited starts as every initial target, so an @all
                // round hands off to nobody — that is desktop's behaviour,
                // not an accident. Each chain copies the set; branches do
                // not see each other's visits, also like desktop.
                let visited = Set(jobs.map { $0.accountID })
                await self.runConcurrently(jobs: jobs) { job in
                    await self.runA2aChain(context: context, job: job, rawText: effectiveText, hopDepth: 0, visited: visited)
                }
            } else {
                // Parallel, commander with one target, review <2.
                firstRound = await self.runParallelCollecting(
                    context: context, jobs: jobs, rawText: effectiveText, stageInstruction: nil)
            }
            if rounds > 1, mode != .a2aRelay, !firstRound.isEmpty, self.isCurrent(context) {
                await self.runDiscussionRounds(
                    context: context, dispatch: dispatchSnapshot,
                    rawText: effectiveText, totalRounds: rounds, previous: firstRound)
            }
        }
        return nil
    }

    /// Retries one failed reply as a batch of one: the last user message
    /// before it, mentions stripped by the normal prompt build, no stage
    /// instruction and no relay chain — desktop's retry exactly (the
    /// stage LABEL stays on the message, as it does there, and an
    /// auto-routed message may still fail over once). Returns nil when
    /// started, or an English message for the UI.
    @discardableResult
    func retry(groupID: UUID, messageID: UUID, accounts: AccountStore, groups: GroupChatStore) -> String? {
        guard !isRunning, activeBatch == nil else {
            return "Another group chat round is still running. Wait for it to finish, or cancel it first."
        }
        guard let group = groups.group(id: groupID),
              let index = group.messages.firstIndex(where: { $0.id == messageID }) else {
            return "That message no longer exists."
        }
        let message = group.messages[index]
        guard !message.isUser,
              message.status == .failed || message.status == .needsLogin || message.status == .timedOut else {
            return "Only a failed reply can be retried."
        }
        guard let accountID = message.accountID, let account = accounts.account(id: accountID) else {
            return "That account no longer exists, so the reply cannot be retried."
        }
        guard let question = group.messages[..<index].last(where: { $0.isUser })?.content,
              !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "The original question could not be found."
        }

        groups.mutateGroup(id: groupID, persist: true) { group in
            guard let i = group.messages.firstIndex(where: { $0.id == messageID }) else { return }
            group.messages[i].status = .queued
            group.messages[i].content = ""
            group.messages[i].error = nil
            // Refresh the snapshot while we are here; the account may
            // have been renamed since the failed round.
            group.messages[i].senderName = account.name
            group.messages[i].colorHex = account.colorHex
        }

        let context = BatchContext(id: UUID(), groupID: groupID, accounts: accounts, groups: groups)
        let job = Job(accountID: accountID, messageID: messageID, autoRouted: message.autoRouted)
        launch(context: context, messageIDs: [messageID]) { [weak self] in
            guard let self else { return }
            _ = await self.runJob(context: context, job: job, rawText: question, stageInstruction: nil, a2aHop: nil)
        }
        return nil
    }

    /// Stops the batch. Prompts already delivered stay delivered — Muse
    /// may still answer in those chats; this only stops watching, and
    /// each cancelled message says which case it is in. Partial replies
    /// are kept.
    func cancel() {
        guard let context = activeBatch else { return }
        // Invalidate the batch first: every turn checks it before writing,
        // so nothing can flip a message back after this.
        activeBatch = nil
        let waiters = permitWaiters
        permitWaiters = []
        batchTask?.cancel()
        for task in childTasks { task.cancel() }
        for cancelChild in childCancellers { cancelChild() }
        for waiter in waiters { waiter.continuation.resume(returning: false) }

        let owned = batchMessageIDs
        let sent = sentMessageIDs
        context.groups.mutateGroup(id: context.groupID, persist: true) { group in
            for index in group.messages.indices
            where owned.contains(group.messages[index].id) && !group.messages[index].status.isTerminal {
                let wasSending = group.messages[index].status == .sending
                group.messages[index].status = .stopped
                if sent.contains(group.messages[index].id) {
                    group.messages[index].error = "Stopped. The page Stop button was clicked where available; a reply may still land in that chat."
                } else if wasSending {
                    // The send script may have delivered before its result
                    // came back; claiming either way would be a guess.
                    group.messages[index].error = "Cancelled while sending, so the prompt may or may not have been delivered. Open the account to check the chat."
                } else {
                    group.messages[index].error = "Cancelled before this prompt was sent."
                }
            }
        }
        // Upstream stop: also click each sent page's own Stop button so
        // generation actually halts, not just our watching. Never clicks
        // Allow / Always allow (see buildStopGroupJs matchers).
        let stopJs = GroupChatScripts.buildStopGroupJs(adapter: GroupChatScripts.museAdapter)
        for accountID in sentAccountIDs {
            if let webView = webViewsByAccount[accountID] {
                Task { _ = try? await webView.evaluateJavaScript(stopJs) }
            }
        }
        cleanupPageJobs()
        teardown(context: context)
    }

    /// Forgets which knowledge this group's accounts have been sent, so
    /// the next round includes role / shared context / skills again.
    /// The UI calls this after a knowledge edit or a new topic, where
    /// "they already saw it" stops being a safe assumption. (A changed
    /// fingerprint would re-send anyway; this also covers a new chat on
    /// the other side, which the fingerprint cannot see.)
    func invalidateKnowledge(groupID: UUID) {
        let prefix = groupID.uuidString + "|"
        knowledgeSynced = knowledgeSynced.filter { !$0.key.hasPrefix(prefix) }
    }

    // MARK: - Batch lifecycle

    private func launch(context: BatchContext, messageIDs: Set<UUID>, work: @escaping @MainActor () async -> Void) {
        activeBatch = context
        batchMessageIDs = messageIDs
        sentMessageIDs = []
        sentAccountIDs = []
        webViewsByAccount = [:]
        pageJobs = [:]
        activeAccountIDs = []
        permitWaiters = []
        childTasks = []
        childCancellers = []
        mountedWebViews = []
        progressByMessage = [:]
        nextStartAllowed = .distantPast
        isRunning = true
        runningGroupID = context.groupID
        // A locked screen suspends the web views mid-answer. Held only
        // while running; restored on finish and on cancel.
        UIApplication.shared.isIdleTimerDisabled = true
        batchTask = Task { [weak self] in
            await work()
            self?.finishBatch(context: context)
        }
    }

    private func finishBatch(context: BatchContext) {
        // Cancel already tore this batch down (and a new one may be live).
        guard activeBatch?.id == context.id else { return }
        activeBatch = nil
        teardown(context: context)
    }

    private func teardown(context: BatchContext) {
        // Quota moved for everyone who was actually sent a prompt. The
        // in-page script also refreshes itself after chat traffic; this
        // forced read is what makes the dashboard right when the user
        // goes back. Accounts deleted mid-batch are skipped, and so are
        // cold web views discarded for memory — the identity guard sees
        // WebViewManager no longer holds them, and their cached quota
        // simply stays at its last reading until the account is opened.
        for accountID in sentAccountIDs {
            guard context.accounts.account(id: accountID) != nil,
                  let webView = webViewsByAccount[accountID],
                  WebViewManager.shared.existingWebView(for: accountID) === webView
            else { continue }
            QuotaService.shared.refresh(accountID: accountID, webView: webView, force: true)
        }
        batchTask = nil
        childTasks = []
        childCancellers = []
        batchMessageIDs = []
        sentMessageIDs = []
        sentAccountIDs = []
        webViewsByAccount = [:]
        pageJobs = [:]
        activeAccountIDs = []
        permitWaiters = []
        mountedWebViews = []
        progressByMessage = [:]
        isRunning = false
        runningGroupID = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Disconnects the in-page MutationObservers and drops job records
    /// for a cancelled batch, so an abandoned page is not left observing.
    private func cleanupPageJobs() {
        for job in pageJobs.values {
            let jobJSON = GroupChatScripts.jsonString(job.jobID)
            let js = """
            (() => { try {
              const jobs = window.__museGroupJobs || {};
              const job = jobs[\(jobJSON)];
              if (job && job.observer) { try { job.observer.disconnect(); } catch (_) {} }
              delete jobs[\(jobJSON)];
            } catch (_) {} })();
            """
            let webView = job.webView
            Task { _ = try? await webView.evaluateJavaScript(js) }
        }
    }

    /// Spawns one tracked task per job and waits for all of them. The
    /// permit queue, not the task count, decides how many turns actually
    /// run at once — extra tasks just wait at `.queued`. Synchronous on
    /// the main actor from spawn to tracking, so cancel cannot slip
    /// between the two and orphan a task.
    private func runConcurrently(jobs: [Job], _ work: @escaping @MainActor (Job) async -> Void) async {
        let tasks = jobs.map { job in Task { await work(job) } }
        childTasks.append(contentsOf: tasks)
        for task in tasks { await task.value }
    }

    private func runConcurrentlyCollecting(
        jobs: [Job], _ work: @escaping @MainActor (Job) async -> TurnOutcome
    ) async -> [TurnOutcome] {
        let tasks = jobs.map { job in Task { await work(job) } }
        childCancellers.append(contentsOf: tasks.map { task in { task.cancel() } })
        var outcomes: [TurnOutcome] = []
        for task in tasks { outcomes.append(await task.value) }
        return outcomes
    }

    // MARK: - Waves and the per-account lock

    /// One atomic permit for both limits: a turn may start only when
    /// fewer than `maxConcurrent` turns are running AND its account is
    /// free. Two separate locks could deadlock (a turn holding a wave
    /// slot waiting for an account whose holder waits for a slot), and
    /// a slot-first order would waste the wave on a blocked account.
    /// Waiters are granted in arrival order, skipping only those whose
    /// account is busy, so a free slot is never left idle behind a
    /// same-account collision. False means the batch was cancelled.
    private func acquirePermit(accountID: UUID, context: BatchContext) async -> Bool {
        guard activeBatch?.id == context.id, !Task.isCancelled else { return false }
        return await withCheckedContinuation { continuation in
            permitWaiters.append(PermitWaiter(accountID: accountID, continuation: continuation))
            pumpPermits(context: context)
        }
    }

    private func pumpPermits(context: BatchContext) {
        guard activeBatch?.id == context.id else { return }
        while activeAccountIDs.count < Self.maxConcurrent,
              let index = permitWaiters.firstIndex(where: { !activeAccountIDs.contains($0.accountID) }) {
            let waiter = permitWaiters.remove(at: index)
            activeAccountIDs.insert(waiter.accountID)
            waiter.continuation.resume(returning: true)
        }
    }

    private func releasePermit(accountID: UUID, context: BatchContext) {
        // A cancelled batch already cleared this state, and a new batch's
        // permits are not ours to touch.
        guard activeBatch?.id == context.id else { return }
        activeAccountIDs.remove(accountID)
        pumpPermits(context: context)
    }

    /// Staggers turn starts ~800 ms apart. Reserving the slot before
    /// sleeping keeps a whole wave from computing the same start time;
    /// a turn that starts long after the last one (every review stage,
    /// most handoffs) waits not at all.
    private func waitForStartSlot() async -> Bool {
        let now = Date()
        let scheduled = max(now, nextStartAllowed)
        nextStartAllowed = scheduled.addingTimeInterval(0.8)
        let delay = scheduled.timeIntervalSince(now)
        if delay > 0 {
            return await sleep(milliseconds: Int((delay * 1000).rounded()))
        }
        return !Task.isCancelled
    }

    // MARK: - Workflows

    /// Desktop's review pipeline, fully sequential: first target drafts,
    /// the middle cross-reviews, the last (with three or more) writes the
    /// final synthesis. A failed draft skips the rest; a failed critique
    /// is just left out, and synthesis runs regardless.
    private func runReviewPipeline(context: BatchContext, jobs: [Job], rawText: String) async -> [(author: String, text: String)] {
        let draftOutcome = await runJob(
            context: context, job: jobs[0], rawText: rawText,
            stageInstruction: GroupChatLogic.reviewDraftInstruction(), a2aHop: nil
        )
        let draft: TurnSuccess
        switch draftOutcome {
        case .success(let success):
            draft = success
        case .cancelled:
            return []
        case .failed:
            for rest in jobs.dropFirst() {
                updateMessage(rest.messageID, context: context, persist: true) {
                    $0.status = .failed
                    $0.error = "Draft failed, review skipped"
                }
            }
            return []
        }

        let hasSynthesis = jobs.count >= 3
        let critiqueJobs = hasSynthesis ? Array(jobs[1..<(jobs.count - 1)]) : Array(jobs.dropFirst())
        let critiqueInstruction = GroupChatLogic.reviewCritiqueInstruction(draftAuthor: draft.name, draft: draft.reply)
        var critiques: [(author: String, text: String)] = []
        for job in critiqueJobs {
            guard isCurrent(context) else { return [(draft.name, draft.reply)] }
            if case .success(let success) = await runJob(
                context: context, job: job, rawText: rawText,
                stageInstruction: critiqueInstruction, a2aHop: nil
            ) {
                critiques.append((author: success.name, text: success.reply))
            }
        }
        var results: [(author: String, text: String)] = [(draft.name, draft.reply)]
        results.append(contentsOf: critiques)
        if hasSynthesis, let synthesisJob = jobs.last, isCurrent(context) {
            if case .success(let success) = await runJob(
                context: context, job: synthesisJob, rawText: rawText,
                stageInstruction: GroupChatLogic.reviewSynthesisInstruction(
                    draftAuthor: draft.name, draft: draft.reply, critiques: critiques
                ),
                a2aHop: nil
            ) {
                results.append((success.name, success.reply))
            }
        }
        return results
    }

    /// Commander (upstream v1.9.0): first target dispatches, the rest
    /// execute in parallel, commander synthesizes in a second message.
    private func runCommanderPipeline(
        context: BatchContext,
        dispatch: [(member: EligibleMember, autoRouted: Bool)],
        commanderJob: Job,
        rawText: String
    ) async -> [(author: String, text: String)] {
        let commander = dispatch[0].member
        let workers = Array(dispatch.dropFirst())
        let peers = workers.map { (alias: $0.member.account.name, role: $0.member.role ?? "") }
        let dispatchOutcome = await runJob(
            context: context, job: commanderJob, rawText: rawText,
            stageInstruction: GroupChatLogic.commanderDispatchInstruction(
                commander: commander.account.name, peers: peers),
            a2aHop: nil
        )
        let plan: TurnSuccess
        switch dispatchOutcome {
        case .success(let success): plan = success
        case .cancelled, .failed: return []
        }
        guard isCurrent(context) else { return [(plan.name, plan.reply)] }
        var workerJobs: [Job] = []
        for item in workers {
            let message = GroupChatMessage(
                accountID: item.member.account.id,
                senderName: item.member.account.name,
                colorHex: item.member.account.colorHex,
                status: .queued,
                stageLabel: "Commander task",
                hopDepth: 0,
                autoRouted: item.autoRouted
            )
            batchMessageIDs.insert(message.id)
            context.groups.mutateGroup(id: context.groupID, persist: true) { $0.messages.append(message) }
            workerJobs.append(Job(accountID: item.member.account.id, messageID: message.id, autoRouted: item.autoRouted))
        }
        // Workers run concurrently, each with its own execute instruction.
        let outcomes = await runConcurrentlyCollecting(jobs: workerJobs) { job in
            let worker = workers.first { $0.member.account.id == job.accountID }?.member
            return await self.runJob(
                context: context, job: job, rawText: rawText,
                stageInstruction: GroupChatLogic.commanderExecuteInstruction(
                    commander: commander.account.name, plan: plan.reply,
                    worker: worker?.account.name ?? "", workerRole: worker?.role ?? ""),
                a2aHop: nil
            )
        }
        var results: [(author: String, text: String)] = [(plan.name, plan.reply)]
        for outcome in outcomes {
            if case .success(let success) = outcome { results.append((success.name, success.reply)) }
        }
        guard isCurrent(context) else { return results }
        let synthesisMessage = GroupChatMessage(
            accountID: commander.account.id,
            senderName: commander.account.name,
            colorHex: commander.account.colorHex,
            status: .queued,
            stageLabel: "Commander synthesis",
            hopDepth: 0
        )
        batchMessageIDs.insert(synthesisMessage.id)
        context.groups.mutateGroup(id: context.groupID, persist: true) { $0.messages.append(synthesisMessage) }
        let workerResults = Array(results.dropFirst())
        if case .success(let success) = await runJob(
            context: context,
            job: Job(accountID: commander.account.id, messageID: synthesisMessage.id, autoRouted: false),
            rawText: rawText,
            stageInstruction: GroupChatLogic.commanderSynthesizeInstruction(
                commander: commander.account.name, plan: plan.reply, results: workerResults),
            a2aHop: nil, attachImages: false
        ) {
            results.append((success.name, success.reply))
        }
        return results
    }

    private func runParallelCollecting(
        context: BatchContext, jobs: [Job], rawText: String, stageInstruction: String?
    ) async -> [(author: String, text: String)] {
        let outcomes = await runConcurrentlyCollecting(jobs: jobs) { job in
            await self.runJob(context: context, job: job, rawText: rawText,
                              stageInstruction: stageInstruction, a2aHop: nil)
        }
        return outcomes.compactMap { outcome in
            if case .success(let success) = outcome { return (success.name, success.reply) }
            return nil
        }
    }

    /// Multi-round discussion (upstream): rounds 2...N, every original
    /// target answers the previous round, new message per member/round.
    private func runDiscussionRounds(
        context: BatchContext,
        dispatch: [(member: EligibleMember, autoRouted: Bool)],
        rawText: String,
        totalRounds: Int,
        previous: [(author: String, text: String)]
    ) async {
        var prev = previous
        for round in 2...totalRounds {
            guard isCurrent(context), !prev.isEmpty else { return }
            var jobs: [Job] = []
            for item in dispatch {
                let message = GroupChatMessage(
                    accountID: item.member.account.id,
                    senderName: item.member.account.name,
                    colorHex: item.member.account.colorHex,
                    status: .queued,
                    stageLabel: "Round \(round)/\(totalRounds)",
                    hopDepth: 0,
                    autoRouted: item.autoRouted
                )
                batchMessageIDs.insert(message.id)
                context.groups.mutateGroup(id: context.groupID, persist: true) { $0.messages.append(message) }
                jobs.append(Job(accountID: item.member.account.id, messageID: message.id, autoRouted: item.autoRouted))
            }
            let prevSnapshot = prev
            let outcomes = await runConcurrentlyCollecting(jobs: jobs) { job in
                let name = dispatch.first { $0.member.account.id == job.accountID }?.member.account.name ?? ""
                return await self.runJob(
                    context: context, job: job, rawText: rawText,
                    stageInstruction: GroupChatLogic.discussionRoundInstruction(
                        round: round, total: totalRounds, member: name, previous: prevSnapshot),
                    a2aHop: nil, attachImages: false
                )
            }
            prev = outcomes.compactMap { outcome in
                if case .success(let success) = outcome { return (success.name, success.reply) }
                return nil
            }
        }
    }

    /// Desktop's A2A chain. The reply is parsed for member mentions only
    /// (@all and @Muse in a reply hand off to nobody), at most two
    /// unvisited members are handed to, sequentially, each as a new
    /// message. The predecessor's permit is already released before a
    /// handoff asks for one, so chains can never deadlock the wave, and
    /// the per-account lock keeps two chains out of the same chat.
    private func runA2aChain(context: BatchContext, job: Job, rawText: String, hopDepth: Int, visited: Set<UUID>) async {
        guard case .success(let success) = await runJob(
            context: context, job: job, rawText: rawText, stageInstruction: nil, a2aHop: hopDepth
        ), isCurrent(context),
              let group = context.groups.group(id: context.groupID),
              hopDepth < group.maxRelayHops else { return }

        let eligible = eligibleMembers(of: group, accounts: context.accounts)
        let parsed = GroupChatLogic.parseMentions(
            success.reply,
            members: eligible.map { (id: $0.account.id, name: $0.account.name) }
        )
        var visited = visited
        // Desktop's visited holds the originally dispatched keys; after
        // an auto-route failover the account that actually answered is
        // not among them and could hand off to itself. Adding the real
        // sender costs nothing and closes that hole.
        visited.insert(success.accountID)
        let nextIDs = parsed.memberIDs.filter { !visited.contains($0) }.prefix(2)

        for nextID in nextIDs {
            guard isCurrent(context),
                  let member = eligible.first(where: { $0.account.id == nextID }) else { continue }
            let message = GroupChatMessage(
                accountID: nextID,
                senderName: member.account.name,
                colorHex: member.account.colorHex,
                status: .queued,
                stageLabel: "A2A Handoff #\(hopDepth + 1)",
                hopDepth: hopDepth + 1
            )
            batchMessageIDs.insert(message.id)
            context.groups.mutateGroup(id: context.groupID, persist: true) { $0.messages.append(message) }
            // Desktop's handoff text verbatim — including that "Original
            // question" is this turn's raw text, which on later hops is
            // the previous handoff, not the user's first message.
            let handoff = "Previous member \"\(success.name)\" is handing off to you:\n---\n\(success.reply.prefix(3200))\n---\nOriginal question: \(rawText)"
            await runA2aChain(
                context: context,
                job: Job(accountID: nextID, messageID: message.id, autoRouted: false),
                rawText: handoff,
                hopDepth: hopDepth + 1,
                visited: visited.union([nextID])
            )
        }
    }

    /// One job with desktop's failover: success makes the account sticky
    /// for the group and clears its cooldown; failure starts a 120 s
    /// cooldown, and an auto-routed job gets exactly one retry on a
    /// different account, in the same message. Explicitly picked members
    /// never fail over — the user asked for that account, not a stand-in.
    /// (Desktop forgets the cooldown bookkeeping on the second turn;
    /// here both turns are recorded the same way.)
    private func runJob(context: BatchContext, job: Job, rawText: String, stageInstruction: String?, a2aHop: Int?, attachImages: Bool = true) async -> TurnOutcome {
        let first = await runSingleTurn(
            context: context, accountID: job.accountID, messageID: job.messageID,
            rawText: rawText, stageInstruction: stageInstruction, a2aHop: a2aHop,
            attachImages: attachImages
        )
        switch first {
        case .success(let success):
            recordSuccess(accountID: success.accountID, groupID: context.groupID)
            return first
        case .cancelled:
            return .cancelled
        case .failed:
            cooldownUntil[job.accountID] = Date().addingTimeInterval(Self.cooldownSeconds)
        }

        guard job.autoRouted, isCurrent(context),
              let group = context.groups.group(id: context.groupID),
              let replacement = pickAutoAccount(
                groupID: context.groupID,
                eligible: eligibleMembers(of: group, accounts: context.accounts),
                excluded: [job.accountID]
              )
        else { return .failed }

        // Same message, new sender. The user message's targets keep the
        // originally resolved account, as on desktop.
        progressByMessage.removeValue(forKey: job.messageID)
        updateMessage(job.messageID, context: context, persist: true) {
            $0.accountID = replacement.account.id
            $0.senderName = replacement.account.name
            $0.colorHex = replacement.account.colorHex
            $0.autoRouted = true
            $0.status = .queued
            $0.content = ""
            $0.error = nil
        }
        // The first turn's permit was released before we got here, so the
        // replacement queues for a slot and its account like any turn.
        let second = await runSingleTurn(
            context: context, accountID: replacement.account.id, messageID: job.messageID,
            rawText: rawText, stageInstruction: stageInstruction, a2aHop: a2aHop,
            attachImages: attachImages
        )
        switch second {
        case .success(let success):
            recordSuccess(accountID: success.accountID, groupID: context.groupID)
        case .failed:
            cooldownUntil[replacement.account.id] = Date().addingTimeInterval(Self.cooldownSeconds)
        case .cancelled:
            break
        }
        return second
    }

    private func recordSuccess(accountID: UUID, groupID: UUID) {
        stickyAccountByGroup[groupID] = accountID
        cooldownUntil.removeValue(forKey: accountID)
    }

    // MARK: - Auto-routing (@Muse)

    private struct QuotaEval {
        var depleted: Bool
        var stickyOk: Bool
        var tier: Int
        var effectiveUsedPercent: Int
    }

    /// Desktop's `evaluateAccountQuota` on the cached snapshot. Tiers:
    /// unlimited 0, healthy plan 1, healthy additional tokens behind a
    /// depleted plan 2, no reading at all 3, low (≤15% left) 4 — so
    /// healthy beats unknown beats low, and depleted (plan gone and no
    /// usable additional tokens) is excluded by the picker.
    private func evaluateQuota(accountID: UUID) -> QuotaEval {
        func isDepleted(_ s: String?) -> Bool {
            let v = (s ?? "").lowercased()
            return v.contains("已用尽") || v.contains("耗尽") || v.contains("depleted") || v == "0%" || v == "已使用 100%"
        }
        func isLow(_ s: String?) -> Bool {
            let v = (s ?? "").lowercased()
            return v.contains("偏低") || v.contains("low")
        }
        func isUnlimited(_ s: String?) -> Bool {
            let v = (s ?? "").lowercased()
            return v.contains("无限") || v.contains("unlimited")
        }

        guard let d = QuotaService.shared.snapshots[accountID] else {
            return QuotaEval(depleted: false, stickyOk: true, tier: 3, effectiveUsedPercent: 50)
        }
        if isUnlimited(d.planValue) {
            return QuotaEval(depleted: false, stickyOk: true, tier: 0, effectiveUsedPercent: 0)
        }
        let planDepleted = (d.planUsedPercent ?? -1) >= 100 || isDepleted(d.planValue)
        let planLow = !planDepleted && ((d.planUsedPercent ?? -1) >= Self.stickyMaxUsedPercent || isLow(d.planValue))
        let hasExtra = d.extraLabel != nil || d.extraValue != nil || d.extraUsedPercent != nil
        let extraDepleted = hasExtra && ((d.extraUsedPercent ?? -1) >= 100 || isDepleted(d.extraValue))
        let extraLow = hasExtra && !extraDepleted && ((d.extraUsedPercent ?? -1) >= Self.stickyMaxUsedPercent || isLow(d.extraValue))
        if planDepleted {
            if hasExtra && !extraDepleted {
                return QuotaEval(depleted: false, stickyOk: !extraLow, tier: extraLow ? 4 : 2,
                                 effectiveUsedPercent: d.extraUsedPercent ?? (extraLow ? 90 : 35))
            }
            return QuotaEval(depleted: true, stickyOk: false, tier: 9, effectiveUsedPercent: 100)
        }
        return QuotaEval(depleted: false, stickyOk: !planLow, tier: planLow ? 4 : 1,
                         effectiveUsedPercent: d.planUsedPercent ?? (planLow ? 90 : 40))
    }

    /// Desktop's `pickAutoChannel` for the one iOS channel. Depleted
    /// accounts are out; the group's sticky account wins while it is
    /// free, not cooling down and not low; otherwise cooldown, busyness,
    /// tier, used percent and least-recently-assigned decide, in that
    /// order. Cooldown and busyness only sort to the back — a group of
    /// one tired account still routes to it rather than refusing.
    /// Nil only when every candidate is depleted (or excluded).
    private func pickAutoAccount(groupID: UUID, eligible: [EligibleMember], excluded: Set<UUID>) -> EligibleMember? {
        struct Candidate {
            let member: EligibleMember
            let index: Int
            let coolingDown: Bool
            let busy: Bool
            let eval: QuotaEval
            let lastAssigned: Date
        }
        let now = Date()
        let busyIDs = activeAccountIDs.union(permitWaiters.map { $0.accountID })
        var usable: [Candidate] = []
        for (index, member) in eligible.enumerated() where !excluded.contains(member.account.id) {
            let eval = evaluateQuota(accountID: member.account.id)
            if eval.depleted { continue }
            usable.append(Candidate(
                member: member,
                index: index,
                coolingDown: (cooldownUntil[member.account.id] ?? .distantPast) > now,
                busy: busyIDs.contains(member.account.id),
                eval: eval,
                lastAssigned: lastAssignedAt[member.account.id] ?? .distantPast
            ))
        }
        guard !usable.isEmpty else { return nil }

        let picked: EligibleMember
        if let sticky = stickyAccountByGroup[groupID],
           let hit = usable.first(where: { $0.member.account.id == sticky && !$0.busy && !$0.coolingDown && $0.eval.stickyOk }) {
            picked = hit.member
        } else {
            usable.sort {
                if $0.coolingDown != $1.coolingDown { return !$0.coolingDown }
                if $0.busy != $1.busy { return !$0.busy }
                if $0.eval.tier != $1.eval.tier { return $0.eval.tier < $1.eval.tier }
                if $0.eval.effectiveUsedPercent != $1.eval.effectiveUsedPercent {
                    return $0.eval.effectiveUsedPercent < $1.eval.effectiveUsedPercent
                }
                if $0.lastAssigned != $1.lastAssigned { return $0.lastAssigned < $1.lastAssigned }
                return $0.index < $1.index
            }
            picked = usable[0].member
        }
        lastAssignedAt[picked.account.id] = now
        return picked
    }

    // MARK: - One turn

    /// Permit, turn, cleanup, release — in that order, so the next wave
    /// mounts its pages only after this one has unmounted (and, when a
    /// queue is waiting, discarded) its own.
    private func runSingleTurn(context: BatchContext, accountID: UUID, messageID: UUID, rawText: String, stageInstruction: String?, a2aHop: Int?, attachImages: Bool = true) async -> TurnOutcome {
        guard await acquirePermit(accountID: accountID, context: context) else { return .cancelled }
        updateMessage(messageID, context: context, persist: true) {
            $0.status = .preparing
            $0.error = nil
        }
        let execution = await performTurn(
            context: context, accountID: accountID, messageID: messageID,
            rawText: rawText, stageInstruction: stageInstruction, a2aHop: a2aHop,
            attachImages: attachImages
        )
        if activeBatch?.id == context.id {
            progressByMessage.removeValue(forKey: messageID)
            if let webView = execution.webView {
                mountedWebViews.removeAll { $0 === webView }
                // Only a page this batch created cold, and only while a
                // queue still needs the memory. The login store is not
                // touched; the account just reloads next time it opens.
                if execution.wasCold, queueRemains(context: context, excluding: messageID),
                   WebViewManager.shared.existingWebView(for: accountID) === webView {
                    WebViewManager.shared.discardWebView(for: accountID)
                }
            }
        }
        releasePermit(accountID: accountID, context: context)
        return execution.outcome
    }

    /// Is anyone still waiting behind this turn? Permit waiters cover
    /// parallel waves and chains; queued batch messages cover the review
    /// pipeline, whose later stages have not asked for a permit yet. A
    /// handoff that does not exist yet cannot count — its predecessor's
    /// page is kept, which is the gentle side to err on.
    private func queueRemains(context: BatchContext, excluding messageID: UUID) -> Bool {
        if !permitWaiters.isEmpty { return true }
        guard let group = context.groups.group(id: context.groupID) else { return false }
        return group.messages.contains {
            $0.id != messageID && batchMessageIDs.contains($0.id) && $0.status == .queued
        }
    }

    private struct TurnExecution {
        let outcome: TurnOutcome
        let webView: WKWebView?
        let wasCold: Bool
    }

    /// The mature send/poll core from the first iOS group-chat build,
    /// near-verbatim, with the prompt now built from the group's
    /// knowledge / stage / relay rules and every write aimed at one
    /// transcript message instead of a session card.
    private func performTurn(context: BatchContext, accountID: UUID, messageID: UUID, rawText: String, stageInstruction: String?, a2aHop: Int?, attachImages: Bool = true) async -> TurnExecution {
        var webView: WKWebView? = nil
        var wasCold = false
        func done(_ outcome: TurnOutcome) -> TurnExecution {
            TurnExecution(outcome: outcome, webView: webView, wasCold: wasCold)
        }
        func fail(_ status: GroupChatStatus, _ message: String) -> TurnExecution {
            self.updateMessage(messageID, context: context, persist: true) {
                $0.status = status
                $0.error = message
            }
            return done(.failed)
        }

        guard await waitForStartSlot(), isCurrent(context) else { return done(.cancelled) }
        // Deleted between dispatch and our turn: do not resurrect its
        // purged data store by creating a web view for it.
        guard let account = context.accounts.account(id: accountID) else {
            return fail(.failed, "This account was deleted before the prompt could be sent.")
        }
        guard let group = context.groups.group(id: context.groupID) else {
            return done(.failed)
        }

        // Prompt, built fresh at turn time like desktop: routing mentions
        // stripped (a handoff's quoted reply included), knowledge only
        // when this account has not seen this fingerprint since launch,
        // relay rules only while hops and peers remain.
        let eligible = eligibleMembers(of: group, accounts: context.accounts)
        let role = group.members.first(where: { $0.accountID == accountID })?.role
        let fingerprint = "\(group.sharedContext)|\(group.skills.filter { $0.enabled }.map { $0.name }.joined(separator: ","))|\(role ?? "")"
        let syncKey = "\(context.groupID.uuidString)|\(accountID.uuidString)"
        var a2aInstruction: String? = nil
        if let hop = a2aHop, group.workflowMode == .a2aRelay, hop < group.maxRelayHops {
            let peers = eligible.filter { $0.account.id != accountID }.map { $0.account.name }
            if !peers.isEmpty {
                a2aInstruction = GroupChatLogic.a2aRules(
                    alias: account.name, peers: peers, hopsRemaining: group.maxRelayHops - hop
                )
            }
        }
        let prompt = GroupChatLogic.buildPrompt(
            question: GroupChatLogic.stripRoutingMentions(rawText, memberNames: eligible.map { $0.account.name }),
            role: role,
            sharedContext: group.sharedContext,
            skills: group.skills,
            includeKnowledge: knowledgeSynced[syncKey] != fingerprint,
            stageInstruction: stageInstruction,
            a2aInstruction: a2aInstruction
        )

        wasCold = WebViewManager.shared.existingWebView(for: accountID) == nil
        let view = WebViewManager.shared.webView(for: account)
        webView = view
        webViewsByAccount[accountID] = view
        if !mountedWebViews.contains(where: { $0 === view }) {
            mountedWebViews.append(view)
        }
        // Give SwiftUI a beat to actually attach it before we ask the page
        // anything — geometry in a detached web view is not trustworthy,
        // and the send script's visibility checks are all geometry.
        guard await sleep(milliseconds: 300), isCurrent(context) else { return done(.cancelled) }

        guard await waitForPage(view, context: context) else {
            guard isCurrent(context) else { return done(.cancelled) }
            return fail(.failed, "muse.ai did not finish loading for this account. Check the connection, open the account once, then try again.")
        }
        guard isCurrent(context) else { return done(.cancelled) }

        await installHooksAndWake(view)
        // Dedicated-thread routing (upstream 2995c73, desktop parity):
        // return to this member's bound thread, adopt a parked empty
        // formal thread, or open a new side chat — so the prompt and
        // its reply never land in whatever chat was left open. A
        // draft in some other chat is left exactly where it is; the
        // draft guard below then checks the thread we will send in.
        let routing = await prepareThreadBinding(
            context: context, accountID: accountID, webView: view
        )
        guard isCurrent(context) else { return done(.cancelled) }
        if await composerHasDraft(view) {
            guard isCurrent(context) else { return done(.cancelled) }
            return fail(.failed, "This account has an unsent draft in its chat box, so nothing was sent — sending would have replaced it. Open the account, send or clear the draft, then try again.")
        }
        guard isCurrent(context) else { return done(.cancelled) }

        updateMessage(messageID, context: context, persist: true) { $0.status = .sending }
        let jobID = "job_" + String(UUID().uuidString.prefix(8))
        pageJobs[jobID] = PageJob(webView: view, jobID: jobID)
        let sendJs = GroupChatScripts.buildGroupSendJs(
            adapter: GroupChatScripts.museAdapter, jobId: jobID, promptText: prompt,
            attachments: attachImages ? context.attachments : []
        )

        var outcome = await attemptSend(view, sendJs: sendJs, jobID: jobID, attempts: 10, context: context)
        if case .noComposer = outcome, routing.boundThreadUrl == nil, isCurrent(context) {
            // Probably Spaces, Library or settings — a page with no chat
            // box. Desktop gives up here; go home and try properly. Only
            // navigate when not already at the root, so a slow-loading
            // main chat is never restarted under itself.
            if view.url?.path != "/" && view.url?.path.isEmpty != true {
                updateMessage(messageID, context: context, persist: true) { $0.status = .preparing }
                progressByMessage[messageID] = "No chat box on that page — opening muse.ai home…"
                view.load(URLRequest(url: WebViewManager.museURL))
                _ = await waitForPage(view, context: context)
                guard isCurrent(context) else { return done(.cancelled) }
                await installHooksAndWake(view)
                if await composerHasDraft(view) {
                    progressByMessage.removeValue(forKey: messageID)
                    return fail(.failed, "This account has an unsent draft in its chat box, so nothing was sent — sending would have replaced it. Open the account, send or clear the draft, then try again.")
                }
                progressByMessage.removeValue(forKey: messageID)
                updateMessage(messageID, context: context, persist: true) { $0.status = .sending }
            }
            outcome = await attemptSend(view, sendJs: sendJs, jobID: jobID, attempts: 24, context: context)
        }

        if !isCurrent(context) {
            // Cancel landed while a send result was in flight. A delivered
            // prompt still counts as knowledge seen; anything else must
            // not be recorded as a failure the account earned.
            if case .sent = outcome { knowledgeSynced[syncKey] = fingerprint }
            return done(.cancelled)
        }
        switch outcome {
        case .cancelled:
            return done(.cancelled)
        case .needsLogin(let message):
            return fail(.needsLogin, message)
        case .failed(let message), .noComposer(let message):
            return fail(.failed, message)
        case .sent:
            break
        }

        // The knowledge rode along with a prompt the page accepted, so
        // this account has seen the fingerprint — true even if the batch
        // was cancelled while the send result was in flight.
        knowledgeSynced[syncKey] = fingerprint
        guard isCurrent(context) else { return done(.cancelled) }
        sentMessageIDs.insert(messageID)
        sentAccountIDs.insert(accountID)
        progressByMessage.removeValue(forKey: messageID)
        updateMessage(messageID, context: context, persist: true) {
            $0.status = .waiting
            $0.error = nil
        }
        return done(await poll(
            context: context, accountID: accountID, accountName: account.name,
            messageID: messageID, webView: view, jobID: jobID,
            boundThreadUrl: routing.boundThreadUrl,
            expectedNewThread: routing.expectedNewThread
        ))
    }

    private struct ThreadRouting {
        var boundThreadUrl: String?
        var expectedNewThread: Bool
    }

    private func saveThreadBinding(context: BatchContext, accountID: UUID, url: String) {
        guard activeBatch?.id == context.id else { return }
        let memberKey = "muse:\(accountID.uuidString)"
        context.groups.mutateGroup(id: context.groupID, persist: true) { group in
            if let index = group.threadBindings.firstIndex(where: { $0.member == memberKey }) {
                if group.threadBindings[index].threadUrl == url { return }
                group.threadBindings[index] = GroupThreadBinding(
                    member: memberKey, threadUrl: url,
                    updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000))
            } else {
                group.threadBindings.append(GroupThreadBinding(
                    member: memberKey, threadUrl: url,
                    updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)))
            }
        }
    }

    /// Desktop's pre-send dedicated-thread routing: reuse the bound
    /// thread (return-click, then navigate), adopt a parked empty
    /// formal thread, or click "New side chat". Best-effort like
    /// desktop: if nothing binds, the send proceeds in the open chat
    /// and the poll lock captures the formal URL once anchored.
    private func prepareThreadBinding(
        context: BatchContext, accountID: UUID, webView: WKWebView
    ) async -> ThreadRouting {
        let adapter = GroupChatScripts.museAdapter
        let patterns = adapter.threadUrlPatterns
        let memberKey = "muse:\(accountID.uuidString)"
        var bound = context.groups.group(id: context.groupID)?
            .threadBindings.first(where: { $0.member == memberKey })
            .flatMap { GroupThreadHelper.normalizeGroupThreadUrl($0.threadUrl, patterns: patterns) }
        var expectedNewThread = false
        let probeJs = GroupChatScripts.buildGroupThreadProbeJs(adapter: adapter)

        if let existingBound = bound {
            let probe = await evaluateJSON(webView, probeJs, as: ThreadProbeResult.self)
            let curUrl = GroupThreadHelper.captureThreadUrl(
                wvUrl: webView.url?.absoluteString ?? "",
                jsLocationHref: probe?.url,
                anchored: false,
                patterns: patterns
            ) ?? (webView.url?.absoluteString ?? "")
            if GroupThreadHelper.boundThreadUrlMismatch(
                currentUrl: curUrl, boundThreadUrl: existingBound
            ) {
                var arrived = false
                for _ in 0..<2 {
                    guard isCurrent(context) else { break }
                    _ = await evaluateJSON(
                        webView,
                        GroupChatScripts.buildGroupReturnToThreadJs(boundThreadUrl: existingBound),
                        as: ClickResult.self
                    )
                    guard await sleep(milliseconds: 650) else { break }
                    let p2 = await evaluateJSON(webView, probeJs, as: ThreadProbeResult.self)
                    let u2 = GroupThreadHelper.captureThreadUrl(
                        wvUrl: webView.url?.absoluteString ?? "",
                        jsLocationHref: p2?.url,
                        anchored: false,
                        patterns: patterns
                    ) ?? ""
                    if !GroupThreadHelper.boundThreadUrlMismatch(
                        currentUrl: u2, boundThreadUrl: existingBound
                    ) {
                        arrived = true
                        break
                    }
                }
                if !arrived, let target = URL(string: existingBound) {
                    webView.load(URLRequest(url: target))
                    _ = await waitForPage(webView, context: context)
                    await installHooksAndWake(webView)
                }
            }
        } else if let host = webView.url?.host, GroupThreadHelper.isMuseHost(host) {
            let probe = await evaluateJSON(webView, probeJs, as: ThreadProbeResult.self)
            if let probe,
               let adopted = GroupThreadHelper.canAdoptCurrentEmptyThread(
                   probe: probe.asDict, patterns: patterns
               ) {
                bound = adopted
                saveThreadBinding(context: context, accountID: accountID, url: adopted)
            } else if probe?.composerEmpty != false {
                // Only open a new side chat over an empty composer: a
                // draft in the open chat must never be navigated away
                // from (the draft guard reports it instead).
                let beforeFormal = probe.flatMap {
                    GroupThreadHelper.probeThreadUrl(probe: $0.asDict, patterns: patterns)
                }
                let clickJs = GroupChatScripts.buildGroupNewThreadClickJs(adapter: adapter)
                let clickRes = await evaluateJSON(webView, clickJs, as: ClickResult.self)
                if clickRes?.clicked == true {
                    expectedNewThread = true
                    for _ in 0..<8 {
                        guard isCurrent(context),
                              await sleep(milliseconds: 350) else { break }
                        guard let p2 = await evaluateJSON(
                            webView, probeJs, as: ThreadProbeResult.self
                        ) else { continue }
                        let afterFormal = GroupThreadHelper.probeThreadUrl(
                            probe: p2.asDict, patterns: patterns)
                        if let newUrl = afterFormal, newUrl != beforeFormal {
                            bound = newUrl
                            saveThreadBinding(
                                context: context, accountID: accountID, url: newUrl)
                            break
                        }
                        if p2.hasComposer == true,
                           (p2.pathname ?? "").contains("/new") {
                            break
                        }
                    }
                }
            }
        }
        return ThreadRouting(boundThreadUrl: bound, expectedNewThread: expectedNewThread)
    }

    private enum SendOutcome {
        case sent
        case noComposer(String)
        case needsLogin(String)
        case failed(String)
        case cancelled
    }

    /// Desktop's send loop: retry only `no_composer` / `retry_soon`,
    /// anything else is final. One iOS addition: if an
    /// evaluateJavaScript result is lost entirely (web process hiccup),
    /// the in-page job record is checked before retrying — the record is
    /// created before the composer is touched, so its presence means
    /// "may already have sent" and retrying could deliver the prompt
    /// twice.
    private func attemptSend(_ webView: WKWebView, sendJs: String, jobID: String, attempts: Int, context: BatchContext) async -> SendOutcome {
        var lastNoComposer = "No chat input found on the current page. Please switch to that account's page to check its sign-in status."
        for attempt in 0..<attempts {
            guard isCurrent(context) else { return .cancelled }
            if let result = await evaluateJSON(webView, sendJs, as: SendResult.self) {
                if result.ok == true { return .sent }
                let status = result.status ?? "error"
                let message = Self.nonEmpty(result.error) ?? "Send failed."
                switch status {
                case "no_composer", "retry_soon":
                    lastNoComposer = message
                case "needs_auth", "logged_out":
                    return .needsLogin(message)
                default:
                    return .failed(message)
                }
            } else if await pageHasJob(webView, jobID: jobID) {
                return .sent
            }
            if attempt < attempts - 1 {
                guard await sleep(milliseconds: 500) else { return .cancelled }
            }
        }
        return .noComposer(lastNoComposer)
    }

    private func poll(context: BatchContext, accountID: UUID, accountName: String, messageID: UUID, webView: WKWebView, jobID: String, boundThreadUrl: String?, expectedNewThread: Bool) async -> TurnOutcome {
        let deadline = Date().addingTimeInterval(Self.pollDeadlineSeconds)
        var consecutiveSilentPolls = 0
        var lastRealText = ""
        var boundThreadUrl = boundThreadUrl
        var boundLockedOrSampled = false
        var mismatchSince: Date? = nil
        var returnAttempts = 0
        let patterns = GroupChatScripts.museAdapter.threadUrlPatterns

        while Date() < deadline {
            guard await sleep(milliseconds: 700) else { return .cancelled }
            guard isCurrent(context) else { return .cancelled }
            // Rebuilt every poll: the bound URL can be captured
            // mid-turn (new side chat formalising), and the poll
            // script's anti-contamination lock keys off it.
            let pollJs = GroupChatScripts.buildGroupPollJs(
                adapter: GroupChatScripts.museAdapter, jobId: jobID,
                memberAlias: accountName, boundThreadUrl: boundThreadUrl,
                expectedNewThread: expectedNewThread
            )
            guard let result = await evaluateJSON(webView, pollJs, as: PollResult.self) else {
                guard isCurrent(context) else { return .cancelled }
                consecutiveSilentPolls += 1
                // ~18 s of silence: the web content process was most
                // likely killed for memory or the page navigated away.
                // Fail this turn cleanly; the prompt was delivered, so
                // the answer may still be in the chat itself.
                if consecutiveSilentPolls >= 25 {
                    updateMessage(messageID, context: context, persist: true) {
                        $0.status = .failed
                        $0.error = "This account's page stopped responding (iOS may have reclaimed it for memory). The prompt was sent — open the account to see the chat itself."
                    }
                    return .failed
                }
                continue
            }
            // Cancel may have landed while the script was running; the
            // transcript writes below are batch-guarded, the transient
            // progress dictionary is not.
            guard isCurrent(context) else { return .cancelled }
            consecutiveSilentPolls = 0
            let text = (result.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            // Dedicated-thread bookkeeping (desktop parity): capture
            // the formal thread URL once anchored, and never read a
            // reply out of a different thread than the bound one.
            let diag = result.diag
            let jsThreadId = (diag?.jsThreadId?.isEmpty == false) ? diag?.jsThreadId : nil
            let anchorConfirmed = diag?.anchorConfirmed ?? false
            let boundId = boundThreadUrl.flatMap { GroupThreadHelper.threadIdFromUrl($0) }
            let staleRecovery = GroupThreadHelper.staleBoundRecovery(
                expectedNewThread: expectedNewThread,
                boundThreadId: boundId,
                currentThreadId: jsThreadId,
                anchorConfirmed: anchorConfirmed,
                anchorEvidence: diag?.anchorEvidence,
                boundLockedOrSampled: boundLockedOrSampled
            )
            if boundThreadUrl == nil || staleRecovery {
                if let captured = GroupThreadHelper.captureThreadUrl(
                    wvUrl: webView.url?.absoluteString ?? "",
                    jsLocationHref: diag?.locationHref,
                    anchored: anchorConfirmed || staleRecovery,
                    patterns: patterns
                ), captured != boundThreadUrl {
                    boundThreadUrl = captured
                    saveThreadBinding(context: context, accountID: accountID, url: captured)
                }
            }
            let boundIdNow = boundThreadUrl.flatMap { GroupThreadHelper.threadIdFromUrl($0) }
            let managerMismatch = GroupThreadHelper.boundThreadUrlMismatch(
                currentUrl: webView.url?.absoluteString ?? "",
                boundThreadUrl: boundThreadUrl
            )
            let diffFormal = boundIdNow != nil && jsThreadId != nil && boundIdNow != jsThreadId
            let anchorTrusted = anchorConfirmed && !diffFormal
            if anchorTrusted && boundIdNow != nil { boundLockedOrSampled = true }
            let mismatchBlocked = GroupThreadHelper.urlMismatchBlocked(
                managerUrlMismatch: managerMismatch,
                managerUrlMatch: boundThreadUrl != nil && !managerMismatch,
                jsUrlMismatch: diag?.jsUrlMismatch ?? false,
                jsUrlMatch: diag?.urlMatch == true,
                anchorTrusted: anchorTrusted,
                boundThreadId: boundIdNow,
                currentThreadId: jsThreadId,
                staleBoundRecovery: staleRecovery
            )
            if mismatchBlocked && result.state != "done" {
                if mismatchSince == nil { mismatchSince = Date() }
                let mismatchMs = Int(Date().timeIntervalSince(mismatchSince ?? Date()) * 1000)
                if GroupThreadHelper.mismatchPreservedDone(
                    mismatchMs: mismatchMs, candidateLen: lastRealText.count
                ) {
                    updateMessage(messageID, context: context, persist: true) {
                        $0.content = lastRealText
                        $0.status = .done
                        $0.error = nil
                    }
                    return .success(TurnSuccess(
                        accountID: accountID, name: accountName, reply: lastRealText))
                }
                // Mobile never navigate-recovers mid-poll (that would
                // drop the in-page job); "navigate_recover" degrades
                // to another return-click, then the 180s error.
                let action = GroupThreadHelper.mismatchAction(
                    isForeground: false,
                    mismatchMs: mismatchMs,
                    returnAttempts: returnAttempts,
                    navigateRecoveryDone: false,
                    hasCandidate: !lastRealText.isEmpty
                )
                if mismatchMs >= 180_000 {
                    updateMessage(messageID, context: context, persist: true) {
                        $0.status = .failed
                        $0.error = "This member's page left its dedicated chat. Switch back to the original chat and retry."
                    }
                    return .failed
                } else if action == "return" || action == "navigate_recover",
                   let bound = boundThreadUrl {
                    returnAttempts += 1
                    _ = await evaluateJSON(
                        webView,
                        GroupChatScripts.buildGroupReturnToThreadJs(boundThreadUrl: bound),
                        as: ClickResult.self
                    )
                } else if action == "error_background" || action == "error_foreground" {
                    updateMessage(messageID, context: context, persist: true) {
                        $0.status = .failed
                        $0.error = "This member's page left its dedicated chat. Switch back to the original chat and retry."
                    }
                    return .failed
                }
                continue
            }
            mismatchSince = nil

            switch result.state ?? "streaming" {
            case "streaming":
                if result.transient == true {
                    if lastRealText.isEmpty && !text.isEmpty {
                        progressByMessage[messageID] = text
                    }
                } else if !text.isEmpty && text != lastRealText {
                    boundLockedOrSampled = true
                    lastRealText = text
                    progressByMessage.removeValue(forKey: messageID)
                    // Streaming text is not persisted every 700 ms; the
                    // terminal transition writes the final reply.
                    updateMessage(messageID, context: context, persist: false) { $0.content = text }
                }
            case "done":
                let reply = text.isEmpty ? lastRealText : text
                updateMessage(messageID, context: context, persist: true) {
                    if !reply.isEmpty { $0.content = reply }
                    $0.status = .done
                    $0.error = nil
                }
                return .success(TurnSuccess(accountID: accountID, name: accountName, reply: reply))
            case "stalled_retry", "sending_stall_reconcile":
                // Desktop reloads and resends here. iOS will not risk a
                // duplicate prompt; the user can see the chat in one tap.
                updateMessage(messageID, context: context, persist: true) {
                    $0.status = .failed
                    $0.error = "The message looks stuck in \"sending\" on this account. It was not resent automatically, to avoid sending it twice — open the account to check the chat."
                }
                return .failed
            case "needs_auth":
                updateMessage(messageID, context: context, persist: true) {
                    $0.status = .needsLogin
                    $0.error = Self.nonEmpty(result.error) ?? "This account needs attention on its own page."
                }
                return .failed
            default:
                let message = Self.nonEmpty(result.error) ?? "Reply error."
                updateMessage(messageID, context: context, persist: true) {
                    // The poll script's own timeout wording (95 s with no
                    // reply, 20 s unsent) is a timeout, not a generic
                    // failure. Partial text, if any was ever read, stays
                    // on the message.
                    $0.status = Self.isTimeoutMessage(message) ? .timedOut : .failed
                    $0.error = message
                }
                return .failed
            }
        }

        updateMessage(messageID, context: context, persist: true) {
            $0.status = .timedOut
            $0.error = lastRealText.isEmpty
                ? "No reply after 5 minutes. The prompt was sent — open the account to check the chat."
                : "Still working after 5 minutes, so this may be a partial reply. Open the account to see the rest."
        }
        return .failed
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    /// Matches the verbatim poll script's timeout messages. If the desktop
    /// wording ever changes this only mislabels a timeout as a failure —
    /// the message itself is always shown as-is.
    private static func isTimeoutMessage(_ message: String) -> Bool {
        message.contains("but no new reply was received")
            || message.contains("No new reply detected after sending")
            || message.contains("No send request detected")
            || message.contains("sending was not triggered automatically")
    }

    // MARK: - Page helpers

    /// Waits for a muse.ai page to exist and stop loading. A brand-new
    /// web view has no URL at all until WebViewManager finishes seeding
    /// cookies and starts the first load, so "no URL yet" is a normal
    /// early state, not an error. A page whose loading flag never clears
    /// (long-lived connections can do that) is accepted after 20 s — the
    /// send loop's own retries are the real readiness check.
    private func waitForPage(_ webView: WKWebView, context: BatchContext) async -> Bool {
        let start = Date()
        while Date().timeIntervalSince(start) < 35 {
            if !isCurrent(context) { return false }
            if let url = webView.url, url.host?.hasSuffix("muse.ai") == true {
                if !webView.isLoading { return true }
                if Date().timeIntervalSince(start) > 20 { return true }
            }
            guard await sleep(milliseconds: 250) else { return false }
        }
        return webView.url != nil
    }

    /// Installs the desktop rAF shim + fetch hook into the live page (both
    /// install-guarded; see GroupChatScripts for the honest limits), then
    /// desktop's wake-and-settle: focus/visibility/pageshow events, and a
    /// few extra beats while the page says it is reconnecting.
    private func installHooksAndWake(_ webView: WKWebView) async {
        _ = try? await webView.evaluateJavaScript(GroupChatScripts.backgroundRafInitJs)
        _ = try? await webView.evaluateJavaScript(GroupChatScripts.netHookInitJs)
        let connecting = await evaluateJSON(webView, GroupChatScripts.wakeGroupWebViewJs, as: WakeResult.self)?.connecting == true
        _ = await sleep(milliseconds: 380)
        if connecting {
            for _ in 0..<7 {
                guard await sleep(milliseconds: 450) else { return }
                let still = await evaluateJSON(webView, GroupChatScripts.wakeGroupWebViewJs, as: WakeResult.self)?.connecting == true
                if !still { break }
            }
        }
    }

    /// True when the visible chat composer already holds text. Uses the
    /// adapter's own composer selectors and the same rough visibility /
    /// not-a-search-box rules as the send script, but only to answer one
    /// question — it never touches the page.
    private func composerHasDraft(_ webView: WKWebView) async -> Bool {
        let adapterJSON = GroupChatScripts.jsonString(GroupChatScripts.museAdapter)
        let js = """
        (() => { try {
          const adapter = \(adapterJSON);
          const usable = (el) => {
            if (!el || el.disabled || el.readOnly) return false;
            const r = el.getBoundingClientRect();
            if (r.width < 80 || r.height < 16) return false;
            const ph = ((el.getAttribute('placeholder') || el.getAttribute('aria-label') || '') + '').toLowerCase();
            if (/\\b(search|filter)\\b|搜索|筛选/.test(ph)) return false;
            return true;
          };
          for (const sel of (adapter.composerSelectors || [])) {
            try {
              const matched = Array.from(document.querySelectorAll(sel)).filter(usable);
              if (matched.length > 0) {
                matched.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
                const el = matched[0];
                return JSON.stringify({ draft: ((el.value || el.innerText || '') + '').trim().length > 0 });
              }
            } catch (_) {}
          }
          return JSON.stringify({ draft: false });
        } catch (_) { return JSON.stringify({ draft: false }); } })();
        """
        return await evaluateJSON(webView, js, as: DraftResult.self)?.draft == true
    }

    private func pageHasJob(_ webView: WKWebView, jobID: String) async -> Bool {
        let jobJSON = GroupChatScripts.jsonString(jobID)
        let js = "Boolean(window.__museGroupJobs && window.__museGroupJobs[\(jobJSON)])"
        return (try? await webView.evaluateJavaScript(js)) as? Bool ?? false
    }

    private func evaluateJSON<T: Decodable>(_ webView: WKWebView, _ js: String, as type: T.Type) async -> T? {
        guard let raw = (try? await webView.evaluateJavaScript(js)) as? String,
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - State plumbing

    /// Members whose accounts still exist, in group order, deduplicated.
    /// Signed-out accounts stay eligible on purpose (see the header):
    /// their turn reports `.needsLogin` instead of vanishing.
    private func eligibleMembers(of group: GroupChatGroup, accounts: AccountStore) -> [EligibleMember] {
        var seen = Set<UUID>()
        var out: [EligibleMember] = []
        for member in group.members {
            guard seen.insert(member.accountID).inserted,
                  let account = accounts.account(id: member.accountID) else { continue }
            out.append(EligibleMember(account: account, role: member.role))
        }
        return out
    }

    private func isCurrent(_ context: BatchContext) -> Bool {
        activeBatch?.id == context.id && !Task.isCancelled
    }

    /// The one write path into the transcript during a batch. Guarded by
    /// batch identity, so a straggler from a cancelled batch writes
    /// nowhere; a group or message deleted mid-batch is simply absent.
    private func updateMessage(_ messageID: UUID, context: BatchContext, persist: Bool, _ mutate: (inout GroupChatMessage) -> Void) {
        guard activeBatch?.id == context.id else { return }
        context.groups.mutateGroup(id: context.groupID, persist: persist) { group in
            guard let index = group.messages.firstIndex(where: { $0.id == messageID }) else { return }
            mutate(&group.messages[index])
        }
    }

    /// False when cancelled, so callers can bail with one guard.
    private func sleep(milliseconds: Int) async -> Bool {
        do {
            try await Task.sleep(nanoseconds: UInt64(max(0, milliseconds)) * 1_000_000)
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}

// MARK: - JS result shapes (all optional: page data is never trusted)

private struct SendResult: Decodable {
    var ok: Bool?
    var status: String?
    var error: String?
}

private struct PollResult: Decodable {
    var state: String?
    var text: String?
    var transient: Bool?
    var error: String?
    var diag: PollDiag?
}

/// The poll script's anti-contamination diagnostics (upstream
/// 2995c73): which thread the page is really on, whether the sent
/// prompt anchored there, and delivery/stall evidence.
private struct PollDiag: Decodable {
    var locationHref: String?
    var jsThreadId: String?
    var anchorConfirmed: Bool?
    var anchorEvidence: String?
    var jsUrlMismatch: Bool?
    var urlMatch: Bool?
    var deliveryEvidence: String?
    var statusTextKind: String?
    var sendingStatusMs: Int?
    var candidateLength: Int?
    var assistantTurnPresent: Bool?
    var stillUnsent: Bool?
    var composerHasPrompt: Bool?
    var newThreadCreated: Bool?
    var signals: [String]?
}

/// Thread-probe result shape (buildGroupThreadProbeJs).
private struct ThreadProbeResult: Decodable {
    var url: String?
    var pathname: String?
    var hasComposer: Bool?
    var composerEmpty: Bool?
    var loggedOut: Bool?
    var pageError: Bool?
    var messageNodeCount: Int?
    var messageListTextLength: Int?
    var mainTextLength: Int?

    var asDict: [String: Any] {
        var d: [String: Any] = [:]
        if let url { d["url"] = url }
        if let pathname { d["pathname"] = pathname }
        if let hasComposer { d["hasComposer"] = hasComposer }
        if let composerEmpty { d["composerEmpty"] = composerEmpty }
        if let loggedOut { d["loggedOut"] = loggedOut }
        if let pageError { d["pageError"] = pageError }
        if let messageNodeCount { d["messageNodeCount"] = messageNodeCount }
        if let messageListTextLength { d["messageListTextLength"] = messageListTextLength }
        if let mainTextLength { d["mainTextLength"] = mainTextLength }
        return d
    }
}

private struct ClickResult: Decodable {
    var clicked: Bool?
}

private struct WakeResult: Decodable {
    var connecting: Bool?
}

private struct DraftResult: Decodable {
    var draft: Bool?
}
