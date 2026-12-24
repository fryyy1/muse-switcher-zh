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
