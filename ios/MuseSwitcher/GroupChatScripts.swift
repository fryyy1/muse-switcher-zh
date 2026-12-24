import Foundation

/// JavaScript for Group Chats, extracted PROGRAMMATICALLY (not retyped) from
/// the desktop fork v1.7.3 — the same verbatim pattern Quota.swift used:
///
/// - `backgroundRafInitJs`  macos/Sources/MuseScripts.swift:30-81
/// - `netHookInitJs`        macos/Sources/MuseScripts.swift:118-161
/// - `wakeGroupWebViewJs`   macos/Sources/MuseScripts.swift:1049-1062
/// - `buildGroupSendJs`     macos/Sources/MuseScripts.swift:1064-1463
/// - `buildGroupPollJs`     macos/Sources/MuseScripts.swift (v1.8.6 add-on:
///   upstream 2995c73 dedicated-thread probe/new/return builders, send
///   recoverOnly, poll bound-thread anti-contamination lock + preamble
///   stripping, zh-TW selectors — same bodies as the desktop add-on)
/// - `GroupSiteAdapter`     macos/Sources/Models.swift:287-303 (fields)
/// - `museAdapter`          macos/Sources/Models.swift:890-912 (values)
///
/// Adaptations, complete list: the adapter type is renamed
/// (`SiteAdapterConfig` -> `GroupSiteAdapter`, same Codable fields, so the
/// JSON the JS receives is identical) and the `jsonString` helper is copied
/// from MuseScripts.swift:4-7. The JS bodies are byte-verbatim, Mandarin
/// page-detection matchers included — muse.ai can render in either
/// language, so translating a matcher would break detection.
///
/// Native bridges the desktop scripts expect, and what iOS does about each
/// (checked by grep; there are no `window.webkit.messageHandlers` calls):
/// - `window.__museAuthCheck` — present: Quota.swift's document-start
///   runtime installs it in every account web view.
/// - `window.__museNet` (fetch hook) — desktop installs it at document
///   start; iOS cannot add a user script to an existing web view, so
///   GroupChatEngine evaluates `netHookInitJs` (and the rAF shim) into the
///   page right before sending. Both are install-guarded and idempotent.
///   Honest limit: a fetch reference the page captured before that moment
///   bypasses the hook, so network evidence may be missing on iOS. The
///   poll script already treats `__museNet` as optional everywhere
///   (entries default to [], generating falls back to DOM signals), so
///   missing network evidence degrades detection, it does not break it.
/// - `__museAutoApprove` / `__museScanAutoApprove` /
///   `__museHasPendingApproval` / `__museFindAuthPrompt` — installed by
///   the per-account auto-approve watcher (WebViewManager.swift,
///   AutoApproveScript) in every account web view. The flag is true only
///   for accounts the user explicitly marked; for every other account
///   the scan is a no-op and an approval card mid-answer stalls the
///   reply until the user opens that account and clicks Allow.
/// Desktop `SiteAdapterConfig` (macos/Sources/Models.swift), renamed for
/// iOS group chat. Same Codable fields, so adapter JSON is identical.
struct GroupSiteAdapter: Codable, Equatable {
  var id: String
  var name: String
  var hostPatterns: [String]
  var composerSelectors: [String]
  var sendButtonSelectors: [String]
  var stopButtonSelectors: [String]
  var messageListSelectors: [String]
  var assistantMessageSelectors: [String]
  var newChatSelectors: [String]
  var newChatUrl: String?
  var threadUrlPatterns: [String]
  var transientStatusWords: [String]
  var chatApiPatterns: [String]
  var preferEnterSubmit: Bool
  var asyncAgent: Bool
}

enum GroupChatScripts {
  static func jsonString<T: Encodable>(_ value: T) -> String {
    let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
    return String(data: data, encoding: .utf8) ?? "{}"
  }

  /// The desktop's built-in muse.ai adapter, verbatim values. iOS only
  /// ever loads muse.ai, so the generic adapter and the user-override
  /// machinery are not ported.
  static let museAdapter = GroupSiteAdapter(
    id: "muse",
    name: "Muse · Meta",
    hostPatterns: ["muse.ai", "*.muse.ai"],
    composerSelectors: ["textarea[placeholder*=\"消息\"]", "textarea[placeholder*=\"訊息\"]", "textarea[placeholder*=\"Message\" i]", "textarea"],
    sendButtonSelectors: ["button[aria-label*=\"发送\"]", "button[title*=\"发送\"]", "button[aria-label*=\"傳送\"]", "button[title*=\"傳送\"]", "button[aria-label*=\"送出\"]", "button[title*=\"送出\"]", "button[aria-label*=\"發送\"]", "button[title*=\"發送\"]", "button[aria-label*=\"Send\" i]", "button[title*=\"Send\" i]", "button[type=\"submit\"]"],
    stopButtonSelectors: ["button[aria-label*=\"停止\"]", "button[aria-label*=\"Stop\" i]", "button[data-testid*=\"stop\" i]"],
    messageListSelectors: ["[data-testid=\"message-list\"]"],
    assistantMessageSelectors: ["[data-message-author-role=\"assistant\"]", "[data-testid*=\"assistant\" i]"],
    newChatSelectors: ["button[aria-label*=\"新对话\"]", "button[aria-label*=\"新對話\"]", "button[aria-label*=\"开始旁聊\"]", "button[aria-label*=\"開始旁聊\"]", "button[aria-label*=\"发起旁聊\"]", "button[aria-label*=\"發起旁聊\"]", "button[aria-label*=\"新建旁聊\"]", "button[aria-label*=\"建立旁聊\"]", "button[aria-label*=\"新增旁聊\"]", "button[aria-label*=\"開啟旁聊\"]", "button[aria-label*=\"New side chat\" i]", "button[aria-label*=\"New chat\" i]", "a[aria-label*=\"新對話\"]", "a[aria-label*=\"New chat\" i]", "button[aria-label*=\"新副聊天室\"]", "button[aria-label*=\"新增副聊天室\"]", "button[aria-label*=\"建立副聊天室\"]", "button[aria-label*=\"開始副聊天室\"]", "button[aria-label*=\"開啟副聊天室\"]", "button[title*=\"新副聊天室\"]", "button[title*=\"建立副聊天室\"]", "a[aria-label*=\"新副聊天室\"]", "a[aria-label*=\"建立副聊天室\"]"],
    newChatUrl: "https://muse.ai/",
    threadUrlPatterns: ["/c/", "/chat/", "/thread/", "/s/"],
    transientStatusWords: [
      "正在预热", "预热中", "空闲中", "已连接", "连接中", "正在连接", "仍在发送中", "发送中", "仍在傳送中", "傳送中", "送出中", "正在傳送", "正在送出", "正在發送", "仍在發送中",
      "努力工作中", "工作中", "努力思考中", "检索中", "正在检索", "正在回复", "回复中",
      "正在分析", "分析中", "正在查询", "查询中", "正在处理", "处理中", "正在生成", "生成中",
      "正在准备", "准备中", "搜索中", "正在搜索", "正在搜索网页", "正在联网搜索",
      "Researching channels", "Researching", "Searching", "加载中", "待命中",
    ],
    chatApiPatterns: ["/api/", "/events", "/chat", "/view"],
    preferEnterSubmit: false,
    asyncAgent: true
  )

  static let backgroundRafInitJs: String = #"""
  (() => {
    try {
      if (window.__museRafInstalled) return;
      window.__museRafInstalled = true;
      const origRaf = window.requestAnimationFrame ? window.requestAnimationFrame.bind(window) : null;
      const origCancel = window.cancelAnimationFrame ? window.cancelAnimationFrame.bind(window) : null;
      if (!origRaf) return;
      let nextId = 1;
      const timers = new Map();
      const natives = new Map();
      window.requestAnimationFrame = (cb) => {
        if (typeof cb !== 'function') return 0;
        const id = nextId++;
        if (document.visibilityState === 'hidden') {
          const tid = setTimeout(() => { timers.delete(id); cb(performance.now()); }, 32);
          timers.set(id, tid);
          return id;
        }
        // Race native rAF with a 64ms watchdog timer so occluded WKWebViews / child iframes never stall!
        let fired = false;
        const run = (ts) => {
          if (fired) return;
          fired = true;
          const t = timers.get(id);
          if (t !== undefined) { clearTimeout(t); timers.delete(id); }
          const n = natives.get(id);
          if (n !== undefined) { natives.delete(id); if (origCancel) origCancel(n); }
          cb(ts);
        };
        const tid = setTimeout(() => run(performance.now()), 64);
        timers.set(id, tid);
        const nid = origRaf((ts) => run(ts));
        natives.set(id, nid);
        return id;
      };
      window.cancelAnimationFrame = (id) => {
        if (timers.has(id)) {
          clearTimeout(timers.get(id));
          timers.delete(id);
        }
        if (natives.has(id)) {
          const nid = natives.get(id);
          natives.delete(id);
          if (origCancel) origCancel(nid);
        } else if (origCancel) {
          origCancel(id);
        }
      };
    } catch (_) {}
  })();
  """#

  static let netHookInitJs: String = #"""
  (() => {
    try {
      if (window.__museNet && window.__museNet.installed) return;
      const state = { installed: true, seq: 0, entries: [], wsLastAt: 0, wsText: '', esLastAt: 0, esText: '' };
      window.__museNet = state;
      const TELEMETRY_RE = /google-analytics|googletagmanager|\/_mp\/|\/cdn-cgi\/rum|\/otlp\/|\/pixel\/|\/unread-count|\/consent\/status|\/client-ip|\.(?:js|css|png|jpg|jpeg|svg|woff2?|ico)(?:\?|$)/i;
      const pushEntry = (e) => { state.entries.push(e); if (state.entries.length > 40) state.entries.splice(0, state.entries.length - 40); };
      if (typeof window.fetch === 'function') {
        const origFetch = window.fetch.bind(window);
        window.fetch = function(input, init) {
          let url = '', method = 'GET';
          try {
            url = typeof input === 'string' ? input : (input && input.url ? String(input.url) : '');
            method = ((init && init.method) || (input && input.method) || 'GET').toUpperCase();
          } catch (_) {}
          const p = origFetch(input, init);
          try {
            if (!url || TELEMETRY_RE.test(url)) return p;
            const startedAt = Date.now();
            const entry = { id: ++state.seq, url: url.slice(0, 220), method, startedAt, updatedAt: startedAt, status: 0, contentType: '', isStream: false, done: false, text: '', errorSnippet: '' };
            pushEntry(entry);
            p.then((resp) => {
              try {
                if (!resp) { entry.done = true; return; }
                entry.status = resp.status || 0;
                entry.updatedAt = Date.now();
                const ct = (resp.headers && resp.headers.get ? (resp.headers.get('content-type') || '') : '').toLowerCase();
                entry.contentType = ct;
                if (entry.status >= 400 && resp.clone) {
                  resp.clone().text().then((t) => { entry.errorSnippet = (t || '').replace(/\s+/g, ' ').trim().slice(0, 220); entry.done = true; }).catch(() => { entry.done = true; });
                  return;
                }
                entry.isStream = ct.includes('event-stream') || ct.includes('ndjson') || ct.includes('stream');
                entry.done = !entry.isStream;
              } catch (_) { entry.done = true; }
            }).catch((err) => { entry.done = true; entry.errorSnippet = String(err || '').slice(0, 200); });
          } catch (_) {}
          return p;
        };
      }
    } catch (_) {}
  })();
  """#

  static let wakeGroupWebViewJs: String = #"""
  (() => {
    try {
      window.dispatchEvent(new Event('focus'));
      document.dispatchEvent(new Event('visibilitychange'));
      window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true }));
      const txt = (document.body && document.body.innerText) || '';
      const connecting = /(?:正在连接|连接中|Connecting|Reconnecting|离线|重连中)/i.test(txt.slice(0, 600));
      return JSON.stringify({ connecting });
    } catch (_) {
      return JSON.stringify({ connecting: false });
    }
  })();
  """#

  static func buildGroupThreadProbeJs(adapter: GroupSiteAdapter) -> String {
    let payloadJson = "{\"adapter\":\(jsonString(adapter))}"
    return #"""
    (() => {
      try {
        const adapter = (__PAYLOAD__).adapter;
        const isVis = (el, minW = 16, minH = 12) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < minW || r.height < minH) return false;
          let cur = el;
          for (let d = 0; cur && cur.nodeType === 1 && d < 8; d++) {
            try {
              const st = getComputedStyle(cur);
              if (st.display === 'none' || st.visibility === 'hidden') return false;
              const op = parseFloat(st.opacity);
              if (!Number.isNaN(op) && op < 0.05) return false;
            } catch (_) {}
            cur = cur.parentElement;
          }
          return true;
        };
        const isUsableComposer = (el) => {
          if (!el || el.disabled || el.readOnly) return false;
          if (el.getAttribute('aria-disabled') === 'true') return false;
          if (el.getAttribute('contenteditable') === 'false') return false;
          const type = (el.getAttribute('type') || '').toLowerCase();
          if (type === 'hidden' || type === 'password' || type === 'email' || type === 'search') return false;
          const ph = ((el.getAttribute('placeholder') || el.getAttribute('aria-label') || '') + '').toLowerCase();
          if (/\b(search|filter)\b|搜索|搜尋|筛选|篩選/.test(ph)) return false;
          return isVis(el, 80, 16);
        };
        let composer = null;
        for (const sel of (adapter.composerSelectors || [])) {
          if (!sel) continue;
          try {
            const matched = Array.from(document.querySelectorAll(sel)).filter(isUsableComposer);
            if (matched.length > 0) {
              matched.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
              composer = matched[0];
              break;
            }
          } catch (_) {}
        }
        if (!composer) {
          const candidates = Array.from(document.querySelectorAll('textarea, [contenteditable="true"], [role="textbox"]'))
            .filter((el) => isUsableComposer(el) && isVis(el, 100, 16));
          candidates.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
          composer = candidates[0] || null;
        }
        const clean = (v) => String(v || '').replace(/\s+/g, ' ').trim();
        // Require a creation verb, the word 新, or a leading +: a bare
        // 旁聊/對話/聊天 control usually opens a drawer/list and must not be
        // treated as a new-thread entry.
        const newThreadRe = /^(?:(?:副聊天室|旁聊)\s*[+＋]|[+＋]\s*(?:副聊天室|旁聊|对话|對話|聊天|新建|新增|new)|(?:新建|建立|新增|开始|開始|发起|發起|开启|開啟|创建|創建|开|開)\s*新?(?:副聊天室|旁聊|对话|對話|聊天)|新(?:副聊天室|旁聊|对话|對話|聊天)|(?:new|create|start|open)\s+(?:side\s+)?(?:chat|conversation|thread)|新建|新增|new)\s*(?:[+＋›>])?$/i;
        let hasNewChatButton = false;
        for (const sel of (adapter.newChatSelectors || [])) {
          if (!sel) continue;
          try {
            if (Array.from(document.querySelectorAll(sel)).some((el) => isVis(el, 14, 14) && !el.disabled && el.getAttribute('aria-disabled') !== 'true')) {
              hasNewChatButton = true;
              break;
            }
          } catch (_) {}
        }
        if (!hasNewChatButton) {
          hasNewChatButton = Array.from(document.querySelectorAll('button, a, [role="button"], [role="menuitem"], [role="option"], [role="tab"]'))
            .some((el) => isVis(el, 14, 14) && !el.disabled && el.getAttribute('aria-disabled') !== 'true'
              && (newThreadRe.test(clean((el.innerText || '').split(/\r?\n/)[0] || ''))
                || newThreadRe.test(clean(el.getAttribute('aria-label') || el.getAttribute('title') || ''))));
        }
        const path = (location.pathname || '').toLowerCase();
        const loginInputs = document.querySelectorAll('input[type="password"], input[type="email"]');
        let hasLoginForm = false;
        for (const inp of loginInputs) { if (isVis(inp, 40, 18)) { hasLoginForm = true; break; } }
        // loggedOut is strong evidence only (auth check invalid or a login
        // route). A visible email/password field is reported separately as
        // hasLoginForm: it also appears on settings/profile pages, so the
        // Rust side requires it to persist before calling it logged out.
        const loggedOut = Boolean(
          (window.__museAuthCheck && window.__museAuthCheck.status === 'invalid')
          || /^\/(login|signin|signup|auth)\b/.test(path)
        );
        const bodyTxt = (document.body && document.body.innerText) || '';
        // Only a retry control corroborates a page error. A visible
        // 退出/Log out control is normal chrome on healthy pages and must
        // not turn chat content like a lone "Not found" line into an error.
        const hasRetryBtn = Array.from(document.querySelectorAll('button, a, [role="button"]')).some((el) => {
          if (!isVis(el, 16, 12)) return false;
          const label = clean(el.innerText || el.getAttribute('aria-label') || '');
          return /^(?:重试|重試|再試一次|Try again|Retry)$/i.test(label);
        });
        const pageError = Boolean(
          /^\/blocked\b/.test(path)
          || (/(?:^|\n)\s*(?:出错了|出錯了|Something went wrong|Application Error|应用出错|應用出錯|页面不存在|頁面不存在|Page not found|Not found)\s*(?:\n|$)/i.test(bodyTxt) && hasRetryBtn)
        );
        // DOM evidence for "this is an empty/new conversation": count real
        // message nodes (adapter assistant selectors plus role/bubble
        // markers, excluding page chrome) and measure message-list text.
        // The Rust side compares these before/after a new-chat click; an
        // unknown selector set yields 0/-1 and simply never proves emptiness
        // by itself.
        const messageNodes = new Set();
        const messageSelectors = [...(adapter.assistantMessageSelectors || []),
          '[data-message-author-role]', '[data-role="user"]', '[data-role="assistant"]', '[data-testid="message-bubble"]', '[data-testid="message-text"]', '[data-testid="user-message"]', '[data-testid="assistant-message"]'];
        for (const sel of messageSelectors) {
          if (!sel) continue;
          try {
            document.querySelectorAll(sel).forEach((el) => {
              if (el.closest && el.closest('nav, aside, header, footer, form')) return;
              if (isVis(el, 20, 12)) messageNodes.add(el);
            });
          } catch (_) {}
        }
        // Fallback visible-text measurement for layouts without <main> or a
        // recognised message list. Count text nodes only, excluding
        // navigation/sidebar/header/footer/form chrome and button labels,
        // so chat titles in a drawer do not inflate a blank side chat while
        // a real transcript still measures large.
        const visibleTextLength = (root, cap = 6000) => {
          if (!root) return -1;
          let total = 0;
          try {
            const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
            let node = walker.nextNode();
            while (node) {
              const parent = node.parentElement;
              const text = clean(node.nodeValue || '');
              if (text && parent) {
                const excluded = parent.closest
                  && parent.closest('nav, aside, header, footer, form, script, style, noscript, [role="navigation"], [aria-hidden="true"], button, a, [role="button"], [role="menuitem"], [role="tab"]');
                const inComposer = composer && composer.contains && composer.contains(parent);
                let visible = true;
                try {
                  if (typeof parent.checkVisibility === 'function') {
                    visible = parent.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true });
                  } else {
                    const st = getComputedStyle(parent);
                    visible = st.display !== 'none' && st.visibility !== 'hidden';
                  }
                } catch (_) {}
                if (!excluded && !inComposer && visible) {
                  total += text.length;
                  if (total >= cap) return total;
                }
              }
              node = walker.nextNode();
            }
          } catch (_) { return -1; }
          return total;
        };
        let messageListTextLength = -1;
        const messageListSelectors = [...(adapter.messageListSelectors || []),
          '[data-testid="message-list"]', '[data-testid*="chat-messages" i]',
          '[data-testid*="message-feed" i]', '[data-testid*="messages" i]',
          '[class*="message-list" i]', '[class*="chat-messages" i]'];
        for (const sel of messageListSelectors) {
          if (!sel) continue;
          try {
            const list = Array.from(document.querySelectorAll(sel))
              .find((el) => isVis(el, 120, 40) && !(composer && el.contains && el.contains(composer)));
            if (list) { messageListTextLength = visibleTextLength(list); break; }
          } catch (_) {}
        }
        const composerText = composer
          ? clean(composer.value !== undefined ? composer.value : (composer.innerText || composer.textContent || ''))
          : '';
        const signature = (value) => {
          const text = String(value || '');
          let hash = 2166136261;
          for (let i = 0; i < text.length; i++) {
            hash ^= text.charCodeAt(i);
            hash = Math.imul(hash, 16777619);
          }
          return (hash >>> 0).toString(16);
        };
        const mainEl = document.querySelector('main, [role="main"]');
        const measuredMainTextLength = mainEl ? visibleTextLength(mainEl) : -1;
        // Chat column = smallest composer ancestor tall/wide enough to be
        // the conversation pane; this scopes fallback text away from any
        // non-semantic sidebar that body text would otherwise include.
        let chatColumnEl = null;
        if (composer) {
          let cur = composer.parentElement;
          const winH = window.innerHeight || 800;
          const winW = window.innerWidth || 1000;
          while (cur && cur !== document.body) {
            const r = cur.getBoundingClientRect();
            if (r.height >= winH * 0.45 && r.width >= 260 && r.width <= winW * 0.92) { chatColumnEl = cur; break; }
            cur = cur.parentElement;
          }
        }
        const chatColumnTextLength = chatColumnEl ? visibleTextLength(chatColumnEl) : -1;
        const bodyTextLength = visibleTextLength(document.body);
        const fallbackTextLength = chatColumnTextLength >= 0 ? chatColumnTextLength : bodyTextLength;
        // No <main> (v4 field layout): report the scoped fallback as the
        // main-area measurement instead of -1, so adopt/evidence logic and
        // diagnostics always have a known text length when body exists.
        const mainTextLength = measuredMainTextLength >= 0 ? measuredMainTextLength : fallbackTextLength;
        const composerSignature = composer
          ? signature([composer.tagName, composer.getAttribute('placeholder') || '', composer.getAttribute('aria-label') || '', composer.getAttribute('data-testid') || ''].join('|'))
          : '';
        const activeEl = Array.from(document.querySelectorAll('[aria-current="page"], [aria-current="true"], [aria-selected="true"], [data-active="true"], [data-selected="true"]'))
          .find((el) => isVis(el, 14, 12));
        const activeItemSignature = activeEl
          ? signature([activeEl.tagName, activeEl.getAttribute('href') || '', clean(activeEl.innerText || activeEl.getAttribute('aria-label') || '')].join('|'))
          : '';
        const visibleButtonLabels = [];
        const labelSeen = new Set();
        // Diagnostics: short known chrome labels only. Chat titles and
        // sentence-like labels must never be echoed into error messages.
        const diagChromeLabelRe = /^[+＋]?\s*(?:聊天室|副聊天室|新副聊天室|新增副聊天室|建立副聊天室|開始副聊天室|開啟副聊天室|创建副聊天室|开始副聊天室|开启副聊天室|副聊天室選項|副聊天室选项|主要聊天室|主要聊天|建立空間|建立空间|旁聊|新旁聊|建立旁聊|新增旁聊|開始旁聊|開啟旁聊|开始旁聊|开启旁聊|對話|对话|新對話|新对话|建立對話|建立对话|新增對話|新增对话|聊天|新聊天|新建|新增|選單|菜单|側邊欄|侧边栏|chats?|side\s+chats?|new\s+side\s+chat|new\s+chat|threads?|conversation|menu|sidebar|drawer|new)\s*[+＋›>]?$/i;
        for (const el of Array.from(document.querySelectorAll('button, a, [role="button"], [role="menuitem"], [role="tab"]'))) {
          if (!isVis(el, 14, 14) || el.disabled || el.getAttribute('aria-disabled') === 'true') continue;
          const label = clean(el.getAttribute('aria-label') || el.getAttribute('title') || (el.innerText || '').split(/\r?\n/)[0] || '');
          if (!label || label.length > 18 || /\d/.test(label) || !diagChromeLabelRe.test(label) || labelSeen.has(label)) continue;
          labelSeen.add(label);
          visibleButtonLabels.push(label);
          if (visibleButtonLabels.length >= 12) break;
        }
        return JSON.stringify({
          ok: true,
          url: location.href,
          pathname: location.pathname || '/',
          title: document.title || '',
          titleSignature: signature(document.title || ''),
          composerSignature,
          activeItemSignature,
          urlSignature: signature((location.search || '') + (location.hash || '')),
          hasComposer: Boolean(composer),
          composerEmpty: Boolean(composer && !composerText),
          hasNewChatButton,
          loggedOut,
          hasLoginForm,
          pageError,
          messageNodeCount: messageNodes.size,
          messageListTextLength,
          mainTextLength,
          bodyTextLength,
          chatColumnTextLength,
          fallbackTextLength,
          visibleButtonLabels,
        });
      } catch (err) {
        return JSON.stringify({ ok: false, error: String(err && (err.message || err)) });
      }
    })();
