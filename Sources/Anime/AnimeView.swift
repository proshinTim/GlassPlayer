import SwiftUI

/// Каталог аниме: сезон, популярное, своё — и поиск по всему.
struct AnimeView: View {

    private enum Section: Hashable { case season, popular, mine }

    private enum LoadState {
        case loading
        case ready([AnimeCard])
        case failed(String)
    }

    /// Всё, от чего зависит содержимое сетки. Меняется — грузим заново.
    private struct Request: Hashable {
        var section: Section
        var year: Int
        var quarter: Int
        var search: String
        var attempt: Int
    }

    @ObservedObject private var library = AnimeLibrary.shared
    @ObservedObject private var account = AniNetAccount.shared

    @State private var request: Request
    @State private var typed = ""
    @State private var state: LoadState = .loading
    /// Для чего загружено то, что на экране: возврат из тайтла не должен перезагружать сетку.
    @State private var loadedFor: Request?

    private let columns = [GridItem(.adaptive(minimum: 100, maximum: 150), spacing: 12, alignment: .top)]

    init() {
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        _request = State(initialValue: Request(
            section: .season,
            year: now.year ?? 2026,
            quarter: ((now.month ?? 1) - 1) / 3 + 1,
            search: "",
            attempt: 0
        ))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    searchField

                    if request.search.isEmpty {
                        Picker("", selection: $request.section) {
                            Text("Сезон").tag(Section.season)
                            Text("Популярное").tag(Section.popular)
                            Text("Моё").tag(Section.mine)
                        }
                        .pickerStyle(.segmented)

                        if request.section == .season { seasonSwitcher }
                    }

                    if request.search.isEmpty && request.section == .mine {
                        mine
                    } else {
                        catalogue
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Аниме")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: AnimeCard.self) { AnimeDetailView(card: $0) }
            .task(id: request) { await load() }
        }
    }

    // MARK: - Верх

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textTertiary)

            TextField("", text: $typed, prompt: Text("Название").foregroundColor(Theme.textTertiary))
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    request.search = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                }

            if !typed.isEmpty {
                Button {
                    typed = ""
                    request.search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .card(cornerRadius: Theme.cornerSmall)
    }

    private var seasonSwitcher: some View {
        HStack {
            seasonButton("chevron.left", step: -1)
            Spacer()
            Text("\(["Зима", "Весна", "Лето", "Осень"][request.quarter - 1]) \(String(request.year))")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            seasonButton("chevron.right", step: 1)
        }
    }

    private func seasonButton(_ icon: String, step: Int) -> some View {
        Button {
            let total = request.year * 4 + request.quarter - 1 + step
            request.year = total / 4
            request.quarter = total % 4 + 1
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Содержимое

    @ViewBuilder
    private var catalogue: some View {
        switch state {
        case .loading:
            ProgressView().tint(Theme.accent).padding(.top, 60)
        case .failed(let message):
            VStack(spacing: 14) {
                note(message)
                Button("Повторить") { request.attempt += 1 }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
            }
        case .ready(let cards):
            if cards.isEmpty { note("Ничего не найдено") } else { grid(cards) }
        }
    }

    @ViewBuilder
    private var mine: some View {
        if library.history.isEmpty && library.favourites.isEmpty
            && account.planned.isEmpty && account.completed.isEmpty {
            note(account.refreshing
                 ? "Загружаю списки AniNet…"
                 : "Здесь появится то, что ты смотришь\nи отмечаешь звёздочкой.\nСписки AniNet — после входа в «Настройках»")
        }
        if !library.history.isEmpty {
            SectionLabel("Продолжить")
            VStack(spacing: 8) {
                ForEach(library.history) { historyRow($0) }
            }
        }
        if !library.favourites.isEmpty {
            SectionLabel("Избранное")
            grid(library.favourites)
        }
        if !account.planned.isEmpty {
            SectionLabel("В планах · AniNet")
            grid(account.planned)
        }
        if !account.completed.isEmpty {
            SectionLabel("Просмотрено · AniNet")
            grid(account.completed)
        }
    }

    private func historyRow(_ record: WatchRecord) -> some View {
        NavigationLink(value: record.card) {
            HStack(spacing: 13) {
                PosterView(card: record.card, cornerRadius: 6).frame(width: 40)

                VStack(alignment: .leading, spacing: 4) {
                    Text(record.card.title)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text("\(record.episodeTitle) · \(RemoteView.timeString(record.position))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .card(cornerRadius: Theme.cornerSmall)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                library.removeFromHistory(record)
            } label: {
                Label("Убрать", systemImage: "trash")
            }
        }
    }

    private func grid(_ cards: [AnimeCard]) -> some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(cards) { card in
                NavigationLink(value: card) {
                    VStack(alignment: .leading, spacing: 6) {
                        PosterView(card: card)
                        Text(card.title)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .frame(maxWidth: .infinity)
            .padding(.top, 50)
    }

    // MARK: - Загрузка

    private func load() async {
        let wanted = request
        if wanted.search.isEmpty && wanted.section == .mine {
            await account.refresh()
            return
        }
        if loadedFor == wanted { return }

        state = .loading
        do {
            let cards: [AnimeCard]
            if !wanted.search.isEmpty {
                cards = try await AnimeAPI.search(wanted.search)
            } else if wanted.section == .popular {
                cards = try await AnimeAPI.popular()
            } else {
                cards = try await AnimeAPI.season(year: wanted.year, quarter: wanted.quarter)
            }
            guard !Task.isCancelled else { return }
            // Повторный номер в ответе сломал бы сетку.
            var seen = Set<Int>()
            state = .ready(cards.filter { seen.insert($0.animeId).inserted })
            loadedFor = wanted
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed("Каталог не загрузился\n\(error.localizedDescription)")
        }
    }
}
