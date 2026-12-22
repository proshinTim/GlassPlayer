import SwiftUI

struct RootView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            TabView(selection: $router.tab) {
                RemoteView()
                    .tabItem { Label("Пульт", systemImage: "play.circle") }
                    .tag(AppTab.remote)

                AnimeView()
                    .tabItem { Label("Аниме", systemImage: "sparkles.tv") }
                    .tag(AppTab.anime)

                MediaView()
                    .tabItem { Label("Медиа", systemImage: "square.stack") }
                    .tag(AppTab.media)

                WebAppsView()
                    .tabItem { Label("Сайты", systemImage: "square.grid.2x2") }
                    .tag(AppTab.sites)

                SettingsView()
                    .tabItem { Label("Настройки", systemImage: "slider.horizontal.3") }
                    .tag(AppTab.settings)
            }

            if engine.dimmed {
                DimOverlay()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        // Часы и полоска «Домой» на погашенном экране тоже светятся.
        .statusBarHidden(engine.dimmed)
        .persistentSystemOverlays(engine.dimmed ? .hidden : .automatic)
        .animation(.easeInOut(duration: 0.25), value: engine.dimmed)
    }
}

/// Абсолютно чёрный слой поверх всего. На OLED это и есть выключенный экран,
/// но приложение остаётся активным — значит, видео на очках не прерывается.
private struct DimOverlay: View {

    @EnvironmentObject private var engine: PlayerEngine
    @State private var hintOpacity: Double = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Text("Двойное касание")
                .font(.system(size: 12, weight: .medium))
                .tracking(0.5)
                .foregroundStyle(Color.white.opacity(0.16))
                .opacity(hintOpacity)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            engine.setDimmed(false)
        }
        .onAppear {
            hintOpacity = 1
            withAnimation(.easeOut(duration: 2.5).delay(3)) { hintOpacity = 0 }
        }
    }
}
