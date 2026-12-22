import AVFoundation
import Combine
import UIKit
import WebKit

/// Вид с двумя слоями видео: один для обычного вывода, второй — для правой
/// половины кадра в стереорежимах. Масштаб и сдвиг считаются здесь же,
/// чтобы картинка оставалась резкой (а не растягивалась трансформацией).
final class DualVideoView: UIView {

    let leftLayer = AVPlayerLayer()
    let rightLayer = AVPlayerLayer()

    var stereo: StereoMode = .flat { didSet { setNeedsLayout() } }
    var zoom: CGFloat = 1 { didSet { setNeedsLayout() } }
    var offset: CGPoint = .zero { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        layer.addSublayer(leftLayer)
        layer.addSublayer(rightLayer)
        rightLayer.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) не используется") }

    func bind(_ player: AVPlayer) {
        leftLayer.player = player
        rightLayer.player = player
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let box = bounds
        guard box.width > 0, box.height > 0 else { return }

        switch stereo {
        case .flat:
            rightLayer.isHidden = true
            leftLayer.videoGravity = .resizeAspect
            leftLayer.frame = fit(into: box)

        case .sbsSource:
            // Кадр уже содержит два ракурса — отдаём его целиком, без полей,
            // иначе очки разведут по глазам не то, что нужно.
            rightLayer.isHidden = true
            leftLayer.videoGravity = .resize
            leftLayer.frame = fit(into: box)

        case .duplicate:
            rightLayer.isHidden = false
            leftLayer.videoGravity = .resizeAspect
            rightLayer.videoGravity = .resizeAspect
            let half = box.width / 2
            leftLayer.frame = fit(into: CGRect(x: box.minX, y: box.minY, width: half, height: box.height))
            rightLayer.frame = fit(into: CGRect(x: box.minX + half, y: box.minY, width: half, height: box.height))
        }
    }

    private func fit(into base: CGRect) -> CGRect {
        let width = base.width * zoom
        let height = base.height * zoom
        return CGRect(
            x: base.midX - width / 2 + offset.x * base.width,
            y: base.midY - height / 2 + offset.y * base.height,
            width: width,
            height: height
        )
    }
}

/// «Сцена» — единственный контейнер с картинкой (видео или веб-страница),
/// который переезжает между окном телефона и окном очков.
/// Переезд не пересоздаёт ни плеер, ни WKWebView, поэтому воспроизведение не рвётся.
final class StageHost: NSObject, ObservableObject {

    static let shared = StageHost()

    let container = UIView()
    let videoView = DualVideoView()
    let webView: WKWebView

    /// Второе окно для входа через Apple ID, ВКонтакте и прочих OAuth-форм.
    @Published private(set) var popupOpen = false

    /// Адрес открытой страницы — чтобы его было видно и можно было
    /// закрепить плиткой, не набирая заново.
    @Published private(set) var currentAddress = ""
    private var popupView: WKWebView?

    /// Команды пульта всегда идут в то окно, которое сейчас на виду.
    private var activeWebView: WKWebView { popupView ?? webView }

    /// Не nil, пока открыта серия в плеере Kodik. Метка отсекает сообщения чужих страниц.
    private var kodikToken: String?

    private weak var fallbackParent: UIView?
    private var cancellables = Set<AnyCancellable>()

    private override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        // Без этого Fullscreen API в WKWebView выключен, и кнопка «во весь экран»
        // на любом сайте просто ничего не делает.
        configuration.preferences.isElementFullscreenEnabled = true

        // Во все фреймы, не только в главный: плееры живут в iframe.
        let script = WKUserScript(
            source: WebRemoteScript.source,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        configuration.userContentController.addUserScript(script)

        webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()

        container.backgroundColor = .black
        container.clipsToBounds = true

        videoView.bind(PlayerEngine.shared.player)

        webView.configuration.userContentController.add(self, name: KodikPage.handler)

        decorate(webView)
        webView.uiDelegate = self
        webView.navigationDelegate = self

        pin(videoView, into: container)
        pin(webView, into: container)
        show(.idle)

        Settings.shared.geometryChanged
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.applyGeometry()
                self?.refreshDarkMode()
            }
            .store(in: &cancellables)

