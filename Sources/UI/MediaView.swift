import SwiftUI

/// Файлы и прямые ссылки на одной вкладке: больше пяти вкладок iPhone
/// не показывает, лишние прячет в «Ещё».
struct MediaView: View {

    @State private var section = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $section) {
                Text("Файлы").tag(0)
                Text("Ссылки").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if section == 0 { LibraryView() } else { StreamsView() }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}
