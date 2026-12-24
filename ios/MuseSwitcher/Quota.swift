import Foundation
import Combine
import WebKit

/// One quota reading for one account: the base plan (free or paid) plus,
/// when the backend reports one, the additional / top-up token balance.
///
/// Ported from the desktop fork's `QuotaDetail`
/// (ms-fork v1.7.3, macos/Sources/Models.swift:10-19). The `extra*` fields
/// are nil whenever Muse's subscription response carries no top-up — no
/// top-up row label and no positive `topupTotal` — exactly as on desktop.
/// An account that never bought additional tokens will simply have no
/// extra row; that is the backend's answer, not a read failure.
struct QuotaSnapshot: Codable, Equatable {
    var planLabel: String
    var planValue: String
    var planSubtext: String?
    var planUsedPercent: Int?
    var extraLabel: String?
    var extraValue: String?
    var extraSubtext: String?
    var extraUsedPercent: Int?
    /// When the detail was actually obtained in the page (stamped by the
    /// injected script), not merely when Swift last looked at it. A reading
    /// restored from the page's localStorage keeps its original time.
    var checkedAt: Date

    var planRemainingPercent: Int? { planUsedPercent.map { max(0, min(100, 100 - $0)) } }
    var extraRemainingPercent: Int? { extraUsedPercent.map { max(0, min(100, 100 - $0)) } }
}

/// Reads Muse quota out of each account's own WKWebView, the same way the
/// desktop fork does — there is no public quota API and nothing is scraped
/// from the visible DOM:
///
/// 1. `userScriptSource` is injected at document start. It hooks the page's
///    Turbopack chunk loader to find muse.ai's own
///    `fetchSubscriptionAction` server action (falling back to scanning the
///    `/_next/static/` script bundles, then to a hard-coded action id from
///    the desktop code), and passively inspects same-page JSON fetch /
///    WebSocket payloads for a subscription object.
/// 2. The subscription object is mapped in-page by the desktop's
///    `mapMuseSub`: plan from `usage.percentUsed` / `quotaStatus` /
///    `state` plus the server's own row labels, additional tokens from
///    `topupBalance` / `topupTotal` / `topupRowValueLabel`. The result
///    lives in `window.__museQuotaDetail` and the page's localStorage.
/// 3. `refresh` triggers `window.__museRefreshBackendQuota(true)` (plus the
///    desktop session check, so a logged-out account clears its stale
///    in-page detail instead of reporting it as fresh), waits for the
///    in-flight flag to settle, then reads the detail back as JSON.
///
/// This is inherently fragile against Muse backend / bundler changes —
/// the Turbopack internals, the server-action name, and the subscription
/// field names are all undocumented. When it breaks it breaks quietly:
/// no new snapshot, the previous one stays, nothing is invented.
struct ScheduledTaskItem: Codable, Equatable, Identifiable {
    var title: String
    var schedule: String
    var nextRun: String
    var status: String
    var source: String
    var id: String { title + "|" + schedule + "|" + nextRun }
}

/// One hour of observed plan-quota consumption (upstream hourly ledger,
/// mobile form: positive planUsedPercent deltas between readings).
struct UsageHourBucket: Codable, Equatable {
    var hourStartMs: Int64
    var accountID: String
    var quotaDeltaPercent: Double
    var readings: Int
}

@MainActor
final class QuotaService: ObservableObject {
    static let shared = QuotaService()

    @Published private(set) var snapshots: [UUID: QuotaSnapshot] = [:]
    @Published private(set) var refreshing: Set<UUID> = []
    @Published private(set) var scheduledByAccount: [UUID: [ScheduledTaskItem]] = [:]
    @Published private(set) var hourlyBuckets: [UsageHourBucket] = []

    /// Minimum gap between automatic (non-forced) reads of one account.
    private static let autoRefreshInterval: TimeInterval = 30

    /// When Swift last successfully read a detail for an account this
    /// session. Deliberately separate from `QuotaSnapshot.checkedAt`:
    /// a snapshot restored from disk must not block the first real read
    /// after launch, and an old in-page detail must not cause a re-read
    /// loop.
    private var lastSuccessfulReadAt: [UUID: Date] = [:]

    /// Accounts deleted this session. A quota read can still be in flight
    /// when its account is deleted — the task retains the discarded web
    /// view, and the in-page detail survives stopLoading and the data
    /// store purge — so without this tombstone that read would publish a
    /// fresh snapshot and write it back into the disk cache moments after
    /// forget(accountIDs:) cleared it. Account UUIDs are never reused,
    /// so an ID here can never block a real account; the set only ever
    /// holds this session's deletions.
    private var forgottenAccountIDs: Set<UUID> = []

