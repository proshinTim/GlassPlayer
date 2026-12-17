import SwiftUI

/// Экран «Домой» для сайтов: плитки, как иконки приложений.
/// Тап открывает сайт на сцене — то есть на очках, если они подключены.
struct WebAppsView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @EnvironmentObject private var store: MediaStore
    @ObservedObject private var stage = StageHost.shared

    @State private var address = ""
    @State private var editing: WebApp?
    @State private var creating = false
    @State private var reordering = false
    @State private var phoneTarget: BrowseTarget?

    private let columns = [GridItem(.adaptive(minimum: 78, maximum: 110), spacing: 14)]

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        addressBar
                        if !stage.currentAddress.isEmpty { currentPageRow }
                        grid
                        footnote
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 96)
                }

                controlBar
            }
            .navigationTitle("Приложения")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        reordering = true
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .disabled(store.webApps.count < 2)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        creating = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $creating) {
                WebAppEditor(draft: WebApp(title: "", urlString: "", tintHex: randomTint())) { saved in
                    store.webApps.append(saved)
                }
            }
            .sheet(item: $editing) { app in
                WebAppEditor(draft: app) { saved in
                    if let index = store.webApps.firstIndex(where: { $0.id == saved.id }) {
                        store.webApps[index] = saved
                    }
                }
            }
            .fullScreenCover(item: $phoneTarget) { target in
                PhoneBrowserView(start: target.url)
            }
            .sheet(isPresented: $reordering) {
                WebAppReorderView()
                    .environmentObject(store)
            }
        }
    }

    // MARK: - Адрес

    private var addressBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textTertiary)

            TextField(
                "",
                text: $address,
                prompt: Text("Адрес или поиск").foregroundColor(Theme.textTertiary)
            )
            .font(.system(size: 14))
            .foregroundStyle(Theme.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .onSubmit(openTyped)

            if !address.isEmpty {
                Button(action: openTyped) {
                    Image(systemName: "arrow.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .card(cornerRadius: Theme.cornerSmall)
    }

    // MARK: - Сетка плиток

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(store.webApps) { app in
                Button {
                    open(app)
                } label: {
                    VStack(spacing: 6) {
                        SiteIconView(app: app)
                        Text(app.title.isEmpty ? (app.host ?? "сайт") : app.title)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        phoneTarget = BrowseTarget(url: app.url)
                    } label: {
                        Label("Открыть на телефоне", systemImage: "iphone")
                    }
                    Button {
                        editing = app
                    } label: {
                        Label("Изменить", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        store.webApps.removeAll { $0.id == app.id }
                    } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                }
            }

            Button {
                creating = true
            } label: {
                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(0.14),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                            )
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .frame(width: 64, height: 64)

                    Text("Добавить")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
        }
    }

    private var footnote: some View {
        Text(engine.externalConnected
             ? "Сайт откроется на очках"
             : "Подключи очки — страница переедет на них")
            .font(.system(size: 11))
            .foregroundStyle(Theme.textTertiary)
            .multilineTextAlignment(.center)
            .padding(.top, 2)
    }

    // MARK: - Нижняя панель

    private var controlBar: some View {
        HStack(spacing: 0) {
            barButton("chevron.left") { StageHost.shared.webGoBack() }
            barButton("gobackward.10") { StageHost.shared.webSeek(by: -10) }
            barButton("playpause.fill") { StageHost.shared.webToggle() }
            barButton("goforward.10") { StageHost.shared.webSeek(by: 10) }
            barButton("moon.fill") { engine.setDimmed(true) }
        }
        .padding(.vertical, 13)
        .background(Theme.surfaceRaised, in: Capsule())
        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
        .opacity(engine.mode == .web ? 1 : 0.35)
    }

    private func barButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .light))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.textPrimary)
    }

    // MARK: - Действия

    private func open(_ app: WebApp) {
        guard let url = app.url else { return }
        engine.openWeb(url, title: app.title.isEmpty ? (app.host ?? "Веб") : app.title, desktop: app.desktopMode)
    }

    private func openTyped() {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, let url = WebAppsView.resolve(typed) else { return }
        // Тв-вёрстка: на очках она читается лучше мобильной.
        engine.openWeb(url, title: url.host ?? typed, desktop: true)
        address = ""
    }

    /// Адрес или поисковый запрос — различаем по пробелу и точке:
    /// «rutube.ru» адрес, «как подключить очки» запрос.
    static func resolve(_ typed: String) -> URL? {
        if typed.contains("://") { return URL(string: typed) }

        let looksLikeHost = !typed.contains(" ")
            && typed.contains(".")
            && !typed.hasPrefix(".")
            && !typed.hasSuffix(".")

        if looksLikeHost { return URL(string: "https://" + typed) }

        var components = URLComponents(string: "https://duckduckgo.com/")
        components?.queryItems = [URLQueryItem(name: "q", value: typed)]
        return components?.url
    }

    /// Что открыто сейчас, плюс возможность закрепить это плиткой.
    private var currentPageRow: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.accent)
                .frame(width: 6, height: 6)

            Text(stage.currentAddress)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 0)

            Button(action: saveCurrentAsTile) {
                Text(alreadySaved ? "Сохранено" : "В плитки")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(alreadySaved ? Theme.textTertiary : Theme.accent)
            }
            .buttonStyle(.plain)
            .disabled(alreadySaved)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .card(cornerRadius: Theme.cornerSmall)
    }

    private var alreadySaved: Bool {
        store.webApps.contains { $0.url?.absoluteString == stage.currentAddress }
    }

    private func saveCurrentAsTile() {
        let raw = stage.currentAddress
        guard let url = URL(string: raw), let host = url.host, !alreadySaved else { return }
        var name = host
        if name.hasPrefix("www.") { name.removeFirst(4) }
        store.webApps.append(
            WebApp(title: name, urlString: raw, desktopMode: true, tintHex: randomTint())
        )
    }

    private func randomTint() -> String {
        WebApp.palette.randomElement() ?? "FF9500"
    }
}