"""#.replacingOccurrences(of: "__PAYLOAD__", with: payloadJson)
  }

  static func buildGroupNewThreadClickJs(adapter: GroupSiteAdapter) -> String {
    let payloadJson = "{\"adapter\":\(jsonString(adapter))}"
    return #"""
    (() => {
      try {
        const adapter = (__PAYLOAD__).adapter;
        const beforeUrl = location.href;
        const clean = (v) => String(v || '').replace(/\s+/g, ' ').trim();
        const isVis = (el, minW = 14, minH = 14) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < minW || r.height < minH) return false;
          let cur = el;
          for (let d = 0; cur && cur.nodeType === 1 && d < 8; d++) {
            try {
              const st = getComputedStyle(cur);
              if (st.display === 'none' || st.visibility === 'hidden') return false;
              const op = parseFloat(st.opacity);
              if (!Number.isNaN(op) && op < 0.05) return false;
            } catch (_) {}
            cur = cur.parentElement;
          }
          return true;
        };
        const isEnabled = (el) => Boolean(el && !el.disabled && el.getAttribute('aria-disabled') !== 'true');
        const normalizeLabel = (v) => clean(v).replace(/^[+＋]\s*/, '').replace(/\s*[+＋›>]$/, '').trim();
        const rawLabelOf = (el) => clean((el.innerText || '').split(/\r?\n/)[0] || '')
          || clean(el.getAttribute('aria-label') || el.getAttribute('title') || '');
        const rawAriaOf = (el) => clean(el.getAttribute('aria-label') || el.getAttribute('title') || '');
        const labelOf = (el) => normalizeLabel((el.innerText || '').split(/\r?\n/)[0] || '')
          || normalizeLabel(el.getAttribute('aria-label') || el.getAttribute('title') || '');
        const ariaOf = (el) => normalizeLabel(el.getAttribute('aria-label') || el.getAttribute('title') || '');
        // At least one creation marker is mandatory: a leading +, a creation
        // verb, or 新. Bare 旁聊/副聊天室/副聊天室選項 is a drawer/list
        // entry, not a create action; + 副聊天室, 新副聊天室, 建立副聊天室,
        // + 旁聊, 新旁聊 and 建立旁聊 remain valid explicit entries.
        const explicitSideRe = /^(?:(?:副聊天室|旁聊)\s*[+＋]|[+＋]\s*(?:副聊天室|旁聊)|(?:新建|建立|新增|开始|開始|发起|發起|开启|開啟|创建|創建|开|開)\s*新?(?:副聊天室|旁聊)|新(?:副聊天室|旁聊)|(?:new|create|start|open)\s+side\s+(?:chat|conversation|thread))\s*[+＋›>]?$/i;
        const genericNewRe = /^(?:[+＋]\s*(?:对话|對話|聊天)|(?:新建|建立|新增|开始|開始|发起|發起|开启|開啟|创建|創建|开|開)\s*新?(?:对话|對話|聊天)|新(?:对话|對話|聊天)|(?:new|create|start|open)\s+(?:chat|conversation|thread)|新建|新增|New)\s*[+＋›>]?$/i;
        const clickables = Array.from(document.querySelectorAll(
          'button, a, [role="button"], [role="menuitem"], [role="option"], [role="tab"], [role="listitem"], [role="treeitem"], [tabindex="0"]'
        )).filter((el) => isVis(el) && isEnabled(el));

        // Prefer an explicit side-chat action when the drawer is open. This is
        // stronger evidence than a generic header "New chat" control.
        let target = clickables.find((el) => explicitSideRe.test(rawLabelOf(el)) || explicitSideRe.test(rawAriaOf(el)));
        let method = target ? 'explicit_side_chat_label' : '';
        if (!target) {
          for (const sel of (adapter.newChatSelectors || [])) {
            if (!sel) continue;
            try {
              target = Array.from(document.querySelectorAll(sel)).find((el) => isVis(el) && isEnabled(el));
            } catch (_) { target = null; }
            if (target) { method = 'adapter_selector'; break; }
          }
        }
        if (!target) {
          target = clickables.find((el) => genericNewRe.test(rawLabelOf(el)) || genericNewRe.test(rawAriaOf(el)));
          if (target) method = 'generic_new_chat_label';
        }
        if (!target) {
          const visibleButtonLabels = [];
          const seen = new Set();
          const diagChromeLabelRe = /^[+＋]?\s*(?:聊天室|副聊天室|新副聊天室|新增副聊天室|建立副聊天室|開始副聊天室|開啟副聊天室|创建副聊天室|开始副聊天室|开启副聊天室|副聊天室選項|副聊天室选项|主要聊天室|主要聊天|建立空間|建立空间|旁聊|新旁聊|建立旁聊|新增旁聊|開始旁聊|開啟旁聊|开始旁聊|开启旁聊|對話|对话|新對話|新对话|建立對話|建立对话|新增對話|新增对话|聊天|新聊天|新建|新增|選單|菜单|側邊欄|侧边栏|chats?|side\s+chats?|new\s+side\s+chat|new\s+chat|threads?|conversation|menu|sidebar|drawer|new)\s*[+＋›>]?$/i;
          for (const el of clickables) {
            const label = rawLabelOf(el) || rawAriaOf(el);
            if (!label || label.length > 18 || /\d/.test(label) || !diagChromeLabelRe.test(label) || seen.has(label)) continue;
            seen.add(label);
            visibleButtonLabels.push(label);
            if (visibleButtonLabels.length >= 12) break;
          }
          return JSON.stringify({ ok: true, clicked: false, beforeUrl, visibleButtonLabels, error: '未找到新对话入口' });
        }
        const label = labelOf(target) || ariaOf(target);
        const rect = target.getBoundingClientRect();
        const clientX = rect.width > 0 ? Math.round(rect.left + rect.width / 2) : 1;
        const clientY = rect.height > 0 ? Math.round(rect.top + rect.height / 2) : 1;
        const base = { bubbles: true, cancelable: true, view: window, clientX, clientY, button: 0 };
        const clickEvents = [];
        try { target.scrollIntoView({ block: 'center', inline: 'center' }); } catch (_) {}
        try { target.focus(); } catch (_) {}
        // One full pointer/mouse sequence, matching the existing send-button
        // script. React controls that ignore a bare .click() often listen
        // for pointerdown/mousedown; dispatching the sequence once (rather
        // than click() twice) avoids creating two chats.
        try {
          if (typeof PointerEvent === 'function') {
            target.dispatchEvent(new PointerEvent('pointerdown', { ...base, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 1 }));
            clickEvents.push('pointerdown');
          }
        } catch (_) {}
        try { target.dispatchEvent(new MouseEvent('mousedown', { ...base, buttons: 1 })); clickEvents.push('mousedown'); } catch (_) {}
        try {
          if (typeof PointerEvent === 'function') {
            target.dispatchEvent(new PointerEvent('pointerup', { ...base, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 0 }));
            clickEvents.push('pointerup');
          }
        } catch (_) {}
        try { target.dispatchEvent(new MouseEvent('mouseup', { ...base, buttons: 0 })); clickEvents.push('mouseup'); } catch (_) {}
        try {
          if (typeof target.click === 'function') target.click();
          else target.dispatchEvent(new MouseEvent('click', base));
          clickEvents.push('click');
        } catch (_) {}
        return JSON.stringify({
          ok: true,
          clicked: true,
          beforeUrl,
          label,
          method,
          clickEvents,
          targetTag: String(target.tagName || '').toLowerCase(),
          targetRole: target.getAttribute('role') || '',
        });
      } catch (err) {
        return JSON.stringify({ ok: false, clicked: false, error: String(err && (err.message || err)) });
      }
    })();
