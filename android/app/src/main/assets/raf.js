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
