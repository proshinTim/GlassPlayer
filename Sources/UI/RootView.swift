import SwiftUI

struct RootView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @State private var selection = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $selection) {
                RemoteView()
                    .tabItem { Label("Пульт", systemImage: "play.rectangle.on.rectangle") }
                    .tag(0)

                LibraryView()
                    .tabItem { Label("Файлы", systemImage: "folder") }
                    .tag(1)

                StreamsView()
                    .tabItem { Label("Ссылки", systemImage: "link") }
                    .tag(2)

                WebAppsView()
                    .tabItem { Label("Сайты", systemImage: "square.grid.2x2") }
                    .tag(3)
            }
            .tint(.orange)

            if engine.dimmed {
                DimOverlay()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.2), value: engine.dimmed)
    }
}

/// Полностью чёрный слой поверх всего: на OLED это и есть «выключенный» экран.
/// Приложение при этом остаётся активным, поэтому очки продолжают показывать видео.
private struct DimOverlay: View {

    @EnvironmentObject private var engine: PlayerEngine
    @State private var hintVisible = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if hintVisible {
                VStack(spacing: 8) {
                    Text("Экран погашен")
                        .font(.footnote.weight(.semibold))
                    Text("Двойное касание — вернуть яркость")
                        .font(.caption2)
                }
                .foregroundStyle(Color.white.opacity(0.22))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            engine.setDimmed(false)
        }
        .onAppear {
            hintVisible = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                withAnimation(.easeOut(duration: 1.2)) { hintVisible = false }
            }
        }
    }
}
