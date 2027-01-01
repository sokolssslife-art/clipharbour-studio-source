(function(){
  if (window.__chBrand) return; window.__chBrand = 1;
  var BRAND = 'ClipHarbour Studio';
  function isAuth(){ return location.pathname.indexOf('/auth') === 0; }
  function fixTitle(){
    if (/postiz/i.test(document.title)) document.title = document.title.replace(/postiz/ig, BRAND);
    else if (isAuth() && document.title.indexOf(BRAND) === -1) document.title = BRAND + ' — Sign in';
  }
  function fixText(root){
    if (!root) return;
    var w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null), n, list = [];
    while ((n = w.nextNode())) { if (/postiz/i.test(n.nodeValue)) list.push(n); }
    for (var i = 0; i < list.length; i++) {
      var p = list[i].parentNode;
      if (p && /^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA)$/.test(p.nodeName)) continue;
      list[i].nodeValue = list[i].nodeValue.replace(/postiz/ig, BRAND);
    }
  }
  function fixAttrs(){
    var els = document.querySelectorAll('[alt*="ostiz"],[title*="ostiz"],[aria-label*="ostiz"],[placeholder*="ostiz"]');
    for (var i = 0; i < els.length; i++) ['alt','title','aria-label','placeholder'].forEach(function(a){
      var v = els[i].getAttribute(a); if (v && /postiz/i.test(v)) els[i].setAttribute(a, v.replace(/postiz/ig, BRAND));
    });
  }
  function fixLogo(){
    if (!isAuth()) return;
    var svgs = document.querySelectorAll('svg');
    for (var i = 0; i < svgs.length; i++) {
      var s = svgs[i];
      if (s.getAttribute('viewBox') === '0 0 101 33' && !s.getAttribute('data-ch-brand')) {
        s.setAttribute('data-ch-brand', '1');
        var d = document.createElement('div');
        d.className = 'ch-brand-logo';
        d.setAttribute('role', 'img');
        d.setAttribute('aria-label', BRAND);
        d.innerHTML = '<svg viewBox="0 0 64 64" width="34" height="34" aria-hidden="true"><rect width="64" height="64" rx="14" fill="#1f4fd1"></rect><path d="M14 40c8-18 28-18 36 0" stroke="#fff" stroke-width="5" fill="none" stroke-linecap="round"></path><circle cx="32" cy="24" r="6" fill="#7fd3ff"></circle></svg><span>ClipHarbour <b>Studio</b></span>';
        s.parentNode.replaceChild(d, s);
      }
    }
  }
  function hideSignup(){
    if (!isAuth()) return;
    var as = document.querySelectorAll('a[href="/auth"], a[href^="/auth?"]');
    for (var i = 0; i < as.length; i++) {
      var a = as[i];
      if (/sign\s*up|register|create account/i.test(a.textContent || '')) {
        var p = a.closest('p') || a;
        p.style.setProperty('display', 'none', 'important');
        p.setAttribute('data-ch-hidden-signup', '1');
      }
    }
  }
  function style(){
    if (document.getElementById('ch-brand-style')) return;
    var st = document.createElement('style'); st.id = 'ch-brand-style';
    st.textContent = '.ch-brand-logo{display:flex;align-items:center;gap:10px;color:#fff;font-size:22px;font-weight:600;letter-spacing:-.2px;line-height:1}.ch-brand-logo b{font-weight:800;color:#7fd3ff}';
    (document.head || document.documentElement).appendChild(st);
  }
  var busy = false;
  function run(){
    if (busy) return; busy = true;
    try { style(); fixTitle(); fixText(document.body); fixAttrs(); fixLogo(); hideSignup(); } catch (e) {}
    busy = false;
  }
  function start(){
    run();
    new MutationObserver(function(){ run(); }).observe(document.documentElement, { childList: true, subtree: true, characterData: true });
    var k = 0, t = setInterval(function(){ run(); if (++k > 40) clearInterval(t); }, 250);
  }
  // Wait until React has hydrated the server HTML (otherwise React reports a hydration mismatch, error #418).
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
    if (document.body && (hydrated() || Date.now() - t0 > 8000)) { setTimeout(start, 50); return; }
    setTimeout(wait, 30);
  })();
})();