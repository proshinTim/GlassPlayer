import SwiftUI

struct RootView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @State private var selection = 0

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            TabView(selection: $selection) {
                RemoteView()
                    .tabItem { Label("Пульт", systemImage: "play.circle") }
                    .tag(0)

                LibraryView()
                    .tabItem { Label("Файлы", systemImage: "square.stack") }
                    .tag(1)

                StreamsView()
                    .tabItem { Label("Ссылки", systemImage: "link") }
                    .tag(2)

                WebAppsView()
                    .tabItem { Label("Сайты", systemImage: "square.grid.2x2") }
                    .tag(3)

                SettingsView()
                    .tabItem { Label("Настройки", systemImage: "slider.horizontal.3") }
                    .tag(4)
            }

            if engine.dimmed {
                DimOverlay()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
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
