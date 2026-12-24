(() => {
  try {
    const adapter = ({"adapter":__MUSE_ADAPTER_JSON__}).adapter;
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