// MARK: - Редактор плитки

private struct WebAppEditor: View {

    @State var draft: WebApp
    let onSave: (WebApp) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Сайт") {
                    TextField("Название", text: $draft.title)
                        .textInputAutocapitalization(.words)

                    TextField("адрес, например vk.com/video", text: $draft.urlString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }

                Section {
                    Toggle("Десктопная версия сайта", isOn: $draft.desktopMode)
                } footer: {
                    Text("Иногда полноразмерная версия даёт плеер получше. Если сайт сломался — выключи.")
                }

                Section("Цвет плитки") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42))], spacing: 12) {
                        ForEach(WebApp.palette, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex) ?? .orange)
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary, lineWidth: draft.tintHex == hex ? 2.5 : 0)
                                )
                                .onTapGesture { draft.tintHex = hex }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Предпросмотр") {
                    HStack(spacing: 14) {
                        SiteIconView(app: draft, side: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.title.isEmpty ? "Без названия" : draft.title)
                            Text(draft.host ?? "адрес не распознан")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Плитка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Готово") {
                        var result = draft
                        if result.title.trimmingCharacters(in: .whitespaces).isEmpty {
                            result.title = result.host ?? result.urlString
                        }
                        onSave(result)
                        dismiss()
                    }
                    .disabled(draft.url == nil)
                }
            }
        }
    }
}

// MARK: - Порядок плиток

private struct WebAppReorderView: View {

    @EnvironmentObject private var store: MediaStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.webApps) { app in
                    HStack(spacing: 12) {
                        SiteIconView(app: app, side: 34)
                        Text(app.title.isEmpty ? (app.host ?? "сайт") : app.title)
                    }
                }
                .onMove { store.moveWebApps(from: $0, to: $1) }
                .onDelete { store.webApps.remove(atOffsets: $0) }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Порядок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}

/// Куда открыть браузер на телефоне. Обёртка нужна,
/// потому что sheet(item:) требует Identifiable.
struct BrowseTarget: Identifiable {
    let id = UUID()
    let url: URL?
}