"""#.replacingOccurrences(of: "__PAYLOAD__", with: payloadJson)
  }

  static func buildGroupSendJs(adapter: GroupSiteAdapter, jobId: String, promptText: String, attachments: [GroupChatAttachment] = [], recoverOnly: Bool = false, recoverLastText: String = "") -> String {
    let payloadJson = "{\"adapter\":\(jsonString(adapter)),\"jobId\":\(jsonString(jobId)),\"promptText\":\(jsonString(promptText)),\"attachments\":\(jsonString(attachments)),\"recoverOnly\":\(recoverOnly ? "true" : "false"),\"recoverLastText\":\(jsonString(recoverLastText))}"
    return #"""
    (() => {
      try {
        const __args = __PAYLOAD__;
        const adapter = __args.adapter;
        const jobId = __args.jobId;
        const promptText = __args.promptText;
        const attachments = __args.attachments || [];
        const recoverOnly = __args.recoverOnly === true;
        const recoverLastText = __args.recoverLastText || '';
        const host = (location.hostname || '').toLowerCase();
        const path = (location.pathname || '').toLowerCase();
        const isVis = (el, minW = 16, minH = 12) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < minW || r.height < minH) return false;
          let cur = el;
          for (let d = 0; cur && cur.nodeType === 1 && d < 8; d++) {
            try {
              const st = getComputedStyle(cur);
              if (st.display === 'none' || st.visibility === 'hidden') return false;
              const op = parseFloat(st.opacity);
              if (!Number.isNaN(op) && op < 0.05) return false;
            } catch (_) {}
            cur = cur.parentElement;
          }
          return true;
        };

        if (window.__museAutoApprove === true && typeof window.__museScanAutoApprove === 'function') {
          if (window.__museScanAutoApprove()) return JSON.stringify({ ok: false, status: 'retry_soon', error: '' });
        }
        if ((typeof window.__museHasPendingApproval === 'function' && window.__museHasPendingApproval())
            || (typeof window.__museFindAuthPrompt === 'function' && window.__museFindAuthPrompt())) {
          return JSON.stringify({ ok: false, status: 'needs_auth', error: 'Detected an authorization confirmation on the page. Please go to that account\'s page and click Allow.' });
        }

        const loginInputs = document.querySelectorAll('input[type="password"], input[type="email"]');
        let hasLoginForm = false;
        for (const inp of loginInputs) { if (isVis(inp, 40, 18)) { hasLoginForm = true; break; } }

        const isUsableComposer = (el) => {
          if (!el || el.disabled || el.readOnly) return false;
          if (el.getAttribute('aria-disabled') === 'true') return false;
          if (el.getAttribute('contenteditable') === 'false') return false;
          const type = (el.getAttribute('type') || '').toLowerCase();
          if (type === 'hidden' || type === 'password' || type === 'email' || type === 'search') return false;
          const ph = ((el.getAttribute('placeholder') || el.getAttribute('aria-label') || '') + '').toLowerCase();
          if (/\b(search|filter)\b|搜索|筛选/.test(ph)) return false;
          return isVis(el, 80, 16);
        };

        let composer = null;
        for (const sel of (adapter.composerSelectors || [])) {
          if (!sel) continue;
          try {
            const matched = Array.from(document.querySelectorAll(sel)).filter(isUsableComposer);
            if (matched.length > 0) {
              matched.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
              composer = matched[0];
              break;
            }
          } catch (_) {}
        }
        if (!composer) {
          const candidates = Array.from(document.querySelectorAll('textarea, [contenteditable="true"], [role="textbox"]'))
            .filter((el) => isUsableComposer(el) && isVis(el, 100, 16));
          candidates.sort((a, b) => {
            const score = (el) => {
              let s = el.getBoundingClientRect().bottom;
              if (el.closest('form')) s += 400;
              if (el.tagName === 'TEXTAREA' || el.id === 'prompt-textarea') s += 120;
              return s;
            };
            return score(b) - score(a);
          });
          composer = candidates[0] || null;
        }

        if (!composer) {
          if ((window.__museAuthCheck && window.__museAuthCheck.status === 'invalid' && (window.__museAuthCheck.failCount || 0) >= 2) || hasLoginForm || /^\/(login|signin|signup|auth)\b/.test(path)) {
            return JSON.stringify({ ok: false, status: 'logged_out', error: 'This account\'s sign-in has expired. Please go and sign in again.' });
          }
          const bodyTxt = (document.body && document.body.innerText) || '';
          const hasRetryBtn = Array.from(document.querySelectorAll('button, a, [role="button"]')).some((el) => {
            if (!isVis(el, 16, 12)) return false;
            const label = ((el.innerText || el.getAttribute('aria-label') || '') + '').trim();
            return /^(?:重试|Try again|退出|Log out)$/i.test(label);
          });
          if (/^\/blocked\b/.test(path) || (/(?:^|\n)\s*(?:出错了|Something went wrong|Application Error|应用出错)\s*(?:\n|$)/.test(bodyTxt) && hasRetryBtn)) {
            return JSON.stringify({ ok: false, status: 'page_error', error: 'This account\'s page has an error. Please check the proxy, or clear and sign in again.' });
          }
          return JSON.stringify({ ok: false, status: 'no_composer', error: 'No chat input found on the current page. Please switch to that account\'s page to check its sign-in status.' });
        }

        const resolveChatColumn = (comp) => {
          const winH = window.innerHeight || document.documentElement.clientHeight || 800;
          if (comp && comp.isConnected) {
            let cur = comp.parentElement;
            while (cur && cur !== document.body && cur !== document.documentElement) {
              const r = cur.getBoundingClientRect();
              if (r.height >= winH * 0.5 && r.width >= 220) return cur;
              cur = cur.parentElement;
            }
          }
          return document.querySelector('main, [role="main"]') || document.body;
        };
        const resolveComposerBar = (comp, col) => {
          const winH = window.innerHeight || document.documentElement.clientHeight || 800;
          if (!comp || !comp.isConnected) return null;
          let bar = comp;
          let cur = comp.parentElement;
          while (cur && cur !== col && cur !== document.body) {
            const r = cur.getBoundingClientRect();
            if (r.height >= winH * 0.36) break;
            bar = cur;
            cur = cur.parentElement;
          }
          return bar;
        };

        const chatCol = resolveChatColumn(composer);
        const composerBar = resolveComposerBar(composer, chatCol);
        const colRect = chatCol.getBoundingClientRect();

        const adapterAsst = Array.isArray(adapter.assistantMessageSelectors) ? adapter.assistantMessageSelectors.filter(Boolean) : [];
        const baseMsgSelector = '[data-message-author-role], [data-role], [data-testid="message-bubble"], [data-testid="message-text"], [data-testid*="assistant" i], [data-testid*="response" i], [data-testid*="turn" i], article, [class*="markdown" i], [class*="prose" i]';
        const msgSelector = adapterAsst.length ? adapterAsst.join(', ') + ', ' + baseMsgSelector : baseMsgSelector;
        const isExcludedContainer = (el) => Boolean((composerBar && composerBar.contains(el)) || (el.closest && el.closest('nav, aside, header, footer, form')));
        const isMessageWrapper = (el) => {
          const tid = (el.getAttribute('data-testid') || '').toLowerCase();
          if (/list|container|scroll|wrapper|feed|history|timestamp|time|date|header|footer|avatar/.test(tid)) return true;
          const nested = el.querySelectorAll('[data-message-author-role], [data-role], [data-testid="message-bubble"], [data-testid="message-text"], article').length;
          return nested > 1;
        };
        const extractCleanText = (rootNode, skipChrome) => {
          if (!rootNode) return '';
          const skipSel = skipChrome
            ? 'nav, aside, header, footer, form, button, script, style, time, svg, noscript, template, [hidden], [aria-hidden="true"]'
            : 'script, style, time, svg, noscript, template, [hidden], [aria-hidden="true"]';
          const blockSel = 'p, div, li, tr, h1, h2, h3, h4, h5, h6, pre, blockquote, article, section';
          const parts = [];
          let lastBlk = null;
          try {
            const walker = document.createTreeWalker(rootNode, 4);
            let n;
            while ((n = walker.nextNode())) {
              const v = n.nodeValue;
              if (!v || !v.trim()) continue;
              const p = n.parentElement;
              if (!p || (skipChrome && composerBar && composerBar.contains(p)) || (p.closest && p.closest(skipSel))) continue;
              const blk = (p.closest && p.closest(blockSel)) || p;
              if (parts.length > 0 && blk !== lastBlk) parts.push('\n');
              parts.push(v.trim());
              lastBlk = blk;
            }
          } catch (_) {}
          return parts.join('').replace(/\n{3,}/g, '\n\n').trim();
        };
        const getNodeText = (el) => {
          if (!el) return '';
          const t = (el.innerText || '').trim();
          return t || extractCleanText(el, false);
        };
        const getSearchRoot = () => {
          for (const sel of (adapter.messageListSelectors || [])) {
            if (!sel || sel === 'main') continue;
            try {
              const el = chatCol.querySelector(sel);
              if (el && el.getBoundingClientRect().height > 10) return el;
            } catch (_) {}
          }
          return chatCol.querySelector('[data-testid="message-list"], [data-testid*="chat-messages" i], [data-testid*="message-feed" i]') || chatCol;
        };
        const collectBaseline = () => {
          const sRoot = getSearchRoot();
          const texts = [];
          const els = [];
          let list = [];
          try { list = sRoot.querySelectorAll(msgSelector); } catch (_) { list = sRoot.querySelectorAll(baseMsgSelector); }
          for (const el of list) {
            if (isExcludedContainer(el) || isMessageWrapper(el)) continue;
            if (!isVis(el, 20, 12)) continue;
            els.push(el);
            const txt = getNodeText(el);
            if (txt) texts.push(txt);
          }
          return { texts, els };
        };

        const baselineInfo = collectBaseline();
        const baselineBlocks = baselineInfo.texts;
        const baselineMainText = extractCleanText(getSearchRoot(), true);
        const normWs = (s) => (s || '').replace(/\s+/g, ' ').trim();
        const stripBaselineTail = (raw) => {
          let s = (raw || '').trim();
          for (let k = 0; k < 6; k++) {
            const next = s.replace(/(?:\r?\n|\s|^)(?:\d{1,2}:\d{2}|Muse|已阅读|已发送|已连接|空闲中|复制|Copy|消息|检查下载)$/i, '').trim();
            if (next === s) break;
            s = next;
          }
          return s;
        };
        const baselineCleanSet = new Set();
        for (const bt of baselineBlocks) { const c = stripBaselineTail(bt); if (c) baselineCleanSet.add(c); }
        for (const ln of baselineMainText.split(/\r?\n/)) { const c = stripBaselineTail(ln); if (c) baselineCleanSet.add(c); }
        const sRoot = getSearchRoot();
        const baselineDomEls = new WeakSet();
        try { for (const el of sRoot.querySelectorAll('*')) baselineDomEls.add(el); } catch (_) {}
        let lastBaselineEl = baselineInfo.els.length > 0 ? baselineInfo.els[baselineInfo.els.length - 1] : null;
        if (!lastBaselineEl && sRoot) {
          try {
            const allRootEls = Array.from(sRoot.querySelectorAll('*'));
            for (let i = allRootEls.length - 1; i >= 0; i--) {
              const el = allRootEls[i];
              if (!el || isExcludedContainer(el) || el.children.length > 0) continue;
              if (!isVis(el, 8, 8)) continue;
              if ((el.textContent || '').trim()) { lastBaselineEl = el; break; }
            }
          } catch (_) {}
        }
        const baselineMainNorm = normWs(baselineMainText);
        const baselineBlockNorms = baselineBlocks.map((bt) => normWs(stripBaselineTail(bt))).filter((s) => s.length >= 8);
        const lines = promptText.split('\n').map((l) => l.trim()).filter(Boolean);
        const isFooterLine = (l) => l.includes('do not repeat the bracketed headings above') || l.includes('不要复述上方方括号标题') || l.includes('不要重复上方协议标签') || l.includes('不要重复以上协议标签');
        const promptNeedle = (lines.length >= 2 && isFooterLine(lines[lines.length - 1]))
          ? lines[lines.length - 2]
          : (lines.length > 0 ? lines[lines.length - 1] : promptText.trim());
        const headCandidates = lines.filter((l) => !/^\[[^\]]{1,24}\]$/.test(l) && !isFooterLine(l));
        const headPick = headCandidates.find((l) => {
          const n40 = normWs(l).slice(0, 40);
          return n40 && (!baselineMainNorm || !baselineMainNorm.includes(n40));
        }) || headCandidates[0] || '';
        const promptHead = headPick.slice(0, 48);
        const endMarker = '(Please answer the "Current question" directly; do not repeat the bracketed headings above.)';
        const baselineMarkerCount = baselineMainText ? (baselineMainText.split(endMarker).length - 1) : 0;
        const baselineNeedleCount = (baselineMainText && promptNeedle) ? (baselineMainText.split(promptNeedle).length - 1) : 0;
        const baselineHeadCount = (baselineMainText && promptHead) ? (baselineMainText.split(promptHead).length - 1) : 0;
        // v6.1 busyRe trap fix: never scan document.body / reply prose
        // for busy words. A technical final answer routinely contains
        // 工作中/執行中/子代理/背景工作, and a body-wide count then stays
        // above baseline forever. Only explicit status phrases inside
        // status/composer chrome count, as a weak signal. Noun-like
        // generic words (子代理/背景工作/工作中/執行中 alone) are removed.
        const statusBusyRe = /^(?:Researching\s+\w+|Searching\s+for\b|正在搜索|正在搜尋|正在联网搜索|正在聯網搜尋|正在检索|正在檢索|正在读取|正在讀取|正在解析|正在加载|正在載入|正在生成|正在產生|正在处理|正在處理|正在执行|正在執行|仍在发送中|仍在傳送中|傳送中|送出中|正在傳送|正在送出|正在發送|努力思考中|努力工作中|工具调用中|工具呼叫中|Thinking|Working|Generating|Processing)[….\s]*$/i;
        const countStatusBusyWords = () => {
          const seen = new Set();
          let count = 0;
          const consider = (raw) => {
            for (const line of String(raw || '').split(/\r?\n/)) {
              const t = line.trim();
              if (!t || t.length > 64 || seen.has(t)) continue;
              seen.add(t);
              if (statusBusyRe.test(t)) count++;
            }
          };
          try {
            const statusEls = document.querySelectorAll('[role="status"], [aria-live="polite"], [aria-live="assertive"], [data-testid*="status" i], [data-testid*="thinking" i], [data-testid*="progress" i]');
            for (const el of statusEls) {
              if (el.closest && el.closest('nav, aside, header, footer, article, [data-message-author-role], [data-role], [class*="markdown" i], [class*="prose" i]')) continue;
              if (isVis(el, 8, 8)) consider(el.innerText || el.textContent || '');
            }
          } catch (_) {}
          if (composerBar) consider(composerBar.innerText || '');
          return count;
        };
        const baselineStatusBusyCount = countStatusBusyWords();
        // v6.3 send-retry dedupe: a stalled_retry re-runs this script
        // with the same jobId. Preserve the original baseline/job so a
        // retry can click send again without injecting a duplicate
        // prompt or resetting candidate/stable state.
        const existingJob = (window.__museGroupJobs && window.__museGroupJobs[jobId]) || null;
        const preserveExistingJob = Boolean(existingJob && existingJob.promptText === promptText);
        const composerValueNow = () => (composer.value || composer.innerText || '').trim();
        let skipInject = false;
        if (preserveExistingJob) {
          const curMainText = extractCleanText(getSearchRoot(), true);
          const countOf = (hay, needle) => needle ? (hay.split(needle).length - 1) : 0;
          const anchorAlreadyInDom =
            countOf(curMainText, endMarker) > (existingJob.baselineMarkerCount || 0)
            || (existingJob.promptNeedle && countOf(curMainText, existingJob.promptNeedle) > (existingJob.baselineNeedleCount || 0)
                && existingJob.promptHead && countOf(curMainText, existingJob.promptHead) > (existingJob.baselineHeadCount || 0));
          if (composerValueNow() === promptText.trim()) {
            skipInject = true; // prompt still in composer: only re-click send
          } else if (anchorAlreadyInDom) {
            return JSON.stringify({ ok: true, status: 'already_sent', stage: 'dedupe', error: '' });
          }
        }

        if (window.__museNet) { window.__museNet.esText = ''; window.__museNet.wsText = ''; }
        window.__museGroupJobs = window.__museGroupJobs || {};
        if (!preserveExistingJob && window.__museGroupJobs[jobId] && window.__museGroupJobs[jobId].observer) {
          try { window.__museGroupJobs[jobId].observer.disconnect(); } catch (_) {}
        }
        const jobRec = preserveExistingJob ? existingJob : {
          jobId, host, composerEl: composer,
          chatColRect: { left: colRect.left, right: colRect.right, width: colRect.width },
          promptText, promptNeedle, promptHead,
          baselineCount: baselineBlocks.length,
          baselineSet: new Set(baselineBlocks.map((t) => t.slice(0, 220))),
          baselineExact: new Set(baselineBlocks),
          baselineCleanSet,
          baselineEls: new Set(baselineInfo.els),
          baselineDomEls,
          lastBaselineEl,
          baselineMainText, baselineMainNorm, baselineBlockNorms,
          baselineLines: new Set(baselineMainText.split(/\r?\n/).map((l) => l.trim()).filter(Boolean)),
          baselineMarkerCount, baselineNeedleCount, baselineHeadCount, baselineStatusBusyCount,
          netStartSeq: (window.__museNet && window.__museNet.seq) || 0,
          netStartAt: Date.now(), startedAt: Date.now(), lastDomMutAt: Date.now(),
          observer: null, lastText: '', lastChangedAt: Date.now(), lockedThreadPath: '', startPath: location.pathname || '', startThreadId: (() => { const m = (location.pathname || '').match(/^\/(?:c|chat|thread|s)\/([^/]+)/); const id = m ? m[1] : ''; return /^(?:new|new-chat|new_chat|create|draft|undefined|null)$/i.test(id) ? '' : id; })()
        };
        try {
          if (!preserveExistingJob && typeof MutationObserver === 'function') {
            const obs = new MutationObserver(() => { jobRec.lastDomMutAt = Date.now(); });
            obs.observe(getSearchRoot(), { childList: true, subtree: true, characterData: true });
            jobRec.observer = obs;
          }
        } catch (_) {}
        window.__museGroupJobs[jobId] = jobRec;

        if (recoverOnly) {
          // v6.4 navigate-recovery: never inject/click again. Require the
          // prompt anchor in the reloaded bound thread; reset baseline to
          // empty so the already-rendered final after the anchor can be
          // sampled (anchor slicing excludes the prompt itself), and seed
          // the manager-preserved candidate.
          const recoverAnchorInDom = preserveExistingJob
            || baselineMarkerCount >= 1
            || (promptNeedle && baselineNeedleCount >= 1 && promptHead && baselineHeadCount >= 1);
          if (!recoverAnchorInDom) {
            delete window.__museGroupJobs[jobId];
            return JSON.stringify({ ok: false, status: 'recover_anchor_not_found', stage: 'dedupe', error: '導回後未確認本輪 prompt anchor' });
          }
          if (!preserveExistingJob) {
            jobRec.baselineCount = 0;
            jobRec.baselineSet = new Set();
            jobRec.baselineExact = new Set();
            jobRec.baselineCleanSet = new Set();
            jobRec.baselineEls = new Set();
            jobRec.baselineDomEls = new WeakSet();
            jobRec.lastBaselineEl = null;
            jobRec.baselineMainText = '';
            jobRec.baselineMainNorm = '';
            jobRec.baselineBlockNorms = [];
            jobRec.baselineLines = new Set();
            jobRec.baselineMarkerCount = 0;
            jobRec.baselineNeedleCount = 0;
            jobRec.baselineHeadCount = 0;
            jobRec.lastText = recoverLastText || '';
            jobRec.lastChangedAt = Date.now();
            jobRec.lockedThreadPath = /\/(?:c|chat|thread|s)\/(?:new|new-chat|new_chat|create|draft|undefined|null)(?:\/|$)/i.test(location.pathname || '') ? '' : (location.pathname || '');
          }
          return JSON.stringify({ ok: true, status: 'already_sent', stage: 'dedupe', error: '', recovered: true });
        }

        composer.focus();
        let attachedImagesCount = 0;
        if (!skipInject && Array.isArray(attachments) && attachments.length > 0) {
          try {
            const dt = new DataTransfer();
            for (let ai = 0; ai < attachments.length && ai < 4; ai++) {
              const att = attachments[ai];
              if (!att || typeof att.dataUrl !== 'string' || !att.dataUrl.startsWith('data:image/')) continue;
              const comma = att.dataUrl.indexOf(',');
              if (comma < 0) continue;
              const bstr = atob(att.dataUrl.slice(comma + 1));
              const u8 = new Uint8Array(bstr.length);
              for (let bi = 0; bi < bstr.length; bi++) u8[bi] = bstr.charCodeAt(bi);
              dt.items.add(new File([u8], att.name || ('image-' + (ai + 1) + '.jpg'), { type: att.mimeType || 'image/jpeg' }));
            }
            if (dt.files && dt.files.length > 0) {
              attachedImagesCount = dt.files.length;
              const formScope = composer.closest('form') || composerBar || document;
              const fileInput = formScope.querySelector('input[type="file"]');
              let delivered = false;
              if (fileInput) {
                try { fileInput.files = dt.files; fileInput.dispatchEvent(new Event('change', { bubbles: true })); delivered = true; } catch (_) {}
              }
              if (!delivered) {
                try { composer.dispatchEvent(new ClipboardEvent('paste', { bubbles: true, cancelable: true, clipboardData: dt })); } catch (_) {}
                try { composer.dispatchEvent(new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: dt })); } catch (_) {}
              }
            }
          } catch (_) {}
        }
        if (skipInject) {
          // v6.3: prompt already in composer; do not rewrite it.
        } else if (composer.tagName === 'TEXTAREA' || composer.tagName === 'INPUT') {
          const tracker = composer._valueTracker;
          if (tracker && typeof tracker.setValue === 'function') { try { tracker.setValue(''); } catch (_) {} }
          const proto = composer.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
          const desc = Object.getOwnPropertyDescriptor(proto, 'value');
          if (desc && typeof desc.set === 'function') desc.set.call(composer, promptText);
          else composer.value = promptText;
          try { composer.dispatchEvent(new InputEvent('input', { bubbles: true, cancelable: true, inputType: 'insertText', data: promptText })); } catch (_) {}
          composer.dispatchEvent(new Event('input', { bubbles: true }));
          composer.dispatchEvent(new Event('change', { bubbles: true }));
        } else {
          try {
            const sel = window.getSelection();
            if (sel) {
              sel.removeAllRanges();
              const range = document.createRange();
              range.selectNodeContents(composer);
              sel.addRange(range);
            }
            document.execCommand('insertText', false, promptText);
          } catch (_) {}
          if ((composer.innerText || '').trim() !== promptText.trim()) {
            composer.textContent = promptText;
            try { composer.dispatchEvent(new InputEvent('beforeinput', { bubbles: true, cancelable: true, inputType: 'insertText', data: promptText })); } catch (_) {}
            try { composer.dispatchEvent(new InputEvent('input', { bubbles: true, cancelable: true, inputType: 'insertText', data: promptText })); } catch (_) { composer.dispatchEvent(new Event('input', { bubbles: true })); }
          }
        }

        const isUsableSendBtn = (b) => {
          if (!b || b.disabled || b.getAttribute('aria-disabled') === 'true') return false;
          if (!isVis(b, 16, 16)) return false;
          const label = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.getAttribute('data-testid') || '') + ' ' + (b.innerText || '')).trim().toLowerCase();
          if (/stop|停止|attach|upload|voice|mic|record|menu|上传|上傳|附件|附加|语音|語音|录音|錄音|听写|聽寫|dictat|模型/.test(label)) return false;
          return true;
        };
        const findSendBtn = (allowSvgFallback) => {
          const scopes = [];
          const form = composer.closest('form');
          if (form) scopes.push(form);
          let cur = composer.parentElement;
          for (let d = 0; cur && d < 6; d++) { if (!scopes.includes(cur)) scopes.push(cur); cur = cur.parentElement; }
          for (const sel of (adapter.sendButtonSelectors || [])) {
            if (!sel) continue;
            for (const scope of scopes) {
              try { for (const b of scope.querySelectorAll(sel)) { if (isUsableSendBtn(b)) return b; } } catch (_) {}
            }
            try { for (const b of document.querySelectorAll(sel)) { if (isUsableSendBtn(b)) return b; } } catch (_) {}
          }
          for (const scope of scopes) {
            for (const b of scope.querySelectorAll('button, [role="button"]')) {
              if (!isUsableSendBtn(b)) continue;
              const label = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.getAttribute('data-testid') || '') + ' ' + (b.innerText || '')).trim().toLowerCase();
              if (b.getAttribute('type') === 'submit' || /send|submit|发送|傳送|送出|發送|提交|提问|提問/.test(label)) return b;
            }
          }
          if (allowSvgFallback) {
            const near = composer.closest('form') || composer.parentElement?.parentElement || composer.parentElement;
            if (near) {
              const btns = Array.from(near.querySelectorAll('button, [role="button"]')).filter((b) => {
                if (!isUsableSendBtn(b)) return false;
                const label = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.getAttribute('data-testid') || '') + ' ' + (b.innerText || '')).trim().toLowerCase();
                if (/plus|add|新建|历史|歷史|新增/.test(label)) return false;
                return Boolean(b.querySelector('svg'));
              });
              if (btns.length > 0) return btns[btns.length - 1];
            }
          }
          return null;
        };
        const dispatchEnter = () => {
          try {
            composer.focus();
            ['keydown', 'keypress', 'keyup'].forEach((evType) => {
              composer.dispatchEvent(new KeyboardEvent(evType, { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true }));
            });
          } catch (_) {}
        };

        const clickSendButton = (btn) => {
          try {
            const r = btn.getBoundingClientRect();
            const opts = { bubbles: true, cancelable: true, view: window, clientX: r.left + r.width / 2, clientY: r.top + r.height / 2 };
            btn.dispatchEvent(new PointerEvent('pointerdown', opts));
            btn.dispatchEvent(new MouseEvent('mousedown', opts));
            btn.dispatchEvent(new PointerEvent('pointerup', opts));
            btn.dispatchEvent(new MouseEvent('mouseup', opts));
          } catch (_) {}
          btn.click();
        };
        let submitClicked = false;
        const trySubmit = (attempt) => {
          try {
            if (submitClicked) return;
            if (adapter.preferEnterSubmit && attempt === 0) {
              submitClicked = true;
              dispatchEnter();
              setTimeout(() => {
                try {
                  const curBlocks = collectBaseline().texts;
                  const rem = (composer.value || composer.innerText || '').trim();
                  if (curBlocks.length <= baselineBlocks.length && rem.length >= Math.min(20, promptText.trim().length)) {
                    const sb = findSendBtn(true);
                    if (sb) clickSendButton(sb);
                  }
                } catch (_) {}
              }, 450);
              return;
            }
            const sendBtn = findSendBtn(attempt >= 8);
            if (sendBtn && !sendBtn.disabled && sendBtn.getAttribute('aria-disabled') !== 'true') {
              submitClicked = true;
              composer.focus();
              clickSendButton(sendBtn);
              setTimeout(() => {
                try {
                  const curBlocks = collectBaseline().texts;
                  const rem = (composer.value || composer.innerText || '').trim();
                  if (curBlocks.length <= baselineBlocks.length && rem.length >= Math.min(20, promptText.trim().length)) {
                    dispatchEnter();
                  }
                } catch (_) {}
              }, 450);
              return;
            }
            if (attempt < 40) { setTimeout(() => trySubmit(attempt + 1), 100); return; }
            submitClicked = true;
            dispatchEnter();
          } catch (_) {}
        };
        Promise.resolve().then(() => { setTimeout(() => trySubmit(0), attachedImagesCount > 0 ? 500 : 60); });
        return JSON.stringify({ ok: true, status: skipInject ? 'resend_click' : 'sent', stage: skipInject ? 'send_click' : 'inject', error: '' });
      } catch (err) {
        return JSON.stringify({ ok: false, status: 'error', error: String(err && (err.message || err)) });
      }
    })();
