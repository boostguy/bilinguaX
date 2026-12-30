(() => {
  if (window.__bilinguaxYtTimedTextBridgeInstalled) return;
  window.__bilinguaxYtTimedTextBridgeInstalled = true;

  const MSG_PAYLOAD = '__BILINGUAX_YT_TIMEDTEXT__';
  const MSG_READY = '__BILINGUAX_YT_TIMEDTEXT_READY__';
  const MAX_BUFFER = 8;
  const buffer = [];

  const isTimedTextUrl = (raw) =>
    typeof raw === 'string' && raw.includes('/api/timedtext');

  const publish = (url, body) => {
    if (!url || typeof body !== 'string' || body.trim().length === 0) return;
    const entry = { type: MSG_PAYLOAD, url, body };
    buffer.push(entry);
    while (buffer.length > MAX_BUFFER) buffer.shift();
    try {
      window.postMessage(entry, window.location.origin);
    } catch (_) {}
  };

  window.addEventListener('message', (event) => {
    if (event.source !== window) return;
    const data = event.data;
    if (!data || data.type !== MSG_READY) return;
    for (const entry of buffer) {
      try {
        window.postMessage(entry, window.location.origin);
      } catch (_) {}
    }
  });

  // Passively observe window.fetch responses for /api/timedtext so prefetching
  // works even when YouTube clears PerformanceResourceTiming or requires PO tokens.
  const origFetch = window.fetch;
  if (typeof origFetch === 'function') {
    window.fetch = function (...args) {
      const req = args[0];
      const reqUrl =
        typeof req === 'string'
          ? req
          : req && typeof req.url === 'string'
            ? req.url
            : '';
      const promise = origFetch.apply(this, args);
      if (isTimedTextUrl(reqUrl)) {
        promise
          .then((resp) => {
            if (!resp || !resp.ok) return null;
            const resolvedUrl = resp.url || reqUrl;
            return resp.clone().text().then((body) => ({ resolvedUrl, body }));
          })
          .then((result) => {
            if (result && result.body) publish(result.resolvedUrl, result.body);
          })
          .catch(() => {});
      }
      return promise;
    };
  }

  // Passively observe XMLHttpRequest responses for /api/timedtext.
  const origOpen = XMLHttpRequest.prototype.open;
  const origSend = XMLHttpRequest.prototype.send;
  if (typeof origOpen === 'function' && typeof origSend === 'function') {
    XMLHttpRequest.prototype.open = function (method, url, ...rest) {
      try {
        this.__bilinguaxUrl = typeof url === 'string' ? url : String(url || '');
      } catch (_) {
        this.__bilinguaxUrl = '';
      }
      return origOpen.call(this, method, url, ...rest);
    };

    XMLHttpRequest.prototype.send = function (...args) {
      const reqUrl = this.__bilinguaxUrl || '';
      if (isTimedTextUrl(reqUrl)) {
        this.addEventListener('load', () => {
          try {
            if (this.status >= 200 && this.status < 300) {
              const respType = this.responseType || '';
              const resolvedUrl = this.responseURL || reqUrl;
              if (respType === '' || respType === 'text') {
                publish(resolvedUrl, this.responseText || '');
              } else if (respType === 'json' && this.response != null) {
                publish(resolvedUrl, JSON.stringify(this.response));
              }
            }
          } catch (_) {}
        });
      }
      return origSend.apply(this, args);
    };
  }
})();
