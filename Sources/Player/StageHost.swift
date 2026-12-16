import AVFoundation
import UIKit
import WebKit

/// Вид, чей backing layer — сразу AVPlayerLayer.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// «Сцена» — единственный контейнер с картинкой (видео или веб-страница),
/// который переезжает между окном телефона и окном очков.
/// Переезд не пересоздаёт ни плеер, ни WKWebView, поэтому воспроизведение не рвётся.
final class StageHost: NSObject {

    static let shared = StageHost()

    let container = UIView()
    let videoView = PlayerLayerView()
    let webView: WKWebView

    /// Куда вернуть сцену, когда очки отключат.
    private weak var fallbackParent: UIView?

    private override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()

        container.backgroundColor = .black
        container.clipsToBounds = true

        videoView.backgroundColor = .black
        videoView.playerLayer.player = PlayerEngine.shared.player
        videoView.playerLayer.videoGravity = .resizeAspect

        webView.backgroundColor = .black
        webView.isOpaque = false
        webView.scrollView.backgroundColor = .black
        webView.allowsBackForwardNavigationGestures = true

        pin(videoView, into: container)
        pin(webView, into: container)
        show(.idle)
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

    // MARK: - Что показываем

    func show(_ mode: StageMode) {
        videoView.isHidden = (mode != .video)
        webView.isHidden = (mode != .web)
    }

    // MARK: - Переезд между окнами

    /// Прикрепить сцену к окну очков.
    func attach(to parent: UIView) {
        guard container.superview !== parent else { return }
        container.removeFromSuperview()
        pin(container, into: parent)
    }

    /// Запомнить вид на телефоне, куда вернуться после отключения очков.
    func registerFallback(_ parent: UIView) {
        fallbackParent = parent
        if container.superview == nil || !PlayerEngine.shared.externalConnected {
            attach(to: parent)
        }
    }

    /// Очки отключили — вернуть картинку на телефон.
    func detach() {
        container.removeFromSuperview()
        if let fallback = fallbackParent {
            pin(container, into: fallback)
        }
    }

    // MARK: - Веб

    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    func loadWeb(_ url: URL, desktop: Bool = false) {
        webView.customUserAgent = desktop ? StageHost.desktopUserAgent : nil
        webView.load(URLRequest(url: url))
    }

    func webGoBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func webReload() {
        webView.reload()
    }

    private func runOnVideos(_ body: String) {
        let script = "(function(){var vs=document.querySelectorAll('video');for(var i=0;i<vs.length;i++){try{\(body)}catch(e){}}return vs.length;})();"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    func webPlay()  { runOnVideos("vs[i].play();") }
    func webPause() { runOnVideos("vs[i].pause();") }

    func webToggle() {
        let script = """
        (function(){
          var vs = document.querySelectorAll('video');
          for (var i = 0; i < vs.length; i++) {
            try { vs[i].paused ? vs[i].play() : vs[i].pause(); } catch (e) {}
          }
          return vs.length;
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    func webSeek(by delta: Double) {
        runOnVideos("vs[i].currentTime = vs[i].currentTime + (\(delta));")
    }
}