"""#.replacingOccurrences(of: "__PAYLOAD__", with: payloadJson)
  }

  static func buildStopGroupJs(adapter: GroupSiteAdapter) -> String {
    let aJson = jsonString(adapter)
    return """
    (() => {
      try {
        const adapter = \(aJson);
        const isVis = (el) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < 12 || r.height < 12) return false;
          try { const st = getComputedStyle(el); if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) < 0.05) return false; } catch (_) {}
          return true;
        };
        for (const sel of (adapter.stopButtonSelectors || [])) {
          if (!sel) continue;
          try { for (const b of document.querySelectorAll(sel)) { if (!b.disabled && isVis(b)) { b.click(); return JSON.stringify({ clicked: true }); } } } catch (_) {}
        }
        for (const b of document.querySelectorAll('button, [role="button"]')) {
          if (b.disabled || !isVis(b)) continue;
          const lbl = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.innerText || '')).trim().toLowerCase();
          if (/^(?:stop|停止|停止生成|中止|abort|cancel generation)$/.test(lbl) || /stop\\s+(?:generating|streaming|response)|停止生成/.test(lbl)) {
            b.click(); return JSON.stringify({ clicked: true });
          }
        }
        return JSON.stringify({ clicked: false });
      } catch (_) { return JSON.stringify({ clicked: false }); }
    })();
    """
  }

  static func buildGroupReturnToThreadJs(boundThreadUrl: String) -> String {
    let urlJson = jsonString(boundThreadUrl)
    return #"""
    (() => {
      const maskId = (id) => id ? (id.slice(0, 4) + '…' + id.slice(-2)) : '';
      try {
        const target = new URL(__URL__, location.href);
        const targetPath = target.pathname.replace(/\/+$/, '') || '/';
        const currentPath = location.pathname.replace(/\/+$/, '') || '/';
        const isPlaceholderThreadId = (id) => /^(?:new|new-chat|new_chat|create|draft|undefined|null)$/i.test(id || '');
        const threadIdFromPath = (path) => {
          const m = String(path || '').match(/^\/(?:c|chat|thread|s)\/([^/]+)/);
          if (!m) return '';
          let id = m[1];
          try { id = decodeURIComponent(m[1]); } catch (_) {}
          return isPlaceholderThreadId(id) ? '' : id;
        };
        const targetId = threadIdFromPath(targetPath);
        const currentId = threadIdFromPath(currentPath);
        const base = {
          currentThreadIdMasked: maskId(currentId),
          boundThreadIdMasked: maskId(targetId),
        };
        if (currentPath === targetPath || (targetId && currentId === targetId)) {
          return JSON.stringify({ ...base, ok: true, clicked: false, alreadyThere: true, drawerState: 'not_needed', returnResult: 'already_there' });
        }
        const clean = (s) => String(s || '').replace(/\s+/g, ' ').trim();
        const labelOf = (el) => clean((el.innerText || '').split(/\r?\n/)[0] || '')
          || clean(el.getAttribute('aria-label') || el.getAttribute('title') || '');
        const isVis = (el, minW = 14, minH = 14) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < minW || r.height < minH) return false;
          try {
            const st = getComputedStyle(el);
            if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) < 0.05) return false;
          } catch (_) {}
          return true;
        };
        const clickEl = (el) => {
          const rect = el.getBoundingClientRect();
          const opts = { bubbles: true, cancelable: true, view: window,
            clientX: rect.width > 0 ? Math.round(rect.left + rect.width / 2) : 1,
            clientY: rect.height > 0 ? Math.round(rect.top + rect.height / 2) : 1, button: 0 };
          try { el.scrollIntoView({ block: 'center', inline: 'center' }); } catch (_) {}
          try {
            if (typeof PointerEvent === 'function') {
              el.dispatchEvent(new PointerEvent('pointerdown', { ...opts, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 1 }));
            }
          } catch (_) {}
          try { el.dispatchEvent(new MouseEvent('mousedown', { ...opts, buttons: 1 })); } catch (_) {}
          try {
            if (typeof PointerEvent === 'function') {
              el.dispatchEvent(new PointerEvent('pointerup', { ...opts, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 0 }));
            }
          } catch (_) {}
          try { el.dispatchEvent(new MouseEvent('mouseup', { ...opts, buttons: 0 })); } catch (_) {}
          try { el.click(); } catch (_) {}
        };
        // v6.4: the bound-thread link often exists in the DOM while the
        // side-chat drawer is closed (rect ~0 / hidden). v6.3 required a
        // visible rect, so background return silently failed twice and
        // polling early-returned on url_mismatch for the whole turn.
        // Prefer a visible link, but click a hidden one too: the SPA
        // router handles the navigation either way, without a reload
        // that would destroy the poll job.
        let visibleLink = null;
        let hiddenLink = null;
        for (const a of document.querySelectorAll('a[href]')) {
          let u;
          try { u = new URL(a.getAttribute('href') || '', location.href); } catch (_) { continue; }
          if (u.origin !== location.origin) continue;
          const linkPath = u.pathname.replace(/\/+$/, '') || '/';
          if (linkPath !== targetPath && !(targetId && threadIdFromPath(linkPath) === targetId)) continue;
          if (isVis(a, 8, 8)) { visibleLink = a; break; }
          if (!hiddenLink) hiddenLink = a;
        }
        const link = visibleLink || hiddenLink;
        if (link) {
          clickEl(link);
          return JSON.stringify({ ...base, ok: true, clicked: true, alreadyThere: false,
            drawerState: visibleLink ? 'open' : 'closed_link_clicked',
            returnResult: visibleLink ? 'clicked_visible_link' : 'clicked_hidden_link' });
        }
        // No link in DOM at all: expand the side-chat drawer first
        // (副聊天室選項 / 副聊天室 / 聊天室), then the manager retries
        // this script shortly after. Never click 新副聊天室 (create) or
        // 主要聊天室 (main-chat navigation).
        const NEW_SIDE_RE = /^(?:(?:副聊天室|旁聊)\s*[+＋]|[+＋]\s*(?:副聊天室|旁聊)|(?:新建|建立|新增|开始|開始|发起|發起|开启|開啟|创建|創建|开|開)\s*新?(?:副聊天室|旁聊)|新(?:副聊天室|旁聊)|(?:new|create|start|open)\s+side\s+(?:chat|conversation|thread))\s*[+＋›>]?$/i;
        const DRAWER_ENTRIES = [
          { kind: 'side_chat_options', re: /^(?:副聊天室選項|副聊天室选项|旁聊選項|旁聊选项|side\s*chat\s*options?)$/i },
          { kind: 'side_chat_section', re: /^(?:副聊天室|旁聊|子对话|子對話|侧边对话|側邊對話|全部旁聊|全部副聊天室|Side\s*chats?|Side\s*threads?|Threads?)$/i },
          { kind: 'chat_section', re: /^(?:聊天室|聊天室選項|聊天室选项|Chats?)$/i },
        ];
        const clickables = Array.from(document.querySelectorAll('button, a, [role="button"], [role="tab"], [role="menuitem"], summary, div[tabindex="0"]'))
          .filter((el) => isVis(el, 16, 16) && !el.disabled && el.getAttribute('aria-disabled') !== 'true');
        if (clickables.some((el) => NEW_SIDE_RE.test(labelOf(el)))) {
          return JSON.stringify({ ...base, ok: false, clicked: false, alreadyThere: false,
            drawerState: 'open_no_link', returnResult: 'bound_thread_link_not_found',
            error: 'bound_thread_link_not_found' });
        }
        for (const entry of DRAWER_ENTRIES) {
          const btn = clickables.find((el) => entry.re.test(labelOf(el))
            || entry.re.test(clean(el.getAttribute('aria-label') || el.getAttribute('title') || '')));
          if (!btn) continue;
          if (btn.getAttribute('aria-expanded') === 'true') {
            return JSON.stringify({ ...base, ok: false, clicked: false, alreadyThere: false,
              drawerState: 'open_no_link', returnResult: 'bound_thread_link_not_found',
              error: 'bound_thread_link_not_found' });
          }
          clickEl(btn);
          return JSON.stringify({ ...base, ok: true, clicked: true, alreadyThere: false,
            drawerState: 'opening:' + entry.kind, returnResult: 'drawer_opened' });
        }
        return JSON.stringify({ ...base, ok: false, clicked: false, alreadyThere: false,
          drawerState: 'closed_no_entry', returnResult: 'bound_thread_link_not_found',
          error: 'bound_thread_link_not_found' });
      } catch (err) {
        return JSON.stringify({ ok: false, clicked: false, alreadyThere: false,
          drawerState: 'error', returnResult: 'error',
          error: String(err && (err.message || err)) });
      }
    })();