        applyGeometry()
    }

    private func decorate(_ view: WKWebView) {
        // Непрозрачным. У WKWebView с isOpaque = false композитные слои
        // умеют не отрисовываться вовсе, оставляя ровный чёрный
        // прямоугольник — а форма входа Apple живёт именно в таком слое,
        // в отдельном iframe с idmsa.apple.com.
        view.isOpaque = true
        view.backgroundColor = .black
        view.underPageBackgroundColor = .black
        view.scrollView.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.allowsBackForwardNavigationGestures = true
    }

    private func pin(_ view: UIView, into parent: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: parent.topAnchor),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
        ])
    }

    // MARK: - Геометрия

    func applyGeometry() {
        let settings = Settings.shared
        videoView.stereo = settings.stereo
        videoView.zoom = CGFloat(settings.zoom)
        videoView.offset = settings.offset

        let scale = CGFloat(settings.zoom)
        let dx = CGFloat(settings.offsetX) * webView.bounds.width
        let dy = CGFloat(settings.offsetY) * webView.bounds.height
        let transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        webView.transform = transform

        // Окно входа не масштабируем: трансформация ломает тайловую
        // отрисовку WKWebView, да и настройки картинки к форме входа
        // отношения не имеют.
        popupView?.transform = .identity
    }

    // MARK: - Что показываем

    func show(_ mode: StageMode) {
        videoView.isHidden = (mode != .video)
        webView.isHidden = (mode != .web)
        popupView?.isHidden = (mode != .web)
    }

    // MARK: - Переезд между окнами

    func attach(to parent: UIView) {
        guard container.superview !== parent else { return }
        container.removeFromSuperview()
        pin(container, into: parent)
        applyGeometry()
    }

    func registerFallback(_ parent: UIView) {
        fallbackParent = parent
        if container.superview == nil || !PlayerEngine.shared.externalConnected {
            attach(to: parent)
        }
    }

    func detach() {
        container.removeFromSuperview()
        if let fallback = fallbackParent {
            pin(container, into: fallback)
            applyGeometry()
        }
    }

    // MARK: - Веб: загрузка

    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    private(set) var homeURL: URL?

    func loadWeb(_ url: URL, desktop: Bool = false) {
        closePopup()
        kodikToken = nil
        homeURL = url
        webView.customUserAgent = desktop ? StageHost.desktopUserAgent : nil
        webView.load(URLRequest(url: url))
    }

    // MARK: - Плеер Kodik

    func loadKodik(_ url: URL) {
        closePopup()
        let token = UUID().uuidString
        kodikToken = token
        homeURL = nil
        webView.customUserAgent = nil
        webView.loadHTMLString(KodikPage.html(for: url, token: token), baseURL: KodikPage.base)
    }

    /// Уходим к другому видео: иначе звук серии остался бы играть за кадром.
    func closeKodik() {
        guard kodikToken != nil else { return }
        kodikToken = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    func kodik(_ method: String) { run("window.gpKodik && window.gpKodik({method:'\(method)'});") }
    func kodikSeek(to seconds: Double) {
        run("window.gpKodik && window.gpKodik({method:'seek',seconds:\(max(0, seconds))});")
    }

    func webGoBack() {
        if let popup = popupView {
            if popup.canGoBack { popup.goBack() } else { closePopup() }
            return
        }
        if webView.canGoBack { webView.goBack() }
    }

    func webGoForward() { activeWebView.goForward() }
    func webReload() { activeWebView.reload() }

    func webGoHome() {
        closePopup()
        if let url = homeURL { webView.load(URLRequest(url: url)) }
    }

    // MARK: - Всплывающее окно

    private func openPopup(with configuration: WKWebViewConfiguration) -> WKWebView {
        closePopup()

        let popup = WKWebView(frame: container.bounds, configuration: configuration)
        decorate(popup)
        // Нативный user agent, а не десктопный: страницы входа Apple ID
        // под macOS-Safari отдают сборку, которая в iOS WebKit рисует
        // только шапку и дальше не оживает.
        popup.customUserAgent = nil
        popup.uiDelegate = self
        popup.navigationDelegate = self

        pin(popup, into: container)
        container.bringSubviewToFront(popup)

        popupView = popup
        popupOpen = true
        applyGeometry()
        return popup
    }

    func closePopup() {
        popupView?.removeFromSuperview()
        popupView = nil
        popupOpen = false
    }

    // MARK: - Веб: пульт

    private func run(_ javaScript: String) {
        activeWebView.evaluateJavaScript(javaScript, completionHandler: nil)
    }

    func pointerMove(dx: CGFloat, dy: CGFloat) {
        run("window.__gp && window.__gp.move(\(Int(dx)), \(Int(dy)));")
    }

    func pointerTap() { run("window.__gp && window.__gp.tap();") }
    func pointerCenter() { run("window.__gp && window.__gp.center();") }

    func pointerScroll(dx: CGFloat, dy: CGFloat) {
        run("window.__gp && window.__gp.scroll(\(Int(dx)), \(Int(dy)));")
    }

    func showPointer(_ on: Bool) {
        run("window.__gp && window.__gp.showCursor(\(on ? "true" : "false"));")
    }

    func toggleExpand() { run("window.__gp && window.__gp.expand();") }

    func typeIntoPage(_ text: String) {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
        run("window.__gp && window.__gp.type('\(escaped)');")
    }

    func pressKey(_ key: String) {
        run("window.__gp && window.__gp.key('\(key)');")
    }

    func webPlay()  { run("window.__gp && window.__gp.video('play');") }
    func webPause() { run("window.__gp && window.__gp.video('pause');") }
    func webToggle() { run("window.__gp && window.__gp.video('toggle');") }
    func webSeek(by delta: Double) { run("window.__gp && window.__gp.video('seek', \(delta));") }

    /// Тёмная тема для сайтов, у которых её нет.
    func applyDarkMode(to view: WKWebView? = nil) {
        let target = view ?? activeWebView
        guard target !== popupView, kodikToken == nil else { return }
        let on = Settings.shared.webDarkMode
        target.evaluateJavaScript(
            "window.__gp && window.__gp.dark(\(on ? "true" : "false"));",
            completionHandler: nil
        )
    }

    func refreshDarkMode() {
        applyDarkMode(to: webView)
    }
}

