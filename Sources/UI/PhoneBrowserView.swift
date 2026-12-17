import SwiftUI
import WebKit

/// Обычный браузер на самом телефоне: пальцем, без тачпада и без очков.
///
/// Нужен редко — главным образом чтобы спокойно войти в аккаунты. Весь смысл
/// в том, что склад куки у WKWebView общий на всё приложение: вход, сделанный
/// здесь, действует и на сцене, то есть на очках.
final class PhoneBrowserModel: NSObject, ObservableObject {

    @Published var address = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var loading = false
    @Published var popup: WKWebView?

    let webView: WKWebView

    init(start: URL?) {
        let configuration = WKWebViewConfiguration()
        // Тот самый общий склад куки — ради него всё и затевалось.
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        configuration.allowsInlineMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true

        webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()
        prepare(webView)

        if let start {
            webView.load(URLRequest(url: start))
        }
    }

    /// Окно, с которым пользователь имеет дело прямо сейчас.
    var current: WKWebView { popup ?? webView }

    private func prepare(_ view: WKWebView) {
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        // User agent не трогаем. Нативный даёт сайтам привычную мобильную
        // вёрстку и включает автозаполнение паролей из связки ключей.
    }

    func load(_ url: URL) { webView.load(URLRequest(url: url)) }
    func goBack() { current.goBack() }
    func goForward() { current.goForward() }
    func reload() { current.reload() }
    func closePopup() { popup = nil }

    fileprivate func sync() {
        canGoBack = current.canGoBack
        canGoForward = current.canGoForward
        address = current.url?.absoluteString ?? ""
    }
}

extension PhoneBrowserModel: WKNavigationDelegate {

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = (url.scheme ?? "").lowercased()
        let web: Set<String> = ["http", "https", "about", "data", "blob", "file"]
        // В нативное приложение ВК не уходим: вход должен остаться здесь,
        // иначе куки лягут мимо нашего хранилища и на очках не появятся.
        decisionHandler(web.contains(scheme) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        sync()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        sync()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        sync()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false
        sync()
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        loading = false
        sync()
    }
}

extension PhoneBrowserModel: WKUIDelegate {

    /// Настоящее второе окно — ровно по той же причине, что и на сцене:
    /// без него window.open() вернёт null и форма входа останется пустой.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let view = WKWebView(frame: .zero, configuration: configuration)
        prepare(view)
        popup = view

        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           url.scheme != nil,
           url.absoluteString != "about:blank" {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popup { popup = nil }
    }
}

// MARK: - Экран

struct PhoneBrowserView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @StateObject private var model: PhoneBrowserModel
    @State private var typed: String

    init(start: URL?) {
        _model = StateObject(wrappedValue: PhoneBrowserModel(start: start))
        _typed = State(initialValue: start?.absoluteString ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                addressBar

                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 1)

                ZStack {
                    Color.white
                    WebViewHolder(view: model.webView)
                    if let popup = model.popup {
                        WebViewHolder(view: popup)
                    }
                }
                .onChange(of: model.address) { newValue in
                    typed = newValue
                }

                bottomBar
            }
            .background(Theme.background)
            .navigationTitle(model.popup == nil ? "Браузер" : "Окно входа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if model.popup != nil {
                        Button("Окно") { model.closePopup() }
                            .foregroundStyle(Theme.accent)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var addressBar: some View {
        HStack(spacing: 10) {
            Image(systemName: model.loading ? "arrow.triangle.2.circlepath" : "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textTertiary)

            TextField(
                "",
                text: $typed,
                prompt: Text("Адрес или поиск").foregroundColor(Theme.textTertiary)
            )
            .font(.system(size: 14))
            .foregroundStyle(Theme.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .onSubmit(go)

            if !typed.isEmpty {
                Button {
                    typed = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Theme.surface)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            barButton("chevron.left", enabled: model.canGoBack) { model.goBack() }
            barButton("chevron.right", enabled: model.canGoForward) { model.goForward() }
            barButton("arrow.clockwise", enabled: true) { model.reload() }
            barButton("eyeglasses", enabled: !model.address.isEmpty) { sendToStage() }
        }
        .padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func barButton(
        _ systemName: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .light))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Theme.textPrimary : Theme.textTertiary)
        .disabled(!enabled)
    }

    private func go() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let url = WebAppsView.resolve(text) else { return }
        model.load(url)
    }

    /// Отправить открытую страницу на очки. Сессия уже общая, так что
    /// страница там откроется уже залогиненной.
    private func sendToStage() {
        guard let url = URL(string: model.address) else { return }
        engine.openWeb(url, title: url.host ?? "Веб", desktop: true)
        dismiss()
    }
}

private struct WebViewHolder: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
