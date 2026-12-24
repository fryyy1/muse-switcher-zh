(() => {
  try {
    const adapter = ({"adapter":__MUSE_ADAPTER_JSON__}).adapter;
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