// MARK: - Сообщения плеера Kodik

extension StageHost: WKScriptMessageHandler {

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let token = kodikToken, body["token"] as? String == token,
              let key = body["key"] as? String
        else { return }
        PlayerEngine.shared.handleKodik(key, value: body["value"] as? Double)
    }
}

// MARK: - Новые окна

extension StageHost: WKUIDelegate {

    /// Вход через Apple ID и подобные формы открываются через `window.open`.
    /// Если не создать настоящее второе окно, `window.open()` вернёт null,
    /// страница напишет в пустоту — и пользователь увидит белый лист.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Поверх серии чужие окна не открываем: на очках их нечем закрыть.
        guard kodikToken == nil else { return nil }
        let popup = openPopup(with: configuration)

        // about:blank грузить нельзя. Формы входа сплошь и рядом открывают
        // пустое окно и вписывают содержимое сами; своей загрузкой мы
        // затирали то, что они туда пишут — отсюда чёрный экран под шапкой.
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           url.scheme != nil,
           url.absoluteString != "about:blank" {
            popup.load(URLRequest(url: url))
        }
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popupView { closePopup() }
    }
}

// MARK: - Навигация

extension StageHost: WKNavigationDelegate {

    /// Сайты вроде ВКонтакте уводят на `vk://…`, и iOS послушно открывает
    /// нативное приложение, выкидывая нас с очков. Пропускаем только веб-схемы.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        // Страницу с серией никто не должен увести на другой адрес.
        if kodikToken != nil, navigationAction.targetFrame?.isMainFrame == true, url != KodikPage.base {
            decisionHandler(.cancel)
            return
        }

        let scheme = (url.scheme ?? "").lowercased()
        let webSchemes: Set<String> = ["http", "https", "about", "data", "blob", "file"]

        if webSchemes.contains(scheme) {
            decisionHandler(.allow)
        } else {
            NSLog("GlassPlayer: заблокирован переход в приложение — \(scheme)://…")
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        noteAddress(of: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyDarkMode(to: webView)
        noteAddress(of: webView)
    }

    private func noteAddress(of view: WKWebView) {
        guard view === activeWebView else { return }
        currentAddress = kodikToken == nil ? (view.url?.absoluteString ?? "") : ""
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        report(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error, in: webView)
    }

    /// Вместо чёрного прямоугольника показываем, что именно не загрузилось:
    /// на экране очков иначе не отличить сломавшийся сайт от сломавшегося нас.
    private func report(_ error: Error, in view: WKWebView) {
        let ns = error as NSError
        // -999: навигацию отменили мы сами или сама страница. Это не сбой.
        guard ns.code != NSURLErrorCancelled else { return }

        let address = (ns.userInfo[NSURLErrorFailingURLStringErrorKey] as? String)
            ?? view.url?.absoluteString
            ?? "—"

        let html = "<!DOCTYPE html><html><head><meta name=\"viewport\" "
            + "content=\"width=device-width,initial-scale=1\"></head>"
            + "<body style=\"margin:0;background:#000;color:#fff;"
            + "font:16px -apple-system,sans-serif;display:flex;height:100vh;"
            + "align-items:center;justify-content:center;text-align:center\">"
            + "<div style=\"max-width:36em;padding:2em\">"
            + "<div style=\"font-size:34px;color:#FF9F0A;margin-bottom:.6em\">"
            + "Страница не загрузилась</div>"
            + "<div style=\"opacity:.75;line-height:1.5\">"
            + escaped(ns.localizedDescription) + "</div>"
            + "<div style=\"opacity:.4;margin-top:1.4em;font-size:13px;word-break:break-all\">"
            + escaped(address) + "</div></div></body></html>"

        view.loadHTMLString(html, baseURL: nil)
    }

    private func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
