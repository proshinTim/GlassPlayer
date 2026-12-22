import Foundation

/// Страница-обёртка для серии в плеере Kodik.
///
/// Напрямую Kodik не открывается, только во фрейме. Управляем им его же
/// сообщениями `kodik_player_api`, а время и конец серии он присылает сам.
enum KodikPage {

    static let handler = "kodik"
    /// Адреса не существует: он нужен, чтобы отличить свою страницу от чужих переходов.
    static let base = URL(string: "https://glassplayer.invalid/")!

    static func html(for url: URL, token: String) -> String {
        let source = url.absoluteString
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
        return #"""
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
        iframe{border:0;width:100%;height:100%;display:block}</style></head><body>
        <iframe id="k" data-src="\#(source)" allow="autoplay *; fullscreen *; encrypted-media *"></iframe>
        <script>
        (function () {
          var frame = document.getElementById('k');
          function send(key, value) {
            window.webkit.messageHandlers.kodik.postMessage({
              token: '\#(token)', key: key, value: value === undefined ? null : value
            });
          }
          window.addEventListener('message', function (e) {
            if (e.source !== frame.contentWindow) { return; }
            var d = e.data;
            if (typeof d === 'string') { try { d = JSON.parse(d); } catch (x) { return; } }
            if (d && typeof d.key === 'string') {
              if (d.key === 'player-rendered') { clearInterval(starter); }
              send(d.key, typeof d.value === 'number' ? d.value : null);
            }
          });
          window.gpKodik = function (value) {
            frame.contentWindow.postMessage({ key: 'kodik_player_api', value: value }, '*');
          };
          // Курсор нужен только чтобы нажать что-то в самом плеере; над серией он мешает.
          window.addEventListener('load', function () {
            if (!window.__gp) { return; }
            var timer = null;
            ['move', 'tap'].forEach(function (name) {
              var original = window.__gp[name];
              window.__gp[name] = function (a, b) {
                window.__gp.showCursor(true);
                clearTimeout(timer);
                timer = setTimeout(function () { window.__gp.showCursor(false); }, 2500);
                return original(a, b);
              };
            });
            window.__gp.showCursor(false);
          });
          // Плеер строится только по команде «пуск», а готов ли он её принять,
          // не сообщает: повторяем, пока не ответит.
          var tries = 0;
          var starter = null;
          frame.addEventListener('load', function () {
            if (starter) { return; }
            window.gpKodik({ method: 'play' });
            starter = setInterval(function () {
              if (++tries > 15) { clearInterval(starter); return; }
              window.gpKodik({ method: 'play' });
            }, 1000);
          });
          frame.src = frame.getAttribute('data-src');
        })();
        </script></body></html>
        """#
    }
}