"""#.replacingOccurrences(of: "__URL__", with: urlJson)
  }

  static func buildGroupPollJs(adapter: GroupSiteAdapter, jobId: String, memberAlias: String = "", boundThreadUrl: String? = nil, expectedNewThread: Bool = false) -> String {
    let boundJson = boundThreadUrl.map { jsonString($0) } ?? "null"
    let payloadJson = "{\"adapter\":\(jsonString(adapter)),\"jobId\":\(jsonString(jobId)),\"memberAlias\":\(jsonString(memberAlias)),\"boundThreadUrl\":\(boundJson),\"expectedNewThread\":\(expectedNewThread ? "true" : "false")}"
    return #"""
    (() => {
      try {
        const __args = __PAYLOAD__;
        const adapter = __args.adapter;
        const jobId = __args.jobId;
        const memberAlias = (__args.memberAlias || '').trim();
        const job = window.__museGroupJobs && window.__museGroupJobs[jobId];
        if (!job) return JSON.stringify({ state: 'error', text: '', error: 'The page was refreshed or the task context was lost.' });

        // v6.1: lock polling to the bound dedicated thread. The account
        // WebView is shared with the user's manual browsing, so reading
        // whatever chat is currently displayed lets another chat replace
        // the group reply. On URL mismatch we preserve the last valid
        // candidate and never sample the other chat. Navigating back via
        // location.href would reload the page and destroy this job, so we
        // wait for the user/SPA to return; a long-stable preserved final
        // may still complete the turn (see mismatchDoneMs below).
        const normPath = (raw) => {
          try {
            const u = new URL(raw, location.href);
            return u.pathname.replace(/\/+$/, '') || '/';
          } catch (_) { return ''; }
        };
        const boundPath = __args.boundThreadUrl ? normPath(__args.boundThreadUrl) : '';
        const expectedPathRaw = boundPath || job.lockedThreadPath || '';
        const currentPath = normPath(location.href);
        // v6.2: compare by thread id, not exact SPA path. Aliases
        // (/thread/<id> vs /c/<id> vs /chat/<id> vs /s/<id>), trailing
        // slash, query/hash and percent-encoding are the same thread;
        // exact-path mismatch early-returned before the anchor check and
        // the final reply was never sampled.
        const isPlaceholderThreadId = (id) => /^(?:new|new-chat|new_chat|create|draft|undefined|null)$/i.test(id || '');
        const threadIdFromPath = (path) => {
          const m = String(path || '').match(/^\/(?:c|chat|thread|s)\/([^/]+)/);
          if (!m) return '';
          let id = m[1];
          try { id = decodeURIComponent(m[1]); } catch (_) {}
          return isPlaceholderThreadId(id) ? '' : id;
        };
        const expectedPath = threadIdFromPath(expectedPathRaw) ? expectedPathRaw : '';
        const expectedThreadId = threadIdFromPath(expectedPath);
        const currentThreadId = threadIdFromPath(currentPath);
        const rawUrlMatch = expectedPath
          ? (expectedThreadId
              ? currentThreadId === expectedThreadId
              : currentPath === expectedPath)
          : null;
        // Anchor precheck before any mismatch early return: a page that
        // provably contains this turn's prompt (marker/needle/head count
        // above baseline) is the dispatch thread even when the stored
        // binding was stale or aliased. This only reads prompt anchors,
        // never busy words from reply prose.
        const countOccurrences = (hay, needle) => {
          if (!hay || !needle) return 0;
          return hay.split(needle).length - 1;
        };
        let anchorPreconfirmed = false;
        let anchorPreEvidence = 'none';
        try {
          const endMarkerPre = '（请直接回答「当前问题」，不要复述上方方括号标题）';
          // Strict: the full end marker alone, or needle AND head
          // together. A sidebar chat title containing the question line
          // must not override the URL lock in another chat.
          // v6.4: also scan textContent (virtualised/hidden nodes that
          // innerText omits) and a whitespace-normalised copy (React may
          // re-wrap the prompt), so a rendered-but-unmeasured prompt in
          // the bound thread still overrides a stale binding. Counts are
          // compared per-source against the same baseline, never summed.
          const normWsPre = (t) => String(t || '').replace(/\s+/g, ' ');
          // v6.5: never scan the whole body. The unsent prompt in the
          // composer and sidebar chat titles contain the same anchor
          // text, so body-wide counts falsely proved delivery while
          // the UI still showed 仍在傳送中 and no new chat existed.
          // Only chat-column text outside chrome/composer counts, and
          // even that is medium evidence until a user-turn node or the
          // full end marker in the message column confirms delivery.
          const chatTextExcludingChrome = () => {
            const parts = [];
            try {
              const walker = document.createTreeWalker(document.body, 4);
              let n;
              while ((n = walker.nextNode())) {
                const v = n.nodeValue;
                if (!v || !v.trim()) continue;
                const el = n.parentElement;
                if (!el || (el.closest && el.closest('nav, aside, header, footer, form, button, a, textarea, input, [contenteditable="true"], [role="textbox"], script, style'))) continue;
                parts.push(v.trim());
              }
            } catch (_) {}
            return parts.join('\n');
          };
          const chatOnlyText = chatTextExcludingChrome();
          const sources = [chatOnlyText];
          for (const rawSrc of sources) {
            for (const src of [rawSrc, normWsPre(rawSrc)]) {
              const needle = normWsPre(job.promptNeedle || '');
              const head = normWsPre(job.promptHead || '');
              const srcNorm = src === rawSrc ? null : src;
              const hay = srcNorm || src;
              const ndl = srcNorm ? needle : (job.promptNeedle || '');
              const hd = srcNorm ? head : (job.promptHead || '');
              if (countOccurrences(hay, srcNorm ? normWsPre(endMarkerPre) : endMarkerPre) > (job.baselineMarkerCount || 0)) {
                anchorPreconfirmed = true;
                anchorPreEvidence = 'precheck_end_marker';
                break;
              }
              if (ndl && hd
                  && countOccurrences(hay, ndl) > (job.baselineNeedleCount || 0)
                  && countOccurrences(hay, hd) > (job.baselineHeadCount || 0)) {
                anchorPreconfirmed = true;
                anchorPreEvidence = 'precheck_needle_head';
                break;
              }
            }
            if (anchorPreconfirmed) break;
          }
        } catch (_) {}
        // v6.6 pollution guard: the end marker is generic text present
        // in every group prompt, so another dedicated chat the user
        // switched to also contains it. Anchor evidence may override
        // the URL lock only when no bound thread id is known yet
        // (fresh thread not captured); with a known bound id, a
        // different current thread id is always a mismatch and its
        // DOM must never replace the group candidate.
        const anchorOverride = rawUrlMatch === false && anchorPreEvidence === 'precheck_end_marker' && !expectedThreadId && !job.lastText && !job.boundProvenThreadId && !job.sampledThreadId;
        if (anchorOverride && currentThreadId) job.lockedThreadPath = currentPath;
        let urlMatch = anchorOverride ? true : rawUrlMatch;
        // v6.9: once a candidate was sampled from a thread, switching
        // to a different formal thread is a mismatch even if the
        // manager bound URL was never captured (expectedPath empty).
        const sampledThreadId = job.sampledThreadId || job.boundProvenThreadId || '';
        const switchedFromSampledThread = Boolean(sampledThreadId && currentThreadId && currentThreadId !== sampledThreadId);
        if (switchedFromSampledThread) urlMatch = false;
        const hashText = (txt) => {
          let h = 2166136261;
          const str = txt || '';
          for (let i = 0; i < str.length; i++) { h ^= str.charCodeAt(i); h = Math.imul(h, 16777619); }
          return (h >>> 0).toString(16);
        };
        const maskThreadId = (id) => id ? (id.slice(0, 4) + '…' + id.slice(-2)) : '';
        const diagState = { stillUnsent: null, candidateAllowed: null, mismatchReason: '', generating: null, composerHasPrompt: null, anchorEvidence: anchorPreEvidence, userTurnFound: false, newThreadCreated: Boolean(currentThreadId && (!job.startThreadId || currentThreadId !== job.startThreadId)), statusTextKind: 'none', sendStage: 'poll', deliveryEvidence: 'none', pollutionGuard: anchorOverride ? 'anchor_override_no_bound_id' : 'thread_id_lock', candidateSourceThreadIdMasked: '', boundStale: false, captureRejectedReason: '', recoveryStage: 'none', blockedStreamingUpdate: false, assistantTurnPresent: false, sendingStatusMs: 0, lastCandidateProgressMs: 0 };
        const makeDiag = (signals, stableMs, anchorConfirmed) => ({
          urlMatch,
          urlMismatch: urlMatch === false,
          rawUrlMismatch: rawUrlMatch === false,
          anchorOverride,
          threadIdMatch: expectedThreadId ? currentThreadId === expectedThreadId : null,
          currentThreadIdMasked: maskThreadId(currentThreadId),
          boundThreadIdMasked: maskThreadId(expectedThreadId),
          // v6.7: WebView2's native wv.url() can stay on root `/`
          // after an SPA pushState into the new dedicated thread, so
          // manager-side capture reading only wv.url() never stored
          // bound_thread_url and the anti-pollution lock never armed.
          // Return the JS-side location for capture fallback; manager
          // strips these full-id fields from user-visible diag.
          locationHref: location.href,
          currentThreadUrl: currentThreadId ? (location.origin + currentPath) : '',
          jsThreadId: currentThreadId,
          anchorConfirmed: Boolean(anchorConfirmed),
          jsUrlMismatch: urlMatch === false,
          stillUnsent: diagState.stillUnsent,
          candidateAllowed: diagState.candidateAllowed,
          generating: diagState.generating,
          composerHasPrompt: diagState.composerHasPrompt,
          anchorEvidence: diagState.anchorEvidence,
          userTurnFound: diagState.userTurnFound,
          newThreadCreated: diagState.newThreadCreated,
          expectedNewThread: Boolean(__args.expectedNewThread),
          statusTextKind: diagState.statusTextKind,
          formalThreadPresent: Boolean(currentThreadId),
          mismatchReason: diagState.mismatchReason,
          signals: signals || [],
          stableMs: Math.round(stableMs || 0),
          candidateLength: (job.lastText || '').length,
          candidateHash: job.lastText ? hashText(job.lastText) : '',
          sendStage: diagState.sendStage,
          deliveryEvidence: diagState.deliveryEvidence,
          pollutionGuard: diagState.pollutionGuard,
          candidateSourceThreadIdMasked: diagState.candidateSourceThreadIdMasked || maskThreadId(expectedThreadId || currentThreadId),
          boundStale: Boolean(diagState.boundStale),
          captureRejectedReason: diagState.captureRejectedReason || '',
          recoveryStage: diagState.recoveryStage || 'none',
          blockedStreamingUpdate: Boolean(diagState.blockedStreamingUpdate),
          // v7.1 sending-stall diag: distinguishes a fake-generating
          // 仍在傳送中 stall (no assistant turn, no candidate progress
          // for the whole sending window) from true generation.
          assistantTurnPresent: Boolean(diagState.assistantTurnPresent),
          sendingStatusMs: Math.round(diagState.sendingStatusMs || (job.sendingStatusSince ? (Date.now() - job.sendingStatusSince) : 0)),
          lastCandidateProgressMs: Math.round(diagState.lastCandidateProgressMs || (job.lastCandidateProgressAt ? (Date.now() - job.lastCandidateProgressAt) : (Date.now() - (job.startedAt || Date.now())))),
        });
        // v6.8 stale-bound check: expected a fresh dedicated thread,
        // bound id differs from the current JS formal thread, and the
        // chat column contains prompt anchor text. Do not early-return
        // on weak precheck evidence alone (Anna diag only ever showed
        // precheck_end_marker); fall through to the full user-turn
        // detection below, which rebinds only on strong evidence and
        // otherwise returns the same mismatch diag without sampling.
        const expectedNewThreadArg = Boolean(__args.expectedNewThread);
        const boundStaleCheck = urlMatch === false && expectedNewThreadArg
          && Boolean(currentThreadId) && Boolean(expectedThreadId)
          && currentThreadId !== expectedThreadId && anchorPreconfirmed
          && !job.boundProvenThreadId && !job.sampledThreadId && !job.lastText;
        if (boundStaleCheck) {
          diagState.boundStale = true;
          diagState.recoveryStage = 'checking_current_thread_strong_anchor';
          diagState.pollutionGuard = 'stale_bound_checking_strong_anchor';
        }
        if (urlMatch === false && !boundStaleCheck) {
          // v6.4: explicit diag values on the mismatch path instead of
          // nulls, so a timeout diag shows the gate that blocked
          // sampling (candidateAllowed=false; stillUnsent was never
          // evaluated because this return precedes that check).
          diagState.candidateAllowed = false;
          diagState.stillUnsent = null;
          diagState.generating = null;
          diagState.composerHasPrompt = null;
          diagState.mismatchReason = 'url_mismatch_early_return';
          diagState.pollutionGuard = 'blocked_streaming_update';
          diagState.blockedStreamingUpdate = true;
          diagState.sendStage = 'poll_mismatch_preserve';
          diagState.candidateSourceThreadIdMasked = maskThreadId(expectedThreadId || sampledThreadId);
          const nowMs = Date.now();
          const stableMs = nowMs - (job.lastChangedAt || job.startedAt || nowMs);
          const isAsync = Boolean(adapter.asyncAgent);
          const mismatchDoneMs = isAsync
            ? ((job.lastText || '').length < 80 ? 45000 : 30000)
            : 22000;
          const diag = makeDiag(['url_mismatch'], stableMs, false);
          if (job.lastText && stableMs >= mismatchDoneMs) {
            if (job.observer) { try { job.observer.disconnect(); } catch (_) {} }
            delete window.__museGroupJobs[jobId];
            return JSON.stringify({ state: 'done', text: job.lastText, error: '', diag });
          }
          return JSON.stringify({ state: 'streaming', text: job.lastText || '', transient: true, error: '', diag });
        }

        const isVis = (el, minW = 16, minH = 12) => {
          if (!el || !el.isConnected) return false;
          const r = el.getBoundingClientRect();
          if (r.width < minW || r.height < minH) return false;
          let cur = el;
          for (let d = 0; cur && cur.nodeType === 1 && d < 8; d++) {
            try {
              const st = getComputedStyle(cur);
              if (st.display === 'none' || st.visibility === 'hidden') return false;
              const op = parseFloat(st.opacity);
              if (!Number.isNaN(op) && op < 0.05) return false;
            } catch (_) {}
            cur = cur.parentElement;
          }
          return true;
        };

        if (window.__museAutoApprove === true && typeof window.__museScanAutoApprove === 'function') {
          if (window.__museScanAutoApprove()) return JSON.stringify({ state: 'streaming', text: job.lastText || '' });
        }
        if ((typeof window.__museHasPendingApproval === 'function' && window.__museHasPendingApproval())
            || (typeof window.__museFindAuthPrompt === 'function' && window.__museFindAuthPrompt())) {
          return JSON.stringify({ state: 'needs_auth', text: job.lastText || '', error: 'This account triggered an authorization confirmation. Please click Allow on the native page, then retry.' });
        }

        const isInteractiveBtn = (b) => {
          if (!isVis(b, 12, 12) || b.disabled || b.getAttribute('aria-disabled') === 'true' || b.getAttribute('aria-hidden') === 'true') return false;
          try { if (getComputedStyle(b).pointerEvents === 'none') return false; } catch (_) {}
          return true;
        };
        const sendBtns = Array.from(document.querySelectorAll('button, [role="button"]')).filter((b) => {
          if (!isInteractiveBtn(b)) return false;
          const t = (b.innerText || b.getAttribute('aria-label') || b.getAttribute('title') || b.getAttribute('data-testid') || '').trim();
          return /^(发送|发送消息|傳送|傳送訊息|送出|Send|Send message)$/i.test(t);
        });
        const overlapsSendBtn = (el) => {
          if (!el || !sendBtns.length) return false;
          const r1 = el.getBoundingClientRect();
          return sendBtns.some((sb) => {
            if (sb === el) return false;
            const r2 = sb.getBoundingClientRect();
            return Math.abs(r1.top - r2.top) < 12 && Math.abs(r1.left - r2.left) < 12;
          });
        };

        const adapterStops = Array.isArray(adapter.stopButtonSelectors) ? adapter.stopButtonSelectors.filter(Boolean) : [];
        const baseStopSelector = 'button[aria-label*="Stop" i], button[aria-label*="停止"], button[data-testid*="stop" i]';
        const stopSelector = adapterStops.length ? adapterStops.join(', ') + ', ' + baseStopSelector : baseStopSelector;
        // v6.1: strong signals (a real stop control) may block done;
        // weak signals (status-chrome busy words, resident
        // spinner/progressbar, disabled composer) must not block forever.
        let strongGenerating = false;
        let weakGenerating = false;
        const genSignals = [];
        let stopEls = [];
        try { stopEls = document.querySelectorAll(stopSelector); } catch (_) { stopEls = document.querySelectorAll(baseStopSelector); }
        for (const sEl of stopEls) {
          if (sEl.closest && sEl.closest('nav, aside, header')) continue;
          if (!isInteractiveBtn(sEl) || overlapsSendBtn(sEl)) continue;
          strongGenerating = true; genSignals.push('stop_selector');
          break;
        }
        if (!strongGenerating) {
          for (const b of document.querySelectorAll('button, [role="button"]')) {
            if (!isInteractiveBtn(b) || overlapsSendBtn(b)) continue;
            const txt = (b.innerText || b.getAttribute('aria-label') || b.getAttribute('title') || '').trim();
            if (/^(停止|停止生成|停止產生|停止回覆|停止回應|取消生成|取消產生|Stop|Stop generating|Stop response)$/i.test(txt)) { strongGenerating = true; genSignals.push('stop_label'); break; }
          }
        }

        const resolveActiveComposer = () => {
          if (job.composerEl && job.composerEl.isConnected) return job.composerEl;
          for (const sel of (adapter.composerSelectors || [])) {
            if (!sel) continue;
            try {
              const list = Array.from(document.querySelectorAll(sel)).filter((el) => isVis(el, 80, 16));
              if (list.length > 0) { list.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom); return list[0]; }
            } catch (_) {}
          }
          const fb = Array.from(document.querySelectorAll('textarea, [contenteditable="true"], [role="textbox"]')).filter((el) => isVis(el, 100, 16));
          fb.sort((a, b) => b.getBoundingClientRect().bottom - a.getBoundingClientRect().bottom);
          return fb[0] || null;
        };
        const resolveChatColumn = (comp) => {
          const winH = window.innerHeight || document.documentElement.clientHeight || 800;
          if (comp && comp.isConnected) {
            let cur = comp.parentElement;
            while (cur && cur !== document.body && cur !== document.documentElement) {
              const r = cur.getBoundingClientRect();
              if (r.height >= winH * 0.5 && r.width >= 220) return cur;
              cur = cur.parentElement;
            }
          }
          return document.querySelector('main, [role="main"]') || document.body;
        };
        const resolveComposerBar = (comp, col) => {
          const winH = window.innerHeight || document.documentElement.clientHeight || 800;
          if (!comp || !comp.isConnected) return null;
          let bar = comp;
          let cur = comp.parentElement;
          while (cur && cur !== col && cur !== document.body) {
            const r = cur.getBoundingClientRect();
            if (r.height >= winH * 0.36) break;
            bar = cur;
            cur = cur.parentElement;
          }
          return bar;
        };

        const activeComposer = resolveActiveComposer();
        if (activeComposer) job.composerEl = activeComposer;
        const composerVal = activeComposer ? (activeComposer.value || activeComposer.innerText || '').trim() : '';
        const chatCol = resolveChatColumn(activeComposer);
        const composerBar = resolveComposerBar(activeComposer, chatCol);
        const colRect = (chatCol && chatCol !== document.body) ? chatCol.getBoundingClientRect() : (job.chatColRect || null);

        if (!strongGenerating && composerBar && composerVal === '') {
          for (const b of composerBar.querySelectorAll('button, [role="button"]')) {
            if (!isInteractiveBtn(b) || overlapsSendBtn(b)) continue;
            const rectSvg = b.querySelector('svg rect');
            if (rectSvg && !b.querySelector('svg path, svg circle, svg line, svg polyline, svg polygon')) {
              const rRect = rectSvg.getBoundingClientRect();
              const rw = parseFloat(rectSvg.getAttribute('width') || '0') || rRect.width;
              const rh = parseFloat(rectSvg.getAttribute('height') || '0') || rRect.height;
              if (rw >= 6 && rw <= 20 && rh >= 6 && Math.abs(rw - rh) <= 2) { strongGenerating = true; genSignals.push('composer_stop_icon'); break; }
            }
          }
        }

        // v6.1 busyRe trap fix: never scan document.body / reply prose
        // for busy words. A technical final answer routinely contains
        // 工作中/執行中/子代理/背景工作, and a body-wide count then stays
        // above baseline forever. Only explicit status phrases inside
        // status/composer chrome count, as a weak signal. Noun-like
        // generic words (子代理/背景工作/工作中/執行中 alone) are removed.
        const statusBusyRe = /^(?:Researching\s+\w+|Searching\s+for\b|正在搜索|正在搜尋|正在联网搜索|正在聯網搜尋|正在检索|正在檢索|正在读取|正在讀取|正在解析|正在加载|正在載入|正在生成|正在產生|正在处理|正在處理|正在执行|正在執行|仍在发送中|仍在傳送中|傳送中|送出中|正在傳送|正在送出|正在發送|努力思考中|努力工作中|工具调用中|工具呼叫中|Thinking|Working|Generating|Processing)[….\s]*$/i;
        const countStatusBusyWords = () => {
          const seen = new Set();
          let count = 0;
          const consider = (raw) => {
            for (const line of String(raw || '').split(/\r?\n/)) {
              const t = line.trim();
              if (!t || t.length > 64 || seen.has(t)) continue;
              seen.add(t);
              if (statusBusyRe.test(t)) count++;
            }
          };
          try {
            const statusEls = document.querySelectorAll('[role="status"], [aria-live="polite"], [aria-live="assertive"], [data-testid*="status" i], [data-testid*="thinking" i], [data-testid*="progress" i]');
            for (const el of statusEls) {
              if (el.closest && el.closest('nav, aside, header, footer, article, [data-message-author-role], [data-role], [class*="markdown" i], [class*="prose" i]')) continue;
              if (isVis(el, 8, 8)) consider(el.innerText || el.textContent || '');
            }
          } catch (_) {}
          if (composerBar) consider(composerBar.innerText || '');
          return count;
        };
        const curStatusBusyCount = countStatusBusyWords();
        if (curStatusBusyCount > (job.baselineStatusBusyCount || 0)) { weakGenerating = true; genSignals.push('status_busy_words'); }
        {
          const busyScopes = [chatCol, composerBar].filter(Boolean);
          for (const scope of busyScopes) {
            const busyEls = scope.querySelectorAll('[aria-busy="true"], [role="progressbar"], [data-testid*="loading" i], [data-testid*="spinner" i], [class*="spinner" i], [class*="loading" i]');
            for (const el of busyEls) {
              if (el.closest && el.closest('nav, aside, header, footer')) continue;
              if (isVis(el, 8, 8)) { weakGenerating = true; genSignals.push('aria_busy_or_spinner'); break; }
            }
            if (weakGenerating) break;
          }
        }
        if (activeComposer && (activeComposer.disabled || activeComposer.getAttribute('aria-disabled') === 'true' || activeComposer.getAttribute('aria-busy') === 'true')) {
          weakGenerating = true; genSignals.push('composer_busy');
        }

        const extraWords = Array.isArray(adapter.transientStatusWords) ? adapter.transientStatusWords.map((w) => String(w || '').trim()).filter(Boolean) : [];
        const extraIdleRe = /^(?:空闲中|已连接|已阅读|消息|检查下载|Idle|Connected|Muse)$/i;
        let statusBusy = false;
        let progressText = '';
        const isIdleOnlyStatus = (s) => /^(?:(?:Muse|空闲中|已连接|已阅读|消息|检查下载|Idle|Connected)[….\s]*)+$/i.test((s || '').trim());
        const isTransientStatusText = (s) => {
          const t = (s || '').trim();
          if (!t) return false;
          if (memberAlias && t.toLowerCase() === memberAlias.toLowerCase()) return true;
          if (extraWords.some((w) => t === w || t === ('Muse\n' + w))) return true;
          return /^(?:(?:Muse)[ \t\r\n]+(?:正在[\u4e00-\u9fa5]{1,10}|[\u4e00-\u9fa5]{1,8}中|已连接|已阅读|消息|Thinking|Warming\s*up|Sending|Working|Searching|Researching|Replying|Retrieving|Loading|Idle|Connected)[….\s]*|(?:Muse)[ \t\r\n]*|(?:正在预热|预热中|空闲中|已连接|连接中|正在连接|仍在发送中|发送中|仍在傳送中|傳送中|送出中|正在傳送|正在送出|正在發送|仍在發送中|努力工作中|工作中|努力思考中|正在思考|思考中|正在搜索|正在搜尋|正在搜索网页|正在搜尋網頁|正在联网搜索|正在聯網搜尋|搜索中|搜尋中|正在检索|正在檢索|检索中|檢索中|正在回复|正在回覆|回复中|回覆中|正在分析|分析中|正在查询|正在查詢|查询中|查詢中|正在处理|正在處理|处理中|處理中|正在生成|正在產生|生成中|產生中|正在准备|正在準備|准备中|準備中|加载中|載入中|执行中|執行中|正在执行|正在執行|待命中|已阅读|消息|检查下载|Thinking|Warming\s*up|Sending|Working|Searching|Researching|Replying|Retrieving|Loading|Idle|Connected)[….\s]*)+$/i.test(t);
        };
        const isPreambleProgressOnly = (txt) => {
          const s = (txt || '').trim();
          if (!s || s.length > 180) return false;
          const lines = s.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
          if (lines.length === 0 || lines.length > 2) return false;
          const joined = lines.join(' ');
          if (/(?:成功了|完成了|已完成|結論是|结论是|答案是|結果是|结果是|可以|不行|是|否)[。！？.!?]?$/.test(joined) && joined.length <= 40) return false;
          if (/^-?\d+(?:[.,]\d+)?(?:\s*(?:元|%|秒|分鐘|分钟|小時|小时))?[。！？.!?]?$/.test(joined)) return false;
          return /^(?:我先|我來|我来|讓我先|让我先|先來|先来)[^。！？!?]{2,120}(?:再|然後|然后|接著|接着|之後|之后|並|并|，|,)[^。！？!?]{2,100}[。！？.!?]?$/.test(joined)
            || /^(?:我先|我來|我来|讓我先|让我先)(?:對照|对照|查看|檢查|检查|確認|确认|分析|整理|搜尋|搜索|查詢|查询|讀取|读取|閱讀|阅读|處理|处理|核對|核对|審查|审查|研究|比較|比较)[^。！？!?]{2,140}[。！？.!?]?$/.test(joined)
            || /^(?:Let me first|I'll first|I will first|First,? let me)\b[^.!?]{4,160}(?:then|and then|before)\b[^.!?]{2,120}[.!?]?$/i.test(joined);
        };
        const stripLeadingPreamble = (txt) => {
          const s = (txt || '').trim();
          const lines = s.split(/\r?\n/);
          if (lines.length < 2) return s;
          const first = (lines[0] || '').trim();
          const rest = lines.slice(1).join('\n').trim();
          return (rest.length >= 40 && isPreambleProgressOnly(first)) ? rest : s;
        };
        const isTransientProgressOnly = (txt) => {
          const s = (txt || '').trim();
          if (!s) return false;
          if (isTransientStatusText(s)) return !isIdleOnlyStatus(s) && (!memberAlias || s.toLowerCase() !== memberAlias.toLowerCase());
          if (isPreambleProgressOnly(s)) return true;
          const lines = s.split(/\r?\n/).map((l) => l.trim().replace(/[。….\s]+$/g, '')).filter(Boolean);
          if (lines.length === 0 || lines.length > 3 || s.length > 100) return false;
          return lines.every((l) =>
            /^(?:Muse)$/i.test(l)
            || (memberAlias && l.toLowerCase() === memberAlias.toLowerCase())
            || /^(?:正在|努力|准备|开始)[^\n。！？!?]{1,32}$/.test(l)
            || /^[\u4e00-\u9fa5A-Za-z0-9 _\-]{1,18}中$/.test(l)
            || /^(?:正在|努力|开始)?(?:搜索|联网搜索|检索|查询|思考|深度思考|分析|阅读|读取|读入|解析|打开|下载|提取|整合|合并|修订|完善|优化|确认|等待|接收|获取|拉取|同步|写入|保存|浏览|整理|生成|处理|准备|加载|连接|预热|调用|执行|工作|研究|检查|审阅|评审|核对|评估|起草|撰写|编写|规划|制定|综合|汇总|梳理|对比|查看|构思|草拟|校验|复核|总结)[^\n。！？!?]{0,30}$/.test(l)
            || /^(?:已(?:搜索|阅读|读取|检索|解析|接收|获取|加载|打开|提取|合并|整合|浏览|思考|检查|审阅|核对)[^\n。！？!?]{0,24})$/.test(l)
            || /^(?:Searching|Researching|Thinking|Analyzing|Reading|Browsing|Generating|Loading|Fetching|Parsing|Opening|Merging|Synthesizing|Processing|Preparing|Running|Calling|Executing|Working|Warming\s*up|Sending|Retrieving|Checking|Reviewing|Drafting|Writing|Planning|Summarizing|Verifying|Evaluating)\b[^\n.!?]{0,70}$/i.test(l)
          );
        };
        const escRe = (v) => v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        const cleanChrome = (txt) => {
          let s = (txt || '')
            .replace(/(\r?\n\s*(复制|Copy|Copy code|Regenerate|重新生成|重试|Retry|Share|分享|Edit|编辑|Like|Dislike)\s*)+$/gi, '')
            .trim();
          s = stripLeadingPreamble(s);
          if (isTransientProgressOnly(s)) { statusBusy = true; if (!progressText) progressText = s; return ''; }
          if (isTransientStatusText(s)) { if (!isIdleOnlyStatus(s) && !extraIdleRe.test(s)) statusBusy = true; return ''; }
          const leadStatusRe = /^(?:(?:Muse)\s*\r?\n+|(?:正在预热|预热中|空闲中|仍在发送中|发送中|仍在傳送中|傳送中|送出中|正在傳送|正在送出|正在發送|仍在發送中|正在搜索网页|正在联网搜索|正在搜索|搜索中|正在思考|思考中|读取中|解析中|处理中|生成中|正在[^\r\n。！？!?]{1,28}[。….]?|已(?:搜索|阅读|读取|检索|解析)[^\r\n]{0,20}[。….]?|Thinking[.\s]*|Searching[.\s]*|Reading[.\s]*|Thought for \d+s?)\s*\r?\n+)+/i;
          s = s.replace(leadStatusRe, '').trim();
          const tailRe = /(?:(?:Muse)[ \t\r\n]+(?:正在[\u4e00-\u9fa5]{1,10}|[\u4e00-\u9fa5]{1,8}中|已连接|已阅读|消息|Thinking|Warming\s*up|Sending|Working|Searching|Researching|Replying|Retrieving|Loading|Idle|Connected)(?:[ \t\r\n]+消息)?)+$|(?:\r?\n|\s|^)(?:Muse|已连接|连接中|正在连接|正在预热|预热中|空闲中|仍在发送中|发送中|仍在傳送中|傳送中|送出中|正在傳送|正在送出|正在發送|仍在發送中|努力工作中|工作中|努力思考中|正在思考|思考中|正在搜索|正在搜索网页|搜索中|正在检索|检索中|正在回复|回复中|正在分析|分析中|正在查询|查询中|正在处理|处理中|正在生成|生成中|正在准备|准备中|加载中|待命中|消息|检查下载|停止|发送|Sending|已阅读|附加文件|开始听写|添加附件|发送消息|留下心情|共享页面|更多选项|\d{1,2}:\d{2})$/i;
          for (let k = 0; k < 10; k++) {
            let next = s.replace(tailRe, '').trim();
            if (memberAlias) {
              const aliasRe = new RegExp('(?:\\r?\\n|^)\\s*' + escRe(memberAlias) + '\\s*$', 'i');
              next = next.replace(aliasRe, '').trim();
            }
            for (const ew of extraWords) {
              const ewRe = new RegExp('(?:\\r?\\n|\\s|^)(?:Muse\\s+)?' + escRe(ew) + '$', 'i');
              next = next.replace(ewRe, '').trim();
            }
            if (next === s) break;
            s = next;
          }
          if (isTransientProgressOnly(s)) { statusBusy = true; if (!progressText) progressText = s; return ''; }
          if (isTransientStatusText(s)) { if (!isIdleOnlyStatus(s) && !extraIdleRe.test(s)) statusBusy = true; return ''; }
          return s;
        };

        const normWs = (s) => (s || '').replace(/\s+/g, ' ').trim();
        const promptNorm = (job.promptText || '').trim();
        const promptNormWs = normWs(promptNorm);
        const isSameAsPrompt = (t) => {
          const s = (t || '').trim();
          if (!s || s === promptNorm) return true;
          const nt = normWs(s);
          if (nt.length >= 12 && promptNormWs.includes(nt)) return true;
          if (job.promptHead && s.includes(job.promptHead) && s.length <= promptNorm.length + 120) return true;
          if ((promptNorm.startsWith('[Stage requirements]') || promptNorm.startsWith('[阶段要求]')) && (s.startsWith('[Stage requirements]') || s.startsWith('[阶段要求]')) && s.length <= promptNorm.length + 120) return true;
          if (job.promptNeedle && s === job.promptNeedle && s.length <= promptNorm.length + 12) return true;
          if ((s.includes('do not repeat the bracketed headings above') || s.includes('不要复述上方方括号标题') || s.includes('不要重复上方协议标签') || s.includes('不要重复以上协议标签')) && (s.includes('[Current question]') || s.includes('[当前问题]') || s.includes('[用户问题]') || s.includes('[当前群聊发言]'))) return true;
          return false;
        };

        let scopedList = null;
        for (const sel of (adapter.messageListSelectors || [])) {
          if (!sel || sel === 'main') continue;
          try {
            const el = chatCol.querySelector(sel);
            if (el && el.getBoundingClientRect().height > 10) { scopedList = el; break; }
          } catch (_) {}
        }
        if (!scopedList) scopedList = chatCol.querySelector('[data-testid="message-list"], [data-testid*="chat-messages" i], [data-testid*="message-feed" i]');
        const searchRoot = scopedList || chatCol;
        const isOutOfColBounds = (el) => {
          if (!colRect || colRect.width < 120 || !el || !el.getBoundingClientRect) return false;
          const r = el.getBoundingClientRect();
          if (r.width === 0 && r.height === 0) return false;
          return r.right < colRect.left - 16 || r.left > colRect.right + 16;
        };
        const isExcluded = (el) => Boolean((composerBar && composerBar.contains(el)) || (el.closest && el.closest('nav, aside, header, footer, form')) || isOutOfColBounds(el));
        const isMessageWrapper = (el) => {
          const tid = (el.getAttribute('data-testid') || '').toLowerCase();
          if (/list|container|scroll|wrapper|feed|history|timestamp|time|date|header|footer|avatar/.test(tid)) return true;
          const nested = el.querySelectorAll('[data-message-author-role], [data-role], [data-testid="message-bubble"], [data-testid="message-text"], article').length;
          return nested > 1;
        };
        const extractCleanText = (rootNode, skipChrome) => {
          if (!rootNode) return '';
          const skipSel = skipChrome
            ? 'nav, aside, header, footer, form, button, script, style, time, svg, noscript, template, [hidden], [aria-hidden="true"]'
            : 'script, style, time, svg, noscript, template, [hidden], [aria-hidden="true"]';
          const blockSel = 'p, div, li, tr, h1, h2, h3, h4, h5, h6, pre, blockquote, article, section';
          const parts = [];
          let lastBlk = null, lastRow = null, lastCell = null;
          try {
            const walker = document.createTreeWalker(rootNode, 4);
            let n;
            while ((n = walker.nextNode())) {
              const v = n.nodeValue;
              if (!v || !v.trim()) continue;
              const p = n.parentElement;
              if (!p || (skipChrome && composerBar && composerBar.contains(p)) || (p.closest && p.closest(skipSel))) continue;
              if (skipChrome && isOutOfColBounds(p)) continue;
              const row = p.closest ? p.closest('tr') : null;
              const cell = p.closest ? p.closest('td, th') : null;
              const blk = (p.closest && p.closest(blockSel)) || p;
              if (parts.length > 0) {
                if (row && row === lastRow && cell && cell !== lastCell) parts.push(' | ');
                else if (blk !== lastBlk) parts.push('\n');
              }
              parts.push(v.trim());
              lastBlk = blk; lastRow = row; lastCell = cell;
            }
          } catch (_) {}
          return parts.join('').replace(/\n{3,}/g, '\n\n').trim();
        };
        const getNodeText = (el) => {
          if (!el) return '';
          if (el.querySelector && el.querySelector('table, tr')) return extractCleanText(el, false);
          const t = (el.innerText || '').trim();
          return t || extractCleanText(el, false);
        };
        const stripTailLite = (raw) => {
          let s = (raw || '').trim();
          for (let k = 0; k < 6; k++) {
            const next = s.replace(/(?:\r?\n|\s|^)(?:\d{1,2}:\d{2}|Muse|已阅读|已发送|已连接|空闲中|复制|Copy|消息|检查下载)$/i, '').trim();
            if (next === s) break;
            s = next;
          }
          return s;
        };
        const isOldBaselineText = (t) => {
          const raw = (t || '').trim();
          if (!raw) return true;
          const stripped = stripTailLite(raw);
          const nt = normWs(stripped);
          if (!nt) return true;
          if (job.baselineExact && (job.baselineExact.has(raw) || job.baselineExact.has(stripped))) return true;
          if (job.baselineCleanSet && (job.baselineCleanSet.has(raw) || job.baselineCleanSet.has(stripped))) return true;
          if (job.baselineLines && (job.baselineLines.has(raw) || job.baselineLines.has(stripped))) return true;
          if (nt.length >= 4 && job.baselineMainNorm && job.baselineMainNorm.includes(nt)) return true;
          if (nt.length >= 60 && job.baselineMainNorm) {
            const head48 = nt.slice(0, 48), tail48 = nt.slice(-48);
            if (job.baselineMainNorm.includes(head48) && job.baselineMainNorm.includes(tail48)) return true;
            const tLines = stripped.split(/\r?\n/).map((l) => normWs(l)).filter((l) => l.length >= 12);
            if (tLines.length >= 3) {
              let hits = 0;
              for (const ln of tLines) { if (job.baselineMainNorm.includes(ln)) hits++; }
              if (hits / tLines.length >= 0.7) return true;
            }
          }
          if (nt.length >= 24 && Array.isArray(job.baselineBlockNorms)) {
            for (const b of job.baselineBlockNorms) {
              if (b.includes(nt) || (nt.includes(b) && b.length >= nt.length * 0.75)) return true;
            }
          }
          return false;
        };
        const isBaselineNode = (el) => Boolean(el && job.baselineDomEls && job.baselineDomEls.has(el));
        const isAfterLastBaseline = (el) => Boolean(
          el && job.lastBaselineEl && job.lastBaselineEl.isConnected
          && el !== job.lastBaselineEl && !el.contains(job.lastBaselineEl) && !job.lastBaselineEl.contains(el)
          && (job.lastBaselineEl.compareDocumentPosition(el) & 4)
        );

        const adapterAsst = Array.isArray(adapter.assistantMessageSelectors) ? adapter.assistantMessageSelectors.filter(Boolean) : [];
        const baseMsgSelector = '[data-message-author-role], [data-role], [data-testid="message-bubble"], [data-testid="message-text"], [data-testid*="assistant" i], [data-testid*="response" i], [data-testid*="turn" i], article, [class*="markdown" i], [class*="prose" i]';
        const allNodesSelector = adapterAsst.length ? adapterAsst.join(', ') + ', ' + baseMsgSelector : baseMsgSelector;
        let rawNodeList = [];
        try { rawNodeList = Array.from(searchRoot.querySelectorAll(allNodesSelector)); } catch (_) { rawNodeList = Array.from(searchRoot.querySelectorAll(baseMsgSelector)); }
        const allNodes = rawNodeList.filter((el) => !isExcluded(el) && !isMessageWrapper(el) && isVis(el, 20, 12));

        const fullMain = extractCleanText(searchRoot, true);
        const endMarker = '(Please answer the "Current question" directly; do not repeat the bracketed headings above.)';
        const markerIdx = fullMain.lastIndexOf(endMarker);
        const needleIdx = job.promptNeedle ? fullMain.lastIndexOf(job.promptNeedle) : -1;
        const curMarkerCount = fullMain ? (fullMain.split(endMarker).length - 1) : 0;
        const curNeedleCount = (fullMain && job.promptNeedle) ? (fullMain.split(job.promptNeedle).length - 1) : 0;
        const curHeadCount = (fullMain && job.promptHead) ? (fullMain.split(job.promptHead).length - 1) : 0;
        const hasNewMarker = curMarkerCount > (job.baselineMarkerCount || 0);
        const hasNewNeedle = curNeedleCount > (job.baselineNeedleCount || 0);
        const hasNewHead = curHeadCount > (job.baselineHeadCount || 0);
        const hasNewUserTurn = hasNewMarker || hasNewNeedle || hasNewHead;

        let userIdx = -1;
        let userTurnSigMatch = false;
        const needleFull = job.promptNeedle || '';
        const needlePrefix = needleFull.length > 24 ? needleFull.slice(0, 24) : needleFull;
        const headFull = job.promptHead || '';
        const headPrefix = headFull.length > 24 ? headFull.slice(0, 24) : headFull;
        const matchesPromptSig = (txt) => Boolean(
          txt && (
            (needleFull && txt.includes(needleFull))
            || (needlePrefix.length >= 6 && txt.includes(needlePrefix))
            || (headFull && txt.includes(headFull))
            || (headPrefix.length >= 8 && txt.includes(headPrefix))
          )
        );
        if (needlePrefix || headPrefix || hasNewMarker) {
          for (let i = allNodes.length - 1; i >= 0; i--) {
            const el = allNodes[i];
            const rawT = getNodeText(el);
            if (!rawT) continue;
            if (isBaselineNode(el) && (!hasNewUserTurn || isOldBaselineText(rawT))) continue;
            if (matchesPromptSig(rawT) || (hasNewMarker && !isBaselineNode(el) && rawT.includes(endMarker))) { userIdx = i; userTurnSigMatch = matchesPromptSig(rawT); break; }
          }
        }
        let userAnchorEl = userIdx >= 0 ? allNodes[userIdx] : null;
        if (!userAnchorEl && (needlePrefix || headPrefix || hasNewMarker)) {
          try {
            const walker = document.createTreeWalker(searchRoot, 4);
            let tNode;
            while ((tNode = walker.nextNode())) {
              const p = tNode.parentElement;
              if (!p || isExcluded(p)) continue;
              const v = (tNode.nodeValue || '').trim();
              if (!v) continue;
              if (isBaselineNode(p) && (!hasNewUserTurn || isOldBaselineText(v))) continue;
              if (matchesPromptSig(v) || (hasNewMarker && !isBaselineNode(p) && v.includes(endMarker))) { userAnchorEl = p; if (matchesPromptSig(v)) userTurnSigMatch = true; }
            }
          } catch (_) {}
        }

        let userTurnBox = userAnchorEl;
        if (userTurnBox) {
          const trivialSiblingRe = /^(?:\d{1,2}:\d{2}|👍|❤️|😂|🎉|复制|编辑|重试|Copy|Edit|Retry|已发送|已读)$/i;
          let cur = userTurnBox.parentElement;
          while (cur && cur !== searchRoot && cur !== chatCol && cur !== document.body) {
            if (composerBar && cur.contains(composerBar)) break;
            if (job.lastBaselineEl && job.lastBaselineEl.isConnected && cur.contains(job.lastBaselineEl)) break;
            const ct = (cur.innerText || '').trim();
            if (ct.length > promptNorm.length + 120) break;
            let hasAssistantSibling = false, seenBranch = false;
            for (const ch of cur.children) {
              if (ch === userTurnBox || ch.contains(userTurnBox)) { seenBranch = true; continue; }
              if (seenBranch) {
                const st = (ch.innerText || '').trim();
                if (st && !trivialSiblingRe.test(st)) { hasAssistantSibling = true; break; }
              }
            }
            if (hasAssistantSibling) break;
            userTurnBox = cur;
            cur = cur.parentElement;
          }
        }

        const extractAfterUserTurn = (rootNode, turnBox) => {
          if (!rootNode || !turnBox) return { text: '', hasFreshDom: false };
          const skipSel = 'nav, aside, header, footer, form, button, script, style, time, svg, noscript, template, [hidden], [aria-hidden="true"]';
          const blockSel = 'p, div, li, tr, h1, h2, h3, h4, h5, h6, pre, blockquote, article, section';
          const parts = [];
          let hasFreshDom = false, lastBlk = null, lastRow = null, lastCell = null;
          try {
            const walker = document.createTreeWalker(rootNode, 4);
            let n;
            while ((n = walker.nextNode())) {
              const v = n.nodeValue;
              if (!v || !v.trim()) continue;
              const p = n.parentElement;
              if (!p || (composerBar && composerBar.contains(p)) || (p.closest && p.closest(skipSel))) continue;
              if (turnBox === p || turnBox.contains(p) || (turnBox.compareDocumentPosition(p) & 4) === 0) continue;
              if (isBaselineNode(p) && job.lastBaselineEl && job.lastBaselineEl.isConnected && (job.lastBaselineEl.compareDocumentPosition(p) & 4) === 0) continue;
              if (isOutOfColBounds(p) || !isVis(p, 1, 1)) continue;
              if (!isBaselineNode(p)) hasFreshDom = true;
              const row = p.closest ? p.closest('tr') : null;
              const cell = p.closest ? p.closest('td, th') : null;
              const blk = (p.closest && p.closest(blockSel)) || p;
              if (parts.length > 0) {
                if (row && row === lastRow && cell && cell !== lastCell) parts.push(' | ');
                else if (blk !== lastBlk) parts.push('\n');
              }
              parts.push(v.trim());
              lastBlk = blk; lastRow = row; lastCell = cell;
            }
          } catch (_) {}
          return { text: parts.join('').replace(/\n{3,}/g, '\n\n').trim(), hasFreshDom };
        };

        const isBeforeUserAnchor = (el) => {
          const ref = userTurnBox || userAnchorEl;
          if (!ref || !el) return false;
          if (el === ref || el.contains(ref) || ref.contains(el)) return true;
          return (ref.compareDocumentPosition(el) & 4) === 0;
        };

        const confirmedNewTurn = Boolean(userTurnBox) && (!isBaselineNode(userTurnBox) || hasNewUserTurn);
        // v6.5 evidence grading: only a new user-turn DOM node or the
        // full end marker inside the message column proves delivery.
        // Sidebar titles, composer text and needle/head question lines
        // do not; they produced anchorConfirmed=true while Anna's
        // message still showed 仍在傳送中 and no new chat existed.
        const anchorConfirmed = confirmedNewTurn || hasNewMarker;
        const anchorEvidence = confirmedNewTurn
          ? 'user_turn'
          : hasNewMarker
            ? 'end_marker'
            : (hasNewNeedle || hasNewHead)
              ? 'needle_head'
              : anchorPreEvidence;
        diagState.anchorEvidence = anchorEvidence;
        diagState.userTurnFound = confirmedNewTurn;
        diagState.newThreadCreated = Boolean(currentThreadId && (!job.startThreadId || currentThreadId !== job.startThreadId));
        const composerHasPrompt = composerVal.length >= Math.min(20, promptNorm.length)
          && (composerVal === promptNorm || normWs(composerVal).includes(promptNormWs));
        const stillUnsent = !anchorConfirmed && composerHasPrompt;
        diagState.composerHasPrompt = composerHasPrompt;
        // v6.6 strong delivery: a new user turn in a formal thread
        // with the composer cleared proves the prompt was sent and
        // generation started, even if a residual 仍在傳送中 status
        // line is still visible. That status alone must never flip
        // stillUnsent back on or report a send-trigger error.
        // v7.0: right after sending from a fresh side chat the URL
        // still sits on the /thread/new placeholder (currentThreadId
        // empty by design) while the user turn is already in the DOM,
        // the composer is cleared and the stop control is lit. That
        // is delivered-and-generating, not unsent: requiring a formal
        // thread id here made stalled_retry rebuild/resend 3 times
        // and kill both members with stillUnsent_new_thread_not_created
        // before the SPA jumped to the real /thread/<id>.
        const currentRawThreadSegment = (() => {
          const m = String(currentPath || '').match(/^\/(?:c|chat|thread|s)\/([^/]+)/);
          if (!m) return '';
          try { return decodeURIComponent(m[1]); } catch (_) { return m[1]; }
        })();
        const onPlaceholderThreadPath = isPlaceholderThreadId(currentRawThreadSegment);
        const strongDelivery = confirmedNewTurn && !composerHasPrompt
          && (Boolean(currentThreadId) || strongGenerating || onPlaceholderThreadPath);
        diagState.deliveryEvidence = strongDelivery
          ? (currentThreadId ? 'user_turn_formal_thread' : 'strong_placeholder')
          : anchorConfirmed
            ? 'anchor'
            : 'none';
        diagState.sendStage = strongDelivery ? 'delivered_generating' : 'poll';

        const now = Date.now();
        const isAsyncAgent = Boolean(adapter.asyncAgent);
        const netState = window.__museNet;
        const apiPats = Array.isArray(adapter.chatApiPatterns) ? adapter.chatApiPatterns.map((p) => String(p || '').toLowerCase()).filter(Boolean) : [];
        const netEntries = (netState && Array.isArray(netState.entries)) ? netState.entries.filter((e) => e && e.id > (job.netStartSeq || 0)) : [];
        const relevantNet = netEntries.filter((e) => {
          const u = (e.url || '').toLowerCase();
          const patMatch = apiPats.length ? apiPats.some((p) => u.includes(p)) : false;
          return e.method === 'POST' || e.isStream || patMatch;
        });
        const poolNet = relevantNet.filter((e) => e.method === 'POST' || e.isStream);
        const activePostStream = poolNet.some((e) => (e.method === 'POST' || (e.isStream && !isAsyncAgent)) && !e.done && (now - (e.updatedAt || e.startedAt || 0)) < 12000);
        const activePushStream = !isAsyncAgent && Boolean(netState && ((netState.wsLastAt > (job.netStartAt || 0) && now - netState.wsLastAt < 4000) || (netState.esLastAt > (job.netStartAt || 0) && now - netState.esLastAt < 4000)));
        const netGenerating = activePostStream || activePushStream;

        let candidateText = '';
        // v6.1: only sample assistant content when this page is proven to
        // be the bound thread (URL match) or contains this turn's prompt
        // anchor. Without either, the displayed chat may be another chat
        // the user switched to; its assistant text must never replace the
        // group reply.
        // v6.6: anchor evidence in a *different* formal thread does
        // not allow sampling. The generic end marker / prompt text
        // also exists in other group dedicated chats; sampling there
        // is exactly the switch-chat pollution regression. Anchor
        // only counts when the thread id matches the bound id, or
        // no bound id is known yet.
        const anchorThreadOk = !expectedThreadId || currentThreadId === expectedThreadId;
        // v6.8: strong recovery evidence is a prompt-signature user
        // turn in the message column, or end marker + needle + head
        // all newly present. Generic end marker alone (present in
        // every group chat) and precheck evidence never rebind.
        const strongRecoveryEvidence = (confirmedNewTurn && userTurnSigMatch)
          || (hasNewMarker && hasNewNeedle && hasNewHead);
        const staleBoundRecovery = boundStaleCheck && strongRecoveryEvidence;
        if (staleBoundRecovery) {
          diagState.recoveryStage = 'rebind_current_js_thread';
          diagState.pollutionGuard = 'stale_bound_rebound_strong_anchor';
          diagState.captureRejectedReason = '';
          job.lockedThreadPath = currentPath;
          job.boundProvenThreadId = currentThreadId;
        }
        const candidateAllowed = urlMatch === true || staleBoundRecovery || ((anchorConfirmed || hasNewUserTurn) && anchorThreadOk);
        if (!candidateAllowed) { diagState.pollutionGuard = 'blocked_streaming_update'; diagState.blockedStreamingUpdate = true; }
        if (anchorConfirmed && anchorThreadOk && currentThreadId) {
          // Anchor-proven page wins over a stale locked path, but
          // never re-lock onto a different known thread.
          job.lockedThreadPath = currentPath;
          job.boundProvenThreadId = currentThreadId;
        }
        diagState.stillUnsent = stillUnsent;
        diagState.candidateAllowed = candidateAllowed;
        if (boundStaleCheck && !staleBoundRecovery) {
          // Current formal thread differs from bound but only weak
          // evidence ties it to this turn: preserve candidate, do
          // not sample, do not capture. Manager keeps waiting /
          // bounded-errors with this diag instead of navigating to
          // a stale bound that may not exist.
          diagState.candidateAllowed = false;
          diagState.stillUnsent = null;
          diagState.generating = null;
          diagState.composerHasPrompt = null;
          diagState.mismatchReason = 'url_mismatch_early_return';
          diagState.pollutionGuard = 'blocked_streaming_update';
          diagState.blockedStreamingUpdate = true;
          diagState.sendStage = 'poll_mismatch_preserve';
          diagState.captureRejectedReason = 'weak_anchor_evidence';
          diagState.recoveryStage = 'stale_bound_weak_evidence';
          diagState.candidateSourceThreadIdMasked = maskThreadId(expectedThreadId);
          const nowMs2 = Date.now();
          const stableMs2 = nowMs2 - (job.lastChangedAt || job.startedAt || nowMs2);
          const diag2 = makeDiag(['url_mismatch'], stableMs2, false);
          const mismatchDoneMs2 = adapter.asyncAgent
            ? ((job.lastText || '').length < 80 ? 45000 : 30000)
            : 22000;
          if (job.lastText && stableMs2 >= mismatchDoneMs2) {
            if (job.observer) { try { job.observer.disconnect(); } catch (_) {} }
            delete window.__museGroupJobs[jobId];
            return JSON.stringify({ state: 'done', text: job.lastText, error: '', diag: diag2 });
          }
          return JSON.stringify({ state: 'streaming', text: job.lastText || '', transient: true, error: '', diag: diag2 });
        }
        // v6.2: stillUnsent must not permanently block sampling. The
        // composer may retain the prompt text or the SPA may lag after
        // sending, while the final reply is already in the DOM. Sample
        // whenever the candidate gate allows it; baseline/old-text
        // filters below still reject pre-existing replies, and a truly
        // unsent prompt produces no fresh candidate.
        if (candidateAllowed) {
          if (confirmedNewTurn) {
            const afterRes = extractAfterUserTurn(searchRoot, userTurnBox);
            const afterDom = cleanChrome(afterRes.text);
            if (afterDom && !isSameAsPrompt(afterDom)) {
              if (!isOldBaselineText(afterDom) || (afterRes.hasFreshDom && afterDom.length <= 80)) candidateText = afterDom;
            }
          }

          if (!candidateText && (urlMatch === true || confirmedNewTurn || hasNewUserTurn || allNodes.length > (job.baselineCount || 0))) {
            const baseAsstSelector = '[data-message-author-role="assistant"], [data-role="assistant"], [data-testid*="assistant" i]';
            const assistantSelector = adapterAsst.length ? adapterAsst.join(', ') + ', ' + baseAsstSelector : baseAsstSelector;
            let rawAsstNodes = [];
            try { rawAsstNodes = Array.from(searchRoot.querySelectorAll(assistantSelector)); } catch (_) { rawAsstNodes = Array.from(searchRoot.querySelectorAll(baseAsstSelector)); }
            const assistantNodes = rawAsstNodes.filter((el) => !isExcluded(el) && !isMessageWrapper(el) && isVis(el, 20, 12));
            const collectedAsst = [];
            for (const node of assistantNodes) {
              if (isBeforeUserAnchor(node)) continue;
              if (job.baselineEls && job.baselineEls.has(node)) continue;
              if (isBaselineNode(node) && isOldBaselineText(cleanChrome(getNodeText(node)))) continue;
              if (!userTurnBox && job.lastBaselineEl && job.lastBaselineEl.isConnected && !isAfterLastBaseline(node)) continue;
              if (assistantNodes.some((other) => other !== node && other.contains(node))) continue;
              const t = cleanChrome(getNodeText(node));
              if (!t || isSameAsPrompt(t)) continue;
              const allowShortRepeat = confirmedNewTurn && !isBaselineNode(node) && t.length <= 80;
              if (!allowShortRepeat && isOldBaselineText(t)) continue;
              collectedAsst.push(t);
            }
            if (collectedAsst.length > 0) candidateText = userTurnBox ? collectedAsst.join('\n\n') : collectedAsst[collectedAsst.length - 1];
          }

          if (!candidateText && !userTurnBox && (urlMatch === true || hasNewUserTurn || allNodes.length > (job.baselineCount || 0))) {
            for (let i = allNodes.length - 1; i >= 0; i--) {
              if (urlMatch !== true && i < (job.baselineCount || 0)) continue;
              const el = allNodes[i];
              if (job.baselineEls && job.baselineEls.has(el)) continue;
              if (isBaselineNode(el)) continue;
              if (job.lastBaselineEl && job.lastBaselineEl.isConnected && !isAfterLastBaseline(el)) continue;
              if (el.getAttribute('data-message-author-role') === 'user' || el.getAttribute('data-role') === 'user') continue;
              const rawElText = getNodeText(el);
              if (!rawElText || matchesPromptSig(rawElText)) continue;
              if (job.baselineSet && job.baselineSet.has(rawElText.slice(0, 220))) continue;
              let t = rawElText;
              if (t.startsWith(promptNorm)) t = t.slice(promptNorm.length).trim();
              t = cleanChrome(t);
              if (!t || isSameAsPrompt(t) || isOldBaselineText(t)) continue;
              candidateText = t;
              break;
            }
          }

          if (!candidateText) {
            let sliceStart = -1;
            if ((hasNewMarker || urlMatch === true) && markerIdx >= 0) sliceStart = markerIdx + endMarker.length;
            else if ((hasNewNeedle || urlMatch === true) && needleIdx >= 0) sliceStart = needleIdx + job.promptNeedle.length;
            if (sliceStart >= 0) {
              const after = cleanChrome(fullMain.slice(sliceStart));
              if (after && !isSameAsPrompt(after) && !isOldBaselineText(after)) candidateText = after;
            }
          }

          if (!candidateText) {
            for (let i = poolNet.length - 1; i >= 0; i--) {
              const nt = cleanChrome((poolNet[i].text || '').trim());
              if (nt && !isSameAsPrompt(nt) && !isOldBaselineText(nt)) { candidateText = nt; break; }
            }
            if (!candidateText && netState && netState.esLastAt > (job.netStartAt || 0) && netState.esText) {
              const est = cleanChrome(netState.esText);
              if (est && !isSameAsPrompt(est) && !isOldBaselineText(est)) candidateText = est;
            }
          }
        }

        if (candidateText) diagState.candidateSourceThreadIdMasked = maskThreadId(currentThreadId);
        const cleanupJob = () => {
          if (job && job.observer) { try { job.observer.disconnect(); } catch (_) {} }
          delete window.__museGroupJobs[jobId];
        };

        if (statusBusy) { weakGenerating = true; genSignals.push('status_text'); }
        if (netGenerating) genSignals.push('network');
        const isGenerating = strongGenerating || weakGenerating || netGenerating;

        if (candidateText && currentThreadId) job.sampledThreadId = currentThreadId;
        if (candidateText && candidateText !== job.lastText) {
          job.lastText = candidateText;
          job.lastChangedAt = now;
          job.lastCandidateProgressAt = now;
        }
        diagState.lastCandidateProgressMs = job.lastCandidateProgressAt
          ? (now - job.lastCandidateProgressAt)
          : (now - (job.startedAt || now));
        // v7.1: an assistant turn after this prompt (even preamble /
        // transient-only, which cleanChrome hides from candidateText)
        // proves generation really started; its absence is required
        // before a sending status may be treated as a stall.
        diagState.assistantTurnPresent = Boolean(candidateText || job.lastText);
        if (!diagState.assistantTurnPresent && candidateAllowed && userTurnBox) {
          try {
            const baseAsstSelector2 = '[data-message-author-role="assistant"], [data-role="assistant"], [data-testid*="assistant" i]';
            const assistantSelector2 = adapterAsst.length ? adapterAsst.join(', ') + ', ' + baseAsstSelector2 : baseAsstSelector2;
            let rawAsst2 = [];
            try { rawAsst2 = Array.from(searchRoot.querySelectorAll(assistantSelector2)); } catch (_) { rawAsst2 = Array.from(searchRoot.querySelectorAll(baseAsstSelector2)); }
            for (const node of rawAsst2) {
              if (isExcluded(node) || isMessageWrapper(node) || !isVis(node, 20, 12)) continue;
              if (isBeforeUserAnchor(node)) continue;
              if (job.baselineEls && job.baselineEls.has(node)) continue;
              const t = getNodeText(node);
              if (!t || isSameAsPrompt(t)) continue;
              if (isBaselineNode(node) && isOldBaselineText(cleanChrome(t))) continue;
              diagState.assistantTurnPresent = true;
              break;
            }
          } catch (_) {}
        }

        const stableMs = now - (job.lastChangedAt || job.startedAt);
        const elapsedMs = now - job.startedAt;
        const recentDomMut = Boolean(job.lastDomMutAt && (now - job.lastDomMutAt) < (isAsyncAgent ? 2500 : 1200));
        if (recentDomMut) genSignals.push('dom_mutation');
        const effectiveGenerating = isGenerating || recentDomMut;
        diagState.generating = effectiveGenerating;

        if (job.lastText) {
          const trimmedLines = job.lastText.trim().split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
          const lastLine = trimmedLines.length ? trimmedLines[trimmedLines.length - 1] : '';
          const looksIncomplete =
            (job.lastText.length < 24 && !/[。！？.!?]$/.test(job.lastText))
            || /(?:[:：\-—*•]|^(?:#{1,6}\s+|\d+[.、]\s*)[^\n。！？.!?]{1,28})$/.test(lastLine);
          const neededStableMs = isAsyncAgent
            ? (looksIncomplete ? 15000 : (job.lastText.length < 80 ? 12000 : 6000))
            : (looksIncomplete ? 3600 : (job.lastText.length < 24 ? 1800 : 1400));
          // v6.1 escape hatches: job.lastText is never preamble-only
          // (cleanChrome treats preamble as transient), so a stable
          // non-preamble candidate may finish despite weak signals, and
          // even a possibly-false-positive strong signal cannot block
          // forever. Short answers keep longer windows than long finals.
          const weakEscapeMs = isAsyncAgent
            ? Math.max(neededStableMs, job.lastText.length < 80 ? 20000 : 15000)
            : Math.max(neededStableMs + 3000, 4200);
          const strongEscapeMs = isAsyncAgent
            ? (job.lastText.length < 80 ? 60000 : 45000)
            : 22000;
          const diag = makeDiag(genSignals, stableMs, anchorConfirmed);
          if (
            (!effectiveGenerating && stableMs >= neededStableMs)
            || (!strongGenerating && stableMs >= weakEscapeMs)
            || stableMs >= strongEscapeMs
          ) {
            cleanupJob();
            return JSON.stringify({ state: 'done', text: job.lastText, error: '', diag });
          }
          return JSON.stringify({ state: 'streaming', text: job.lastText, transient: false, error: '', diag });
        }

        const okPost = [...relevantNet].reverse().find((e) => e.method === 'POST' && e.status >= 200 && e.status < 300);
        const fatalChatNet = [...relevantNet].reverse().find((e) => e.status === 401 || e.status === 403 || e.status === 429 || (e.method === 'POST' && e.status >= 400));
        if (!isGenerating && fatalChatNet && (now - (fatalChatNet.updatedAt || fatalChatNet.startedAt)) >= 2500) {
          cleanupJob();
          const msg = (fatalChatNet.status === 401 || fatalChatNet.status === 403)
            ? ('Account sign-in has expired (HTTP ' + fatalChatNet.status + '). Please go to that account\'s page and sign in again.')
            : fatalChatNet.status === 429
              ? 'Site rate limit triggered (HTTP 429). Please retry later.'
              : ('API returned an error (HTTP ' + fatalChatNet.status + (fatalChatNet.errorSnippet ? ': ' + fatalChatNet.errorSnippet : '') + ')');
          return JSON.stringify({ state: 'error', text: '', error: msg, diag: makeDiag(genSignals, 0, anchorConfirmed) });
        }

        const sendingRe = /(?:仍在(?:发送|傳送|發送)中|(?:正在)?(?:傳送|送出|發送|发送)中|正在(?:傳送|送出|發送|发送))/;
        let sendingStatusText = Boolean(progressText && sendingRe.test(progressText));
        if (!sendingStatusText) {
          // The pending-message status may live on the user bubble or
          // composer chrome rather than in progressText; scan exact
          // status lines in the chat column (not reply prose).
          try {
            const walker = document.createTreeWalker(chatCol, 4);
            let n;
            while ((n = walker.nextNode())) {
              const v = (n.nodeValue || '').trim().replace(/[。….\s]+$/g, '');
              if (!v || v.length > 24) continue;
              const el = n.parentElement;
              if (!el || (el.closest && el.closest('nav, aside, header, footer, script, style, [class*="markdown" i], [class*="prose" i]'))) continue;
              if (activeComposer && activeComposer.contains(el)) continue;
              if (/^(?:仍在(?:发送|傳送|發送)中|(?:正在)?(?:傳送|送出|發送|发送)中|正在(?:傳送|送出|發送|发送))$/.test(v)) { sendingStatusText = true; break; }
            }
          } catch (_) {}
        }
        diagState.statusTextKind = sendingStatusText
          ? 'sending'
          : effectiveGenerating
            ? 'generating'
            : progressText
              ? 'progress'
              : 'none';
        // v7.1: strongDelivery used to suppress stalled_retry forever,
        // so a web-side 仍在傳送中 fake-generating stall (user turn in
        // DOM, composer cleared, stop/status/aria lit, candidate empty
        // for the full 270s) never recovered. Keep the first 45s of
        // strong-delivery protection, then treat a *continuous* sending
        // status with no candidate and no assistant turn as a suspected
        // stall and ask the manager to reconcile by reloading the bound
        // thread. Network activity only ever *excludes* the stall: for
        // async agents activePushStream is always false and a thinking
        // turn may have no active POST, so missing network alone must
        // never be the stall condition.
        if (sendingStatusText && strongDelivery && !candidateText && !job.lastText && !diagState.assistantTurnPresent) {
          if (!job.sendingStatusSince) job.sendingStatusSince = now;
        } else {
          job.sendingStatusSince = 0;
        }
        const sendingStatusMs = job.sendingStatusSince ? (now - job.sendingStatusSince) : 0;
        diagState.sendingStatusMs = sendingStatusMs;
        const sendingStallSuspected = strongDelivery && sendingStatusText
          && sendingStatusMs >= 45000
          && !candidateText && !job.lastText
          && !diagState.assistantTurnPresent
          && !netGenerating;
        if (sendingStallSuspected && !job.sendingStallReconcileRequested) {
          job.sendingStallReconcileRequested = true;
          diagState.sendStage = 'sending_stall_reconcile';
          diagState.recoveryStage = 'sending_stall_reconcile';
          diagState.stillUnsent = false;
          return JSON.stringify({ state: 'sending_stall_reconcile', text: '疑似卡在傳送中，正在確認…', transient: true, error: '', diag: makeDiag(genSignals, 0, anchorConfirmed) });
        }
        // A persistent sending status with no strong delivery proof
        // (or an expected new thread that never materialised) is a
        // genuine stall even when the composer was already cleared
        // into a pending bubble: diag stillUnsent must not say false
        // while the UI says 仍在傳送中.
        const expectedNewThread = Boolean(__args.expectedNewThread);
        // job.startThreadId may already be the freshly created
        // thread (baseline captured after creation), making
        // newThreadCreated=false even though the formal thread
        // exists and the user turn landed. Strong delivery therefore
        // also proves the expected new thread materialised.
        const newThreadMissing = expectedNewThread && !diagState.newThreadCreated && !strongDelivery;
        const stillUnsentEffective = !strongDelivery && !job.lastText && !candidateText
          && ((stillUnsent) || (sendingStatusText && (!anchorConfirmed || newThreadMissing)));
        if (stillUnsentEffective) diagState.sendStage = 'still_unsent';
        diagState.stillUnsent = stillUnsentEffective;
        const stuckStillSending = sendingStatusText && elapsedMs >= 15000;
        // v6.5 field case: anchorConfirmed=true, stillUnsent=false and
        // stop/status generating signals were present with candidate
        // still empty, yet the sending-status progress text alone
        // returned stalled_retry until the manager exhausted retries
        // and reported stage=stillUnsent. A delivered/generating turn
        // must keep polling for candidate/final. Retry only the true
        // unsent shape: prompt still in composer, no anchor, no
        // generating signal, and no candidate yet.
        // Weak status/spinner signals can be the sending status
        // itself, so they do not block a true composer stall; a real
        // stop control or active network stream does.
        const canStalledRetry = !strongDelivery && stillUnsentEffective
          && (!anchorConfirmed || newThreadMissing)
          && (!strongGenerating || newThreadMissing)
          && !netGenerating
          && !job.lastText;
        if (canStalledRetry && (stuckStillSending || elapsedMs >= 20000)) {
          // Do not cleanupJob: manager retries send with the same jobId
          // and the send script dedupes against this job's baseline.
          return JSON.stringify({ state: 'stalled_retry', text: '', error: '', stage: 'stillUnsent', diag: makeDiag(genSignals, 0, anchorConfirmed) });
        }

        if (!job.lastText && sendingStallSuspected) {
          progressText = '疑似卡在傳送中，正在確認…';
        } else if (!job.lastText && (strongDelivery || (anchorConfirmed && !newThreadMissing)) && effectiveGenerating && sendingStatusText) {
          progressText = '已送達，正在生成…';
        }
        if (isAsyncAgent && !job.lastText && !progressText && anchorConfirmed && elapsedMs >= 7000) {
          progressText = okPost ? ('Delivered (HTTP ' + okPost.status + '), waiting for a reply…') : 'Message sent, waiting for a reply…';
        }

        const timedOut = stillUnsentEffective
          ? (elapsedMs >= 20000)
          : isAsyncAgent
            ? (elapsedMs >= 270000)
            : (!isGenerating && elapsedMs >= 65000);
        if (timedOut) {
          cleanupJob();
          const waitedSec = Math.round(elapsedMs / 1000);
          const msg = stillUnsentEffective
            ? 'Message was entered but sending was not triggered automatically. Please go to that account\'s page and check the input box.'
            : okPost
              ? ('Message delivered (waited ' + waitedSec + 's), but no new reply was received. You can check the account page or click Retry.')
              : (!anchorConfirmed && !relevantNet.some((e) => e.method === 'POST'))
                ? 'No send request detected. Please check the account\'s sign-in or network status and retry.'
                : ('No new reply detected after sending (waited ' + waitedSec + 's). You can check the page or click Retry.');
          return JSON.stringify({ state: 'error', text: '', error: msg, diag: makeDiag(genSignals, 0, anchorConfirmed) });
        }

        return JSON.stringify({ state: 'streaming', text: progressText, transient: Boolean(progressText), error: '', diag: makeDiag(genSignals, 0, anchorConfirmed) });
      } catch (err) {
        return JSON.stringify({ state: 'error', text: '', error: String(err && (err.message || err)) });
      }
    })();
"""#.replacingOccurrences(of: "__PAYLOAD__", with: payloadJson)
  }
}
