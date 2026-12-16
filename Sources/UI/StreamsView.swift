import SwiftUI

/// Прямые ссылки на поток: .mp4, .m3u8, IPTV и прочее, что AVPlayer умеет сам.
struct StreamsView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @EnvironmentObject private var store: MediaStore

    @State private var newTitle = ""
    @State private var newURL = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Добавить ссылку") {
                    TextField("Название", text: $newTitle)
                        .textInputAutocapitalization(.sentences)

                    TextField("https://… .m3u8 или .mp4", text: $newURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    Button("Сохранить") {
                        add()
                    }
                    .disabled(newURL.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if !store.streams.isEmpty {
                    Section("Сохранённое") {
                        ForEach(store.streams) { item in
                            Button {
                                if let url = item.url {
                                    engine.load(url: url, title: item.title)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title.isEmpty ? item.urlString : item.title)
                                        .lineLimit(1)
                                    Text(item.urlString)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .onDelete { store.streams.remove(atOffsets: $0) }
                    }
                }

                Section {
                    Text("AVPlayer надёжно играет MP4, MOV и HLS (.m3u8). MKV и AVI он не открывает — такие файлы придётся перекодировать заранее.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Ссылки")
        }
    }

    private func add() {
        let url = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        store.streams.append(LinkItem(title: title.isEmpty ? url : title, urlString: url))
        newTitle = ""
        newURL = ""
    }
}
