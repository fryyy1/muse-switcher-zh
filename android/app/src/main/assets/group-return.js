(() => {
  const maskId = (id) => id ? (id.slice(0, 4) + '…' + id.slice(-2)) : '';
  try {
    const target = new URL(__MUSE_URL_JSON__, location.href);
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
