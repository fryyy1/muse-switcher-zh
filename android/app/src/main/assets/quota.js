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
