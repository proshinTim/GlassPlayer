import Foundation

/// JavaScript, который внедряется в каждую страницу и каждый её фрейм.
///
/// Зачем: окно на внешнем дисплее у iOS «неинтерактивное» — касания до него не доходят
/// физически. Поэтому курсор и события мы рисуем и рассылаем сами, изнутри страницы.
///
/// Отдельная морока — iframe: у видеосервисов плеер почти всегда в нём, а `elementFromPoint`
/// из верхнего фрейма возвращает сам `<iframe>`, а не то, что внутри. Поэтому скрипт
/// внедряется во все фреймы, а верхний пересылает координаты внутрь через `postMessage`.
enum WebRemoteScript {

    static let source = #"""
    (function () {
      if (window.__gpReady) { return; }
      window.__gpReady = true;

      var isTop = (window.top === window);
      var cursor = null;
      var x = 0, y = 0;

      function vw() { return window.innerWidth || document.documentElement.clientWidth || 0; }
      function vh() { return window.innerHeight || document.documentElement.clientHeight || 0; }

      function ensureCursor() {
        if (!isTop || !document.body) { return; }
        if (cursor && cursor.parentNode) { return; }
        cursor = document.createElement('div');
        cursor.setAttribute('data-gp', 'cursor');
        cursor.style.cssText = [
          'position:fixed', 'left:0', 'top:0',
          'width:26px', 'height:26px',
          'margin-left:-13px', 'margin-top:-13px',
          'border-radius:50%',
          'border:2px solid rgba(255,255,255,.95)',
          'background:rgba(255,159,10,.5)',
          'box-shadow:0 0 0 1px rgba(0,0,0,.55), 0 3px 10px rgba(0,0,0,.45)',
          'z-index:2147483647',
          'pointer-events:none',
          'will-change:transform'
        ].join(';');
        document.body.appendChild(cursor);
        place();
      }

      function place() {
        if (cursor) { cursor.style.transform = 'translate(' + x + 'px,' + y + 'px)'; }
      }

      function clamp() {
        x = Math.max(0, Math.min(vw(), x));
        y = Math.max(0, Math.min(vh(), y));
      }

      function mkInit(type, px, py) {
        return {
          bubbles: true, cancelable: true, composed: true,
          clientX: px, clientY: py, screenX: px, screenY: py,
          view: window, button: 0,
          buttons: (type === 'mousedown' || type === 'pointerdown') ? 1 : 0
        };
      }

      function forwardToFrame(el, px, py, kind, dx, dy) {
        if (!el) { return false; }
        var tag = (el.tagName || '').toUpperCase();
        if (tag !== 'IFRAME' && tag !== 'FRAME') { return false; }
        var r = el.getBoundingClientRect();
        try {
          el.contentWindow.postMessage({
            __gp: kind,
            x: px - r.left, y: py - r.top,
            dx: dx || 0, dy: dy || 0
          }, '*');
          return true;
        } catch (e) { return false; }
      }

      function doHover(px, py) {
        var el = document.elementFromPoint(px, py);
        if (forwardToFrame(el, px, py, 'hover')) { return; }
        if (!el) { return; }
        try {
          el.dispatchEvent(new MouseEvent('mousemove', mkInit('mousemove', px, py)));
          el.dispatchEvent(new MouseEvent('mouseover', mkInit('mouseover', px, py)));
        } catch (e) {}
      }

      /// Многие плееры слушают только касания, а не мышь — поэтому шлём и то, и другое.
      function dispatchTouch(el, type, px, py) {
        if (!window.Touch || !window.TouchEvent) { return; }
        try {
          var t = new Touch({
            identifier: 1, target: el,
            clientX: px, clientY: py,
            pageX: px, pageY: py,
            screenX: px, screenY: py,
            radiusX: 10, radiusY: 10, force: 1
          });
          var ended = (type === 'touchend');
          el.dispatchEvent(new TouchEvent(type, {
            bubbles: true, cancelable: true, composed: true,
            touches: ended ? [] : [t],
            targetTouches: ended ? [] : [t],
            changedTouches: [t]
          }));
        } catch (e) {}
      }

      function doTap(px, py) {
        var el = document.elementFromPoint(px, py);
        if (forwardToFrame(el, px, py, 'tap')) { return 'iframe'; }
        if (!el) { return 'none'; }

        dispatchTouch(el, 'touchstart', px, py);
        var seq = ['pointerdown', 'mousedown', 'pointerup', 'mouseup'];
        for (var i = 0; i < seq.length; i++) {
          var t = seq[i];
          try {
            if (t.indexOf('pointer') === 0) {
              if (window.PointerEvent) { el.dispatchEvent(new PointerEvent(t, mkInit(t, px, py))); }
            } else {
              el.dispatchEvent(new MouseEvent(t, mkInit(t, px, py)));
            }
          } catch (e) {}
        }
        dispatchTouch(el, 'touchend', px, py);
        try { el.dispatchEvent(new MouseEvent('click', mkInit('click', px, py))); } catch (e) {}
        try { if (el.focus) { el.focus({ preventScroll: true }); } } catch (e) {}
        return (el.tagName || '?');
      }

      function scrollableAncestor(el) {
        while (el && el !== document.documentElement && el !== document.body) {
          var s = null;
          try { s = window.getComputedStyle(el); } catch (e) { break; }
          if (s && /(auto|scroll|overlay)/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 2) {
            return el;
          }
          el = el.parentElement;
        }
        return null;
      }

      function doScroll(px, py, dx, dy) {
        var el = document.elementFromPoint(px, py);
        if (forwardToFrame(el, px, py, 'scroll', dx, dy)) { return; }
        var target = scrollableAncestor(el);
        if (target) {
          target.scrollTop += dy;
          target.scrollLeft += dx;
        } else {
          window.scrollBy(dx, dy);
        }
      }

      function nativeSetter(el) {
        var tag = (el.tagName || '').toUpperCase();
        var proto = null;
        if (tag === 'INPUT') { proto = window.HTMLInputElement && window.HTMLInputElement.prototype; }
        else if (tag === 'TEXTAREA') { proto = window.HTMLTextAreaElement && window.HTMLTextAreaElement.prototype; }
        if (!proto) { return null; }
        var d = Object.getOwnPropertyDescriptor(proto, 'value');
        return (d && d.set) ? d.set : null;
      }

      function doType(text) {
        var el = document.activeElement;
        if (!el || el === document.body) { return false; }
        var setter = nativeSetter(el);
        if (setter) {
          setter.call(el, text);
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          return true;
        }
        if (el.isContentEditable) {
          el.textContent = text;
          el.dispatchEvent(new Event('input', { bubbles: true }));
          return true;
        }
        return false;
      }

      function doKey(key, code) {
        var el = document.activeElement || document.body;
        var init = { key: key, code: key, keyCode: code, which: code, bubbles: true, cancelable: true };
        try {
          el.dispatchEvent(new KeyboardEvent('keydown', init));
          el.dispatchEvent(new KeyboardEvent('keypress', init));
          el.dispatchEvent(new KeyboardEvent('keyup', init));
        } catch (e) {}
        if (key === 'Enter' && el.form) {
          try { el.form.requestSubmit ? el.form.requestSubmit() : el.form.submit(); } catch (e) {}
        }
      }

      // ---- Видео: выбор, разворот на весь экран ----

      function pickVideo() {
        var vs = document.querySelectorAll('video');
        var best = null, bestArea = 0;
        for (var i = 0; i < vs.length; i++) {
          var r = vs[i].getBoundingClientRect();
          var area = r.width * r.height;
          if (!vs[i].paused) { area += 1e7; }
          if (area > bestArea) { bestArea = area; best = vs[i]; }
        }
        return best;
      }

      var EXPAND_ID = '__gp_expand';

      function applyExpandCSS() {
        if (document.getElementById(EXPAND_ID)) { return; }
        var style = document.createElement('style');
        style.id = EXPAND_ID;
        style.textContent =
          'video{position:fixed !important;left:0 !important;top:0 !important;' +
          'width:100vw !important;height:100vh !important;max-width:none !important;' +
          'max-height:none !important;z-index:2147483646 !important;' +
          'background:#000 !important;object-fit:contain !important;margin:0 !important;}';
        (document.head || document.documentElement).appendChild(style);
      }

      function removeExpandCSS() {
        var s = document.getElementById(EXPAND_ID);
        if (s && s.parentNode) { s.parentNode.removeChild(s); }
      }

      function doExpand() {
        if (document.fullscreenElement || document.webkitFullscreenElement) {
          try { (document.exitFullscreen || document.webkitExitFullscreen).call(document); } catch (e) {}
          return 'exit';
        }
        if (document.getElementById(EXPAND_ID)) { removeExpandCSS(); return 'off'; }

        var v = pickVideo();
        if (!v) { return 'novideo'; }

        // Сначала честный Fullscreen API: кадр остаётся в нашем окне,
        // то есть на очках. Нативный webkitEnterFullscreen сюда не годится —
        // он утащил бы видео обратно на телефон.
        try { if (v.requestFullscreen) { v.requestFullscreen(); return 'api'; } } catch (e) {}
        try { if (v.webkitRequestFullscreen) { v.webkitRequestFullscreen(); return 'webkit'; } } catch (e) {}

        applyExpandCSS();
        return 'css';
      }

      // ---- Тёмная тема ----

      var DARK_ID = '__gp_dark';

      function setDark(on) {
        var existing = document.getElementById(DARK_ID);
        if (!on) {
          if (existing && existing.parentNode) { existing.parentNode.removeChild(existing); }
          return false;
        }
        if (existing) { return true; }

        var style = document.createElement('style');
        style.id = DARK_ID;
        // Инвертируем всю страницу, затем возвращаем в исходный вид картинки,
        // видео и вложенные фреймы — у фреймов своя копия скрипта, она
        // затемнит их содержимое отдельно и без двойной инверсии.
        style.textContent = [
          'html{filter:invert(1) hue-rotate(180deg) !important;background:#111 !important;}',
          'img,video,picture,canvas,svg,embed,object,iframe,[style*="background-image"]',
          '{filter:invert(1) hue-rotate(180deg) !important;}',
          '[data-gp="cursor"]{filter:invert(1) hue-rotate(180deg) !important;}'
        ].join('');
        (document.head || document.documentElement).appendChild(style);
        return true;
      }

      window.addEventListener('message', function (e) {
        var d = e.data;
        if (!d || typeof d !== 'object' || !d.__gp) { return; }
        if (d.__gp === 'tap') { doTap(d.x, d.y); }
        else if (d.__gp === 'hover') { doHover(d.x, d.y); }
        else if (d.__gp === 'scroll') { doScroll(d.x, d.y, d.dx, d.dy); }
      }, false);

      window.__gp = {
        move: function (dx, dy) {
          ensureCursor();
          x += dx; y += dy; clamp(); place();
          doHover(x, y);
          return [x, y];
        },
        center: function () {
          ensureCursor();
          x = vw() / 2; y = vh() / 2; place();
        },
        tap: function () { ensureCursor(); return doTap(x, y); },
        scroll: function (dx, dy) { doScroll(x, y, dx, dy); },
        type: function (t) { return doType(t); },
        key: function (k) {
          if (k === 'Enter') { doKey('Enter', 13); }
          else if (k === 'Backspace') { doKey('Backspace', 8); }
          else if (k === 'Escape') { doKey('Escape', 27); }
        },
        expand: function () { return doExpand(); },
        dark: function (on) { return setDark(on); },
        video: function (cmd, arg) {
          var vs = document.querySelectorAll('video');
          for (var i = 0; i < vs.length; i++) {
            try {
              if (cmd === 'play') { vs[i].play(); }
              else if (cmd === 'pause') { vs[i].pause(); }
              else if (cmd === 'toggle') { vs[i].paused ? vs[i].play() : vs[i].pause(); }
              else if (cmd === 'seek') { vs[i].currentTime = vs[i].currentTime + arg; }
            } catch (e) {}
          }
          return vs.length;
        },
        showCursor: function (on) {
          ensureCursor();
          if (cursor) { cursor.style.display = on ? 'block' : 'none'; }
        }
      };

      if (isTop) {
        var init = function () {
          ensureCursor();
          if (x === 0 && y === 0) { x = vw() / 2; y = vh() / 2; place(); }
        };
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', init);
        } else {
          init();
        }
        window.addEventListener('resize', function () { clamp(); place(); });
      }
    })();
    """#
}
