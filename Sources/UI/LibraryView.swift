import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @EnvironmentObject private var store: MediaStore
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Group {
                if store.files.isEmpty {
                    empty
                } else {
                    list
                }
            }
            .background(Color.black)
            .navigationTitle("Файлы")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        importing = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: [.movie, .video, .audio, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    for url in urls { _ = store.importFile(from: url) }
                case .failure(let error):
                    NSLog("GlassPlayer: импорт отменён — \(error)")
                }
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.secondary)
            Text("Пока пусто")
                .font(.headline)
            Text("Добавь видео кнопкой «+» или скинь файлы\nв папку GlassPlayer через приложение «Файлы».")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List {
            ForEach(store.files, id: \.self) { url in
                Button {
                    engine.load(url: url, title: url.deletingPathExtension().lastPathComponent)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "film")
                            .foregroundStyle(.orange)
                        Text(url.lastPathComponent)
                            .lineLimit(2)
                        Spacer()
                    }
                }
                .swipeActions {
                    Button(role: .destructive) {
                        store.deleteFile(at: url)
                    } label: {
                        Label("Удалить", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable { store.reloadFiles() }
    }
}
