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
