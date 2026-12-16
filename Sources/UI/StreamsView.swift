import SwiftUI

/// Прямые ссылки на поток: .mp4, .m3u8, IPTV и прочее, что AVPlayer умеет сам.
struct StreamsView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @EnvironmentObject private var store: MediaStore

    @State private var newTitle = ""
    @State private var newURL = ""
    @FocusState private var urlFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 22) {
                        composer

                        if !store.streams.isEmpty {
                            VStack(spacing: 8) {
                                SectionLabel("Сохранённые")
                                    .padding(.horizontal, 2)
                                    .padding(.bottom, 2)

                                ForEach(store.streams) { item in
                                    row(item)
                                }
                            }
                        }

                        Text("AVPlayer играет MP4, MOV и HLS. MKV и AVI не откроются — такие файлы нужно перекодировать заранее.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .padding(.horizontal, 12)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Ссылки")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Добавление

    private var composer: some View {
        VStack(spacing: 0) {
            field("Название", text: $newTitle, isURL: false)

            Divider().overlay(Theme.hairline)

            field("https://… .m3u8", text: $newURL, isURL: true)
                .focused($urlFocused)

            Divider().overlay(Theme.hairline)

            Button(action: add) {
                Text("Добавить")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(canAdd ? Theme.accent : Theme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
        }
        .card()
    }

    private func field(_ placeholder: String, text: Binding<String>, isURL: Bool) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundColor(Theme.textTertiary))
            .font(.system(size: 14))
            .foregroundStyle(Theme.textPrimary)
            .textInputAutocapitalization(isURL ? .never : .sentences)
            .autocorrectionDisabled(isURL)
            .keyboardType(isURL ? .URL : .default)
            .padding(.horizontal, 15)
            .padding(.vertical, 15)
    }

    private func row(_ item: LinkItem) -> some View {
        Button {
            if let url = item.url {
                engine.load(url: url, title: item.title)
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "dot.radiowaves.up.forward")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title.isEmpty ? item.urlString : item.title)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Text(item.urlString)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .card(cornerRadius: Theme.cornerSmall)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                store.streams.removeAll { $0.id == item.id }
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        }
    }

    private var canAdd: Bool {
        !newURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func add() {
        let url = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        store.streams.append(LinkItem(title: title.isEmpty ? url : title, urlString: url))
        newTitle = ""
        newURL = ""
        urlFocused = false
    }
}
