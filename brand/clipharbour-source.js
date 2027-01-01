/* ClipHarbour Studio — AGPL-3.0 source-code notice (kit v3, 31.12.2026).
 * Adds a small "Source code (AGPL-3.0)" link to every page of the studio. Injected by Caddy; Postiz bundles are not modified.
 * Corresponding source of this modified Postiz build: /source/clipharbour-studio-source.tar.gz on this server
 * (kit v3.1: served by this server's own Caddy from ./site/source/, no third-party host needed). */
(function(){
  if (window.__chSrc) return; window.__chSrc = 1;
  var HREF = '/source/clipharbour-studio-source.tar.gz';
  function add(){
    if (!document.body || document.getElementById('ch-source-link')) return;
    var a = document.createElement('a');
    a.id = 'ch-source-link'; a.href = HREF; a.setAttribute('download', 'clipharbour-studio-source.tar.gz');
    a.textContent = 'Source code (AGPL-3.0)';
    a.setAttribute('style', 'position:fixed;right:8px;bottom:6px;z-index:2147483000;font:12px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:#c9d1dc;background:rgba(12,15,22,.78);padding:2px 8px;border-radius:6px;text-decoration:underline;');
    document.body.appendChild(a);
  }
  function hydrated(){
    var els = document.querySelectorAll('input, button, a, form');
    for (var i = 0; i < els.length; i++) {
      var ks = Object.keys(els[i]);
      for (var j = 0; j < ks.length; j++) if (ks[j].indexOf('__reactFiber$') === 0 || ks[j].indexOf('__reactProps$') === 0) return true;
    }
    return false;
  }
  var t0 = Date.now();
  (function wait(){
    if (document.body && (hydrated() || Date.now() - t0 > 8000)) {
      setTimeout(add, 50);
      var k = 0, t = setInterval(function(){ add(); if (++k > 60) clearInterval(t); }, 1000);
      return;
    }
    setTimeout(wait, 30);
  })();
})();
