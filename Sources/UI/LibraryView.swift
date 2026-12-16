import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @EnvironmentObject private var store: MediaStore
    @State private var importing = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                if store.files.isEmpty {
                    emptyState
                } else {
                    fileList
                }
            }
            .navigationTitle("Файлы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { importing = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: [.movie, .video, .audio, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    for url in urls { _ = store.importFile(from: url) }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.stack")
                .font(.system(size: 34, weight: .ultraLight))
                .foregroundStyle(Theme.textTertiary)

            Text("Пусто")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.textSecondary)

            Text("Добавь видео кнопкой «+»\nили скинь файлы через «Файлы»")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
        }
        .padding(32)
    }

    private var fileList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(store.files, id: \.self) { url in
                    Button {
                        engine.load(url: url, title: url.deletingPathExtension().lastPathComponent)
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 16, weight: .light))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 22)

                            Text(url.deletingPathExtension().lastPathComponent)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Text(url.pathExtension.uppercased())
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.5)
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 15)
                        .card(cornerRadius: Theme.cornerSmall)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            store.deleteFile(at: url)
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .refreshable { store.reloadFiles() }
    }
}