    private let cacheURL: URL
    private let hourlyURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        self.cacheURL = support.appendingPathComponent("quota-cache.json")
        self.hourlyURL = support.appendingPathComponent("usage-hourly.json")
        loadCache()
        loadHourly()
    }

    // MARK: - Refresh

    /// Triggers a backend quota fetch inside `webView` and publishes the
    /// result. Safe to call often:
    ///
    /// - A read already in flight for the account always wins.
    /// - Without `force`, a call is ignored when this session already read
    ///   the account successfully less than 30 seconds ago. No snapshot
    ///   yet, or only a disk-restored one, always reads.
    /// - `force: true` (the manual refresh button) skips the 30-second
    ///   rule and also bypasses the script's own 90-second backend cache,
    ///   so a tap always does real work unless a read is already running.
    ///
    /// Failure — page not loaded, not logged in, backend changed, JS error —
    /// leaves any previous snapshot untouched.
    func refresh(accountID: UUID, webView: WKWebView, force: Bool = false) {
        guard !forgottenAccountIDs.contains(accountID) else { return }
        guard !refreshing.contains(accountID) else { return }
        if !force, snapshots[accountID] != nil,
           let last = lastSuccessfulReadAt[accountID],
           Date().timeIntervalSince(last) < Self.autoRefreshInterval {
            return
        }
        refreshing.insert(accountID)
        Task { [weak self] in
            guard let self else { return }
            defer { self.refreshing.remove(accountID) }
            await self.performRefresh(accountID: accountID, webView: webView)
        }
    }

    private func performRefresh(accountID: UUID, webView: WKWebView) async {
        // Same trigger as desktop AppController.probeAccountView, minus the
        // identity refresh this port does not carry.
        let triggerJs = """
        (() => {
          try {
            if (typeof window.__museVerifySession === 'function') window.__museVerifySession(true);
            if (typeof window.__museRefreshBackendQuota === 'function') window.__museRefreshBackendQuota(true);
          } catch (_) {}
        })();
        """
        _ = try? await webView.evaluateJavaScript(triggerJs)

        // Desktop waits up to ~3.6s in 720ms steps; give a phone network a
        // little longer, and stop as soon as the backend call settles
        // (including "function missing / Turbopack not ready", where the
        // flag was never set).
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(720))
            let inflight = (try? await webView.evaluateJavaScript("Boolean(window.__museQuotaInflight)")) as? Bool ?? false
            if !inflight { break }
        }

        // The forgotten check sits after the last await, in the same
        // main-actor stretch as publishing below: if the account was
        // deleted while this read was in flight, nothing is published
        // or re-cached for it.
        if let schedRaw = (try? await webView.evaluateJavaScript(Self.readScheduledJs)) as? String,
           let schedData = schedRaw.data(using: .utf8),
           let tasks = try? JSONDecoder().decode([ScheduledTaskItem].self, from: schedData),
           !forgottenAccountIDs.contains(accountID) {
            scheduledByAccount[accountID] = Array(tasks.prefix(40))
        }
        guard let raw = (try? await webView.evaluateJavaScript(Self.readDetailJs)) as? String,
              !forgottenAccountIDs.contains(accountID),
              let data = raw.data(using: .utf8),
              let result = try? JSONDecoder().decode(ReadResult.self, from: data),
              let snapshot = result.snapshot else {
            return // keep whatever we had; never publish a guess
        }
        lastSuccessfulReadAt[accountID] = Date()
        // Never let an older in-page/localStorage detail overwrite a newer
        // snapshot we already hold.
        if let existing = snapshots[accountID], existing.checkedAt > snapshot.checkedAt {
            return
        }
        recordHourlyDelta(accountID: accountID, previous: snapshots[accountID], next: snapshot)
        snapshots[accountID] = snapshot
        saveCache()
    }

    /// Reads `window.__museQuotaDetail`, falling back to the page's
    /// localStorage cache only when it carries the timestamp this port
    /// stamps next to it — an undated cache entry would masquerade as a
    /// fresh reading. Returns a JSON string, or null.
    private static let readDetailJs = """
    (() => {
      try {
        let detail = window.__museQuotaDetail || null;
        let at = (typeof window.__museQuotaDetailAt === 'number') ? window.__museQuotaDetailAt : null;
        if (!detail) {
          const c = localStorage.getItem('__muse_cached_quota_detail_v2__');
          const ca = Number(localStorage.getItem('__muse_cached_quota_detail_v2_at__'));
          if (c && ca > 0) { detail = JSON.parse(c); at = ca; }
        }
        if (!detail) return null;
        return JSON.stringify({ detail: detail, at: at || Date.now() });
      } catch (_) { return null; }
    })();
    """

    // MARK: - Deletion

    /// Drops everything held for deleted accounts — snapshot, refreshing
    /// flag, throttle stamp — and rewrites the disk cache once, however
    /// many accounts went away. The IDs are tombstoned for the rest of
    /// the session (see forgottenAccountIDs), so a read still in flight
    /// for one of them cannot bring its snapshot back; that task's own
    /// `defer` removing the refreshing flag afterwards is a no-op.
    /// Called by AccountStore.removeAccounts, the only delete path.
    func forget(accountIDs: Set<UUID>) {
        guard !accountIDs.isEmpty else { return }
        forgottenAccountIDs.formUnion(accountIDs)
        for id in accountIDs {
            snapshots.removeValue(forKey: id)
            scheduledByAccount.removeValue(forKey: id)
            lastSuccessfulReadAt.removeValue(forKey: id)
        }
        refreshing.subtract(accountIDs)
        hourlyBuckets.removeAll { accountIDs.contains(UUID(uuidString: $0.accountID) ?? UUID()) }
        saveHourly()
        saveCache()
    }

    // MARK: - Hourly usage + scheduled

    private func recordHourlyDelta(accountID: UUID, previous: QuotaSnapshot?, next: QuotaSnapshot) {
        guard let prevUsed = previous?.planUsedPercent, let nextUsed = next.planUsedPercent else { return }
        let delta = Double(nextUsed - prevUsed)
        // A reset (negative) or an unchanged reading is not consumption.
        guard delta > 0, delta <= 100 else { return }
        let hourMs = Int64(Date().timeIntervalSince1970 * 1000) / 3_600_000 * 3_600_000
        if let idx = hourlyBuckets.firstIndex(where: { $0.hourStartMs == hourMs && $0.accountID == accountID.uuidString }) {
            hourlyBuckets[idx].quotaDeltaPercent += delta
            hourlyBuckets[idx].readings += 1
        } else {
            hourlyBuckets.append(UsageHourBucket(
                hourStartMs: hourMs, accountID: accountID.uuidString,
                quotaDeltaPercent: delta, readings: 1))
        }
        let cutoff = hourMs - 48 * 3_600_000
        hourlyBuckets.removeAll { $0.hourStartMs < cutoff }
        saveHourly()
    }

    /// Rolling 24h series (oldest first), total delta % per hour.
    func hourlySeries24h(now: Date = Date()) -> [(hourStart: Date, deltaPercent: Double)] {
        let current = Int64(now.timeIntervalSince1970 * 1000) / 3_600_000 * 3_600_000
        return (0..<24).map { offset in
            let start = current - Int64(23 - offset) * 3_600_000
            let total = hourlyBuckets.filter { $0.hourStartMs == start }
                .reduce(0.0) { $0 + $1.quotaDeltaPercent }
            return (Date(timeIntervalSince1970: TimeInterval(start) / 1000), total)
        }
    }

    private func loadHourly() {
        guard let data = try? Data(contentsOf: hourlyURL),
              let decoded = try? JSONDecoder().decode([UsageHourBucket].self, from: data) else { return }
        hourlyBuckets = decoded
    }

    private func saveHourly() {
        guard let data = try? JSONEncoder().encode(hourlyBuckets) else { return }
        try? data.write(to: hourlyURL, options: .atomic)
    }

    private static let readScheduledJs = """
    (() => {
      try {
        let tasks = Array.isArray(window.__museScheduledTasks) ? window.__museScheduledTasks : [];
        if (!tasks.length) {
          const raw = localStorage.getItem('__muse_cached_scheduled_tasks_v1__');
          const parsed = raw ? JSON.parse(raw) : null;
          if (parsed && Array.isArray(parsed.tasks)) tasks = parsed.tasks;
        }
        return JSON.stringify(tasks.slice(0, 40).map((t) => ({
          title: String(t.title || ''), schedule: String(t.schedule || ''),
          nextRun: String(t.nextRun || ''), status: String(t.status || ''),
          source: String(t.source || 'network')
        })));
      } catch (_) { return '[]'; }
    })();
    """

    // MARK: - Disk cache

    /// `[account UUID string: snapshot]` in Application Support, so the
    /// dashboard shows the last known quota immediately at launch instead
    /// of blanks. Deleting an account removes its entry (forget above);
    /// an entry left by a build from before that is simply never looked up.
    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: QuotaSnapshot].self, from: data) else { return }
        var restored: [UUID: QuotaSnapshot] = [:]
        for (key, snapshot) in decoded {
            if let id = UUID(uuidString: key) { restored[id] = snapshot }
        }
        snapshots = restored
    }

    private func saveCache() {
        let keyed = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.key.uuidString, $0.value) })
        guard let data = try? JSONEncoder().encode(keyed) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }

    // MARK: - Injected script

    /// WKUserScript source: inject at `.atDocumentStart`, `forMainFrameOnly: false`.
    /// (Desktop registers it main-frame-only; the script itself returns
    /// immediately unless it is the top frame of an https muse.ai page,
    /// so registering it for all frames changes nothing but is harmless
    /// if the coordinator prefers one registration style.)
    ///
    /// Quota-only port of `MuseScripts.runtimeInitJs`
    /// (ms-fork v1.7.3, macos/Sources/MuseScripts.swift:163-623), extracted
    /// verbatim where kept: auth invalidation, `setQuota` / `saveDetail`,
    /// `mapMuseSub`, the Turbopack hook, `__museVerifySession`,
    /// `__museRefreshBackendQuota`, and the fetch / WebSocket inspectors.
    /// Dropped: identity/email/avatar extraction and
    /// `__museRefreshIdentity`, login-form typing tracker, profile-action
    /// scan, the `remaining_credits` text-only fallback (it never produced
    /// a detail), auto-approve watcher, slash palette, Space iframe bridge,
    /// group chat / relay / HUD. The desktop script contains no
    /// `window.webkit.messageHandlers` calls, so no native bridge had to be
    /// stubbed. Two additions, both in `saveDetail` / `markAuthInvalid`:
    /// a `__museQuotaDetailAt` timestamp (plus a sibling localStorage key)
    /// so `checkedAt` is honest, and the install guard renamed to
    /// `__museQuotaRuntimeInstalled` so it cannot collide with a future
    /// runtime script. No page-detection matchers were translated or altered.
    static let userScriptSource: String = #"""
    (() => {
      try {
        if (location.protocol !== 'https:') return;
        if (window !== window.top) return;
        if (window.__museQuotaRuntimeInstalled) return;
        window.__museQuotaRuntimeInstalled = true;

        const initHost = (location.hostname || '').toLowerCase();
        const isMuseHost = initHost === 'muse.ai' || initHost.endsWith('.muse.ai');
        const origFetch = window.fetch;
        const authCheck = window.__museAuthCheck || { status: 'unknown', reason: '', checkedAt: 0, inflight: false, failCount: 0 };
        window.__museAuthCheck = authCheck;

        const markAuthInvalid = (reason) => {
          authCheck.failCount = (authCheck.failCount || 0) + 1;
          authCheck.reason = String(reason || 'unauthorized'); authCheck.checkedAt = Date.now();
          // Upstream 947d9e6: >=2 core-auth 401s before invalid; transient
          // proxy/WAF/network blips must not show false logged-out.
          if (authCheck.failCount >= 2) {
            authCheck.status = 'invalid';
            window.__museQuota = null; window.__museQuotaDetail = null; window.__museScheduledTasks = [];
            try { localStorage.removeItem('__muse_cached_quota__'); localStorage.removeItem('__muse_cached_quota_detail_v2__'); localStorage.removeItem('__muse_cached_quota_detail_v2_at__'); localStorage.removeItem('__muse_cached_scheduled_tasks_v1__'); } catch (_) {}
          }
        };
        const markAuthOk = () => { authCheck.failCount = 0; authCheck.status = 'ok'; authCheck.reason = ''; authCheck.checkedAt = Date.now(); };

        const setQuota = (text, pct) => {
          if (!text) return;
          const cleanPct = typeof pct === 'number' && Number.isFinite(pct) ? Math.max(0, Math.min(100, Math.round(pct))) : null;
          const obj = { text: String(text).slice(0, 48), pct: cleanPct };
          window.__museQuota = obj;
          try { localStorage.setItem('__muse_cached_quota__', JSON.stringify(obj)); } catch (_) {}
        };
        const saveDetail = (detail) => {
          if (!detail || !detail.planLabel) return;
          window.__museQuotaDetail = detail; window.__museQuotaDetailAt = Date.now();
          try { localStorage.setItem('__muse_cached_quota_detail_v2__', JSON.stringify(detail)); localStorage.setItem('__muse_cached_quota_detail_v2_at__', String(window.__museQuotaDetailAt)); } catch (_) {}
          const rem = typeof detail.planUsedPercent === 'number' ? Math.max(0, Math.min(100, 100 - detail.planUsedPercent)) : null;
          setQuota(detail.planValue || detail.planLabel, rem);
        };
        window.__museSaveDetail = saveDetail;

        const mapMuseSub = (node) => {
          if (!node || typeof node !== 'object') return null;
          const s = (node.subscription && typeof node.subscription === 'object' && node.subscription.usage) ? node.subscription : node;
          const u = s.usage;
          if (!u || typeof u !== 'object') return null;
          if (!('state' in u) && !('percentUsed' in u) && !('percent_used' in u) && !('quotaStatus' in u) && !('quota_status' in u)) return null;
          const subType = s.subscriptionType || s.subscription_type || '';
          const tierName = (s.tier && typeof s.tier.name === 'string' && s.tier.name.trim()) || '';
          const planLabel = (typeof s.usageRowLabel === 'string' && s.usageRowLabel.trim()) || (typeof s.usage_row_label === 'string' && s.usage_row_label.trim()) || tierName || (subType === 'PAID' ? 'Paid plan' : subType === 'FREE' ? 'Free plan' : 'Base quota');
          const rawPct = typeof u.percentUsed === 'number' ? u.percentUsed : u.percent_used;
          const qStatus = u.quotaStatus || u.quota_status || '';
          let planUsedPercent = null;
          if (u.state !== 'UNLIMITED' && typeof rawPct === 'number' && Number.isFinite(rawPct)) planUsedPercent = Math.max(0, Math.min(100, Math.round(rawPct)));
          else if (qStatus === 'DEPLETED') planUsedPercent = 100;
          const rawVal = (typeof s.usageRowValueLabel === 'string' && s.usageRowValueLabel.trim()) || (typeof s.usage_row_value_label === 'string' && s.usage_row_value_label.trim()) || '';
          const planValue = rawVal || (u.state === 'UNLIMITED' ? 'Unlimited quota' : planUsedPercent !== null ? ('Used ' + planUsedPercent + '%') : qStatus === 'DEPLETED' ? 'Quota exhausted' : qStatus === 'LOW' ? 'Low quota' : 'Sufficient quota');
          let planSubtext = (typeof s.statusSubtitle === 'string' && s.statusSubtitle.trim()) || (typeof s.usageRowFooter === 'string' && s.usageRowFooter.trim()) || null;
          if (!planSubtext) {
            const rawReset = u.resetsAt ?? u.resets_at;
            if (typeof rawReset === 'number' && rawReset > 1000000000) {
              const d = new Date(rawReset > 100000000000 ? rawReset : rawReset * 1000);
              if (!Number.isNaN(d.getTime())) {
                const diffMs = d.getTime() - Date.now();
                const days = Math.floor(diffMs / 86400000);
                const hours = Math.floor((diffMs % 86400000) / 3600000);
                const countdown = diffMs <= 0 ? 'resetting now' : days > 0 ? ('in ' + days + 'd ' + hours + 'h') : hours > 0 ? ('in ' + hours + 'h') : 'within an hour';
                planSubtext = 'Resets ' + countdown + ' (' + (d.getMonth() + 1) + '/' + d.getDate() + ')';
              }
            }
          }
          const topupVal = (typeof s.topupRowValueLabel === 'string' && s.topupRowValueLabel.trim()) || '';
          const topupBal = typeof s.topupBalance === 'number' ? s.topupBalance : s.topup_balance;
          const topupTot = typeof s.topupTotal === 'number' ? s.topupTotal : s.topup_total;
          let extraLabel = null, extraValue = null, extraSubtext = null, extraUsedPercent = null;
          if (topupVal || (typeof topupTot === 'number' && topupTot > 0)) {
            extraLabel = (typeof s.topupRowLabel === 'string' && s.topupRowLabel.trim()) || 'Extra usage quota';
            if (typeof topupTot === 'number' && topupTot > 0 && typeof topupBal === 'number') extraUsedPercent = Math.max(0, Math.min(100, Math.round(((topupTot - topupBal) / topupTot) * 100)));
            else if (topupVal) {
              const mp = topupVal.match(/(\d{1,3})\s*%/);
              if (mp) extraUsedPercent = Math.max(0, Math.min(100, parseInt(mp[1], 10)));
            }
            extraValue = topupVal || (extraUsedPercent !== null ? ('Used ' + extraUsedPercent + '%') : null);
            extraSubtext = 'Never expires';
          }
          return { planLabel, planValue, planSubtext, planUsedPercent, extraLabel, extraValue, extraSubtext, extraUsedPercent };
        };

        const SKIP_INSPECT_KEYS = new Set([
          'messages', 'message', 'conversation', 'conversations', 'turns', 'history', 'content', 'contents',
          'prompt', 'prompts', 'choices', 'parts', 'examples', 'samples', 'suggestions', 'tool_calls', 'toolCalls', 'delta', 'deltas',
          // Never inspect third-party connected mailboxes / OAuth integrations / MCP connectors as the Meta login email
          'integrations', 'integration', 'connectors', 'connector', 'connected_accounts', 'connectedAccounts',
          'linked_accounts', 'linkedAccounts', 'third_party_accounts', 'thirdPartyAccounts',
          'oauth_accounts', 'oauthAccounts', 'external_accounts', 'externalAccounts',
          'mailboxes', 'mailbox', 'mail_accounts', 'mailAccounts', 'gmail', 'smtp', 'imap',
          'connections', 'connection', 'apps', 'tools', 'plugins', 'mcp', 'mcp_servers', 'mcpServers',
          'channels', 'channel', 'webhooks', 'recipients', 'senders', 'emails', 'from', 'to', 'cc', 'bcc'
        ]);
        // Quota-only trim of the desktop inspectNode: identity/email/avatar extraction,
        // integration-node detection, and the remaining_credits text fallback are dropped
        // (none of them fed __museQuotaDetail; mapMuseSub was called unconditionally).

        // Scheduled tasks (upstream b2dc852, passive only): extract from
        // JSON the page already fetched. No server action is invoked.
        const SCHED_KEY_RE = /(?:scheduled_?tasks?|upcoming_?tasks?|recurring_?tasks?|goal_?scheduled_?tasks?|cron_?jobs?|automations?|routines?|human_?agent_?tasks?)/i;
        const extractScheduled = (node, depth) => {
          if (!node || typeof node !== 'object' || depth > 8) return;
          if (Array.isArray(node)) { for (let i = 0; i < node.length && i < 40; i++) extractScheduled(node[i], depth + 1); return; }
          const keys = Object.keys(node);
          for (const k of keys.slice(0, 40)) {
            const v = node[k];
            if (SCHED_KEY_RE.test(k) && Array.isArray(v)) {
              const found = [];
              for (const item of v.slice(0, 40)) {
                if (!item || typeof item !== 'object') continue;
                const title = String(item.title || item.name || item.label || item.prompt || item.description || '').slice(0, 140).trim();
                if (!title) continue;
                const schedule = String(item.schedule_description || item.scheduleDescription || item.schedule_text || item.scheduleText || item.cron_expression || item.cronExpression || item.cron || item.recurrence_rule || item.recurrenceRule || item.recurrence || '').slice(0, 140);
                const nextRun = String(item.next_run_at || item.nextRunAt || item.next_execution_at || item.nextExecutionAt || item.scheduled_at || item.scheduledAt || item.scheduled_for || item.scheduledFor || '').slice(0, 80);
                const status = String(item.status || item.state || (item.enabled === false ? 'paused' : item.enabled === true ? 'enabled' : '')).slice(0, 40);
                found.push({ title, schedule, nextRun, status, source: 'network' });
              }
              if (found.length) {
                const prev = Array.isArray(window.__museScheduledTasks) ? window.__museScheduledTasks : [];
                const seen = new Set(prev.map((t) => t.title + '|' + t.schedule + '|' + t.nextRun));
                const merged = prev.concat(found.filter((t) => !seen.has(t.title + '|' + t.schedule + '|' + t.nextRun))).slice(0, 40);
                window.__museScheduledTasks = merged;
                try { localStorage.setItem('__muse_cached_scheduled_tasks_v1__', JSON.stringify({ tasks: merged, at: Date.now() })); } catch (_) {}
              }
            } else if (v && typeof v === 'object') {
              extractScheduled(v, depth + 1);
            }
          }
        };
        try {
          const cachedSched = JSON.parse(localStorage.getItem('__muse_cached_scheduled_tasks_v1__') || 'null');
          if (cachedSched && Array.isArray(cachedSched.tasks)) window.__museScheduledTasks = cachedSched.tasks.slice(0, 40);
        } catch (_) {}

        const inspectNode = (node, depth, skipSub) => {
          if (!node || typeof node !== 'object' || depth > 10) return;
          if (depth === 0) { try { extractScheduled(node, 0); } catch (_) {} }
          if (Array.isArray(node)) { for (let i = 0; i < node.length && i < 30; i++) inspectNode(node[i], depth + 1, skipSub); return; }
          let nextSkip = Boolean(skipSub);
          if (!nextSkip) { const mapped = mapMuseSub(node); if (mapped) { saveDetail(mapped); nextSkip = true; } }
          const keys = Object.keys(node);
          for (let i = 0; i < keys.length && i < 40; i++) {
            const k = keys[i];
            if (SKIP_INSPECT_KEYS.has(k)) continue;
            const v = node[k];
            if (v && typeof v === 'object') inspectNode(v, depth + 1, nextSkip);
          }
        };

        const inspectText = (txt) => {
          if (typeof txt !== 'string' || txt.length < 2 || txt.length > 600000) return;
          if (!/percent_used|percentUsed|quota_status|quotaStatus|usage_row_value_label|usageRowValueLabel|topup_balance|topupBalance|remaining_credits|credit_balance|out_of_credits|UNLIMITED|email|credits|allowance|balance|usage|tokens|billing|subscription|displayName|display_name|scheduled|recurring|cron|automation|routine|next_run|nextRun/i.test(txt)) return;
          try { inspectNode(JSON.parse(txt), 0, false); return; } catch (_) {}
          const lines = txt.split('\n');
          for (let i = 0; i < lines.length && i < 400; i++) {
            const idx = lines[i].indexOf(':');
            if (idx > 0 && idx < 16) {
              const rest = lines[i].slice(idx + 1).trim();
              if (rest.startsWith('{') || rest.startsWith('[')) { try { inspectNode(JSON.parse(rest), 0, false); } catch (_) {} }
            }
          }
        };

        const scanTpChunk = (chunk) => {
          if (!Array.isArray(chunk)) return;
          for (let i = 0; i < chunk.length; i++) {
            const item = chunk[i];
            if (Array.isArray(item)) { scanTpChunk(item); continue; }
            if (typeof item === 'function') {
              let src = ''; try { src = Function.prototype.toString.call(item); } catch (_) { continue; }
              if (src.includes('fetchSubscriptionAction')) {
                const mAct = src.match(/createServerReference\)\("([0-9a-f]{32,64})"[^)]*"fetchSubscriptionAction"\)/);
                if (mAct) window.__museSubActionId = mAct[1];
                if (i > 0 && typeof chunk[i - 1] === 'number') window.__museSubModId = chunk[i - 1];
              }
              if (src.includes('preloadHatchSettingsData')) {
                const mPre = src.match(/\.A\((\d+)\)\.then\(\(\{preloadHatchSettingsData\b/);
                if (mPre) window.__musePreloadModId = parseInt(mPre[1], 10);
              }
            }
          }
        };

        // Critical: Hook globalThis.TURBOPACK getter/setter AND push() at document_start so chunks loaded later are ALWAYS intercepted!
        if (isMuseHost) {
          try {
            const tpArr = Array.isArray(globalThis.TURBOPACK) ? globalThis.TURBOPACK : [];
            tpArr.forEach(scanTpChunk);
            const origArrPush = Array.prototype.push;
            tpArr.push = function(...items) {
              items.forEach(scanTpChunk);
              return origArrPush.apply(this, items);
            };
            let tpRuntime = (!Array.isArray(globalThis.TURBOPACK) && globalThis.TURBOPACK) ? globalThis.TURBOPACK : null;
            if (tpRuntime && typeof tpRuntime.push === 'function') {
              const origObjPush = tpRuntime.push.bind(tpRuntime);
              tpRuntime.push = function(...items) {
                items.forEach(scanTpChunk);
                return origObjPush(...items);
              };
            } else {
              Object.defineProperty(globalThis, 'TURBOPACK', {
                configurable: true,
                enumerable: true,
                get() { return tpRuntime || tpArr; },
                set(val) {
                  if (val && typeof val === 'object' && !Array.isArray(val) && typeof val.push === 'function') {
                    const origPush = val.push.bind(val);
                    val.push = function(...items) {
                      items.forEach(scanTpChunk);
                      return origPush(...items);
                    };
                    tpRuntime = val;
                    setTimeout(() => {
                      if (typeof window.__museRefreshBackendQuota === 'function') window.__museRefreshBackendQuota(false);
                    }, 1200);
                  } else {
                    tpRuntime = val;
                  }
                }
              });
            }
          } catch (_) {}

          window.__museVerifySession = async (force) => {
            if (authCheck.inflight) return;
            if (!force && authCheck.checkedAt && Date.now() - authCheck.checkedAt < 12000) return;
            const fetchFn = typeof origFetch === 'function' ? origFetch : window.fetch;
            if (typeof fetchFn !== 'function') return;
            authCheck.inflight = true;
            try {
              const r1 = await fetchFn.call(window, '/api/client-version', { credentials: 'same-origin', cache: 'no-store', headers: { Accept: 'application/json' } });
              if (r1 && r1.status === 401) { markAuthInvalid('client_version_401'); return; }
              if (r1 && r1.ok) {
                try { r1.clone().text().then(inspectText).catch(() => {}); } catch (_) {}
                const r2 = await fetchFn.call(window, '/api/auth/check', { method: 'POST', credentials: 'include', cache: 'no-store', headers: { Accept: 'application/json' } });
                if (r2 && r2.status === 401) { markAuthInvalid('auth_check_401'); return; } // 403 = transient WAF/proxy/CSRF, never logout
                if (r2 && r2.ok) { try { r2.clone().text().then(inspectText).catch(() => {}); } catch (_) {} markAuthOk(); return; }
              }
              authCheck.checkedAt = Date.now();
            } catch (_) { authCheck.checkedAt = Date.now(); }
            finally { authCheck.inflight = false; }
          };

          window.__museRefreshBackendQuota = async (force) => {
            if (window.__museQuotaInflight) return;
            if (!force && window.__museQuotaFetchedAt && Date.now() - window.__museQuotaFetchedAt < 90000) return;
            const tpGlobal = globalThis.TURBOPACK;
            if (!tpGlobal || Array.isArray(tpGlobal) || typeof tpGlobal.push !== 'function') return;
            window.__museQuotaInflight = true;
            try {
              if (!window.__museTp) {
                tpGlobal.push(['__muse_init__', 999999991, (ctx) => { window.__museTp = ctx; }]);
                tpGlobal.push(['__muse_run__', { otherChunks: [], runtimeModuleIds: [999999991] }]);
              }
              const tp = window.__museTp;
              if (!tp) return;
              if (!window.__museSubModId && !window.__musePreloadModId && !window.__museScriptsScanned) {
                window.__museScriptsScanned = true;
                for (const sc of Array.from(document.querySelectorAll('script[src*="/_next/static/"]'))) {
                  if (!sc.src) continue;
                  try {
                    const txt = await origFetch.call(window, sc.src, { cache: 'force-cache' }).then((r) => r.text());
                    const mPre = txt.match(/\.A\((\d+)\)\.then\(\(\{preloadHatchSettingsData\b/);
                    if (mPre) window.__musePreloadModId = parseInt(mPre[1], 10);
                    const mAct = txt.match(/createServerReference\)\("([0-9a-f]{32,64})"[^)]*"fetchSubscriptionAction"\)/);
                    if (mAct) window.__museSubActionId = mAct[1];
                    if (window.__musePreloadModId && window.__museSubActionId) break;
                  } catch (_) {}
                }
              }
              if (!window.__museSubModId && window.__musePreloadModId && typeof tp.A === 'function') {
                await tp.A(window.__musePreloadModId).catch(() => {});
              }
              if (window.__museSubModId && typeof tp.i === 'function') {
                const mod = tp.i(window.__museSubModId);
                const fn = mod && (mod.f || mod.default || Object.values(mod).find((x) => typeof x === 'function'));
                if (typeof fn === 'function') {
                  const res = await fn({ includeAgreement: true });
                  inspectNode(res, 0, true);
                  const mapped = mapMuseSub(res);
                  if (mapped) { markAuthOk(); window.__museQuotaFetchedAt = Date.now(); saveDetail(mapped); return; }
                }
              }
              let callServerFn = null;
              if (tp.c && typeof tp.c.values === 'function') {
                for (const m of tp.c.values()) { if (m && m.exports && typeof m.exports.callServer === 'function') { callServerFn = m.exports.callServer; break; } }
              }
              const aid = window.__museSubActionId || '40e0249eeae158685b6a8d0c3b203f53dd4f2c7d63';
              if (callServerFn && aid) {
                const res = await callServerFn(aid, [{ includeAgreement: true }]);
                inspectNode(res, 0, true);
                const mapped = mapMuseSub(res);
                if (mapped) { markAuthOk(); window.__museQuotaFetchedAt = Date.now(); saveDetail(mapped); }
              }
            } catch (_) { /* subscription action failure never invalidates login */ } finally {
              window.__museQuotaInflight = false;
            }
          };

          if (typeof origFetch === 'function') {
            const prevFetch = window.fetch;
            window.fetch = function(...args) {
              const reqUrl = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || '';
              const p = prevFetch.apply(this, args);
              p.then((res) => {
                try {
                  let reqPath = null;
                  try {
                    const parsedUrl = new URL(reqUrl || '', location.origin);
                    if (parsedUrl.origin === location.origin && parsedUrl.pathname.startsWith('/api/')) reqPath = parsedUrl.pathname;
                  } catch (_) {}
                  const ct = (res.headers && res.headers.get('content-type')) || '';
                  if (reqPath && reqPath !== '/api/logout' && reqPath !== '/api/auth/checkpoint/terminate' && !reqPath.startsWith('/api/falco') && reqPath !== '/api/metaconfig/exposure_sessionless' && !reqPath.startsWith('/api/marketing/')) {
                    if (res.status === 401 && (reqPath === '/api/client-version' || reqPath === '/api/auth/check')) {
                      markAuthInvalid('core_auth_401');
                    } else if (res.ok && (reqPath === '/api/client-version' || reqPath === '/api/auth/check' || reqPath.startsWith('/api/messages') || reqPath.startsWith('/api/chat') || reqPath.startsWith('/api/conversations') || reqPath.startsWith('/api/threads'))) {
                      markAuthOk();
                    }
                  }
                  if (res.status !== 204 && !ct.includes('event-stream') && !ct.includes('ndjson') && !ct.includes('text/x-component') && (ct.includes('json') || ct.includes('text/plain'))) {
                    res.clone().text().then(inspectText).catch(() => {});
                  }
                  if (reqUrl.includes('/api/chat') || reqUrl.includes('/api/messages')) {
                    clearTimeout(window.__musePostChatTimer);
                    window.__musePostChatTimer = setTimeout(() => {
                      if (typeof window.__museRefreshBackendQuota === 'function') window.__museRefreshBackendQuota(true);
                    }, 8000);
                  }
                } catch (_) {}
              }).catch(() => {});
              return p;
            };
          }

          const OrigWS = window.WebSocket;
          if (typeof OrigWS === 'function') {
            window.WebSocket = new Proxy(OrigWS, {
              construct(target, args, newTarget) {
                const ws = Reflect.construct(target, args, newTarget);
                ws.addEventListener('message', (ev) => {
                  if (typeof ev.data === 'string') inspectText(ev.data);
                });
                return ws;
              }
            });
          }
        }
      } catch (_) {}
    })();
    """#
}

// MARK: - Tolerant decoding of the in-page detail

/// `{ detail, at }` as returned by `readDetailJs`. The script's own
/// `mapMuseSub` already emits integer percents or null, but the detail can
/// also come back through localStorage or a future script change, so
/// percents accept Int / Double / numeric String and are clamped to 0...100,
/// and blank strings count as absent.
private struct ReadResult: Decodable {
    var detail: RawQuotaDetail
    var at: Double?

    var snapshot: QuotaSnapshot? {
        guard let planLabel = detail.planLabel else { return nil }
        let now = Date()
        var checkedAt = now
        if let at, at > 0 {
            checkedAt = Date(timeIntervalSince1970: at / 1000)
            if checkedAt > now.addingTimeInterval(60) { checkedAt = now }
        }
        return QuotaSnapshot(
            planLabel: planLabel,
            planValue: detail.planValue ?? planLabel,
            planSubtext: detail.planSubtext,
            planUsedPercent: detail.planUsedPercent,
            extraLabel: detail.extraLabel,
            extraValue: detail.extraValue,
            extraSubtext: detail.extraSubtext,
            extraUsedPercent: detail.extraUsedPercent,
            checkedAt: checkedAt
        )
    }
}

private struct RawQuotaDetail: Decodable {
    var planLabel: String?
    var planValue: String?
    var planSubtext: String?
    var planUsedPercent: Int?
    var extraLabel: String?
    var extraValue: String?
    var extraSubtext: String?
    var extraUsedPercent: Int?

    private enum CodingKeys: String, CodingKey {
        case planLabel, planValue, planSubtext, planUsedPercent
        case extraLabel, extraValue, extraSubtext, extraUsedPercent
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planLabel = Self.text(c, .planLabel)
        planValue = Self.text(c, .planValue)
        planSubtext = Self.text(c, .planSubtext)
        planUsedPercent = Self.percent(c, .planUsedPercent)
        extraLabel = Self.text(c, .extraLabel)
        extraValue = Self.text(c, .extraValue)
        extraSubtext = Self.text(c, .extraSubtext)
        extraUsedPercent = Self.percent(c, .extraUsedPercent)
    }

    private static func text(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        guard let raw = try? c.decodeIfPresent(String.self, forKey: key) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func percent(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        var value: Double?
        if let int = try? c.decodeIfPresent(Int.self, forKey: key) {
            value = Double(int)
        } else if let double = try? c.decodeIfPresent(Double.self, forKey: key) {
            value = double
        } else if let string = try? c.decodeIfPresent(String.self, forKey: key) {
            value = Double(string.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "%"))))
        }
        guard let value, value.isFinite else { return nil }
        return max(0, min(100, Int(value.rounded())))
    }
}
