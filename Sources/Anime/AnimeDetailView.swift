import SwiftUI
import UIKit

/// Тайтл: описание, выбор озвучки, серии. Тап по серии отправляет её
/// в общий плеер, то есть сразу на очки.
struct AnimeDetailView: View {

    let card: AnimeCard

    @EnvironmentObject private var engine: PlayerEngine
    @ObservedObject private var library = AnimeLibrary.shared
    @ObservedObject private var account = AniNetAccount.shared

    @State private var details: AnimeDetails?
    @State private var episodes: [AnimeSource: [Episode]] = [:]
    @State private var source: AnimeSource?
    @State private var failure: String?
    @State private var dubFailure: String?
    @State private var attempt = 0
    @State private var expanded = false

    /// Свои озвучки — первыми, они без рекламы. Дальше Kodik, популярные выше.
    private var sources: [AnimeSource] {
        AnimeSource.native.filter { !(episodes[$0] ?? []).isEmpty } + Self.kodik(details).map(\.source)
    }

    private static func kodik(_ details: AnimeDetails?) -> [AnimeDetails.Studio] {
        (details?.kodikStudios ?? [])
            .filter { $0.source.isEmbedded && ($0.episodesCount ?? 0) > 0 }
            .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
    }

    private func count(_ source: AnimeSource) -> Int {
        episodes[source]?.count
            ?? details?.kodikStudios?.first { $0.source == source }?.episodesCount
            ?? 0
    }

    private var current: [Episode] { source.flatMap { episodes[$0] } ?? [] }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                about

                if let failure {
                    message(failure)
                    Button("Повторить") { attempt += 1 }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                } else if source == nil {
                    if details == nil {
                        ProgressView().tint(Theme.accent).padding(.top, 30)
                    } else {
                        message("Серий пока нет ни в одной озвучке")
                    }
                } else {
                    resumeButton
                    sourcePicker
                    if let dubFailure {
                        message(dubFailure)
                    } else if current.isEmpty {
                        ProgressView().tint(Theme.accent).padding(.top, 20)
                    }
                    episodeList
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(card.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { library.toggleFavourite(card) } label: {
                    Image(systemName: library.isFavourite(card) ? "star.fill" : "star")
                }
            }
        }
        .task(id: attempt) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            // Вернулись, например, из самого AniNet: там могли смотреть дальше.
            Task { await resync() }
        }
    }

    // MARK: - Описание

    private var header: some View {
        HStack(alignment: .top, spacing: 15) {
            PosterView(card: card).frame(width: 112)

            VStack(alignment: .leading, spacing: 7) {
                Text(card.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(card.name)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                Text(facts)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                if let genres = details?.genres, !genres.isEmpty {
                    Text(genres.map(\.title).joined(separator: ", "))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let year = card.year { parts.append(year) }
        if let total = card.episodes, total > 0 { parts.append("\(total) эп.") }
        if let score = details?.score ?? card.rating, score > 0 {
            parts.append(String(format: "★ %.1f", score))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var about: some View {
        if let text = details?.description, !text.isEmpty {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .lineLimit(expanded ? nil : 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { expanded.toggle() }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.top, 20)
    }

    // MARK: - Серии

    /// Недосмотренная серия — с того же места, досмотренная — следующая.
    private var resumeTarget: (index: Int, position: Double)? {
        guard let record = library.record(for: card.animeId),
              let index = current.firstIndex(where: { $0.id == record.episodeID })
        else { return nil }
        if !record.isFinished { return (index, record.position) }
        return index + 1 < current.count ? (index + 1, 0) : nil
    }

    @ViewBuilder
    private var resumeButton: some View {
        if let target = resumeTarget {
            Button { play(target.index) } label: {
                HStack(spacing: 9) {
                    Image(systemName: "play.fill").font(.system(size: 13))
                    Text(target.position > 0
                         ? "\(current[target.index].title) · \(RemoteView.timeString(target.position))"
                         : current[target.index].title)
                        .font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .card(cornerRadius: 15)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var sourcePicker: some View {
        if sources.count > 1 {
            Menu {
                Section("Без рекламы") { dubButtons(sources.filter { !$0.isEmbedded }) }
                Section("Плеер Kodik, с рекламой") { dubButtons(sources.filter(\.isEmbedded)) }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "waveform").font(.system(size: 13, weight: .light))
                    Text(sources.first { $0 == source }?.title ?? "Озвучка")
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(sources.count) озв.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
                .card(cornerRadius: Theme.cornerSmall)
            }
            .accessibilityIdentifier("dub")
        } else if let only = sources.first {
            SectionLabel(only.title)
        }
    }

    private func dubButtons(_ list: [AnimeSource]) -> some View {
        ForEach(list) { item in
            Button { choose(item) } label: {
                let text = "\(item.title) · \(count(item)) эп.\(quality(item))"
                if item == source { Label(text, systemImage: "checkmark") } else { Text(text) }
            }
        }
    }

    /// У старых тайтлов в 1080p бывает только часть серий.
    private func quality(_ item: AnimeSource) -> String {
        let list = episodes[item] ?? []
        let full = list.filter(\.isFullHD).count
        if full == 0 { return "" }
        return full == list.count ? " · 1080p" : " · 1080p: \(full)"
    }

    private func choose(_ item: AnimeSource) {
        source = item
        dubFailure = nil
        Task { await loadDub(item) }
    }

    /// Серии Kodik берём, только когда озвучку выбрали: их бывает под полсотни.
    private func loadDub(_ item: AnimeSource) async {
        guard let studio = item.studioID, (episodes[item] ?? []).isEmpty else { return }
        do {
            let remote = try await AnimeAPI.remoteEpisodes(studioId: studio, userId: account.profile?.userId)
            let list = Self.playable(remote)
            episodes[item] = list
            if list.isEmpty, source == item { dubFailure = "В этой озвучке серий нет. Выбери другую" }
        } catch {
            if source == item { dubFailure = "Серии не загрузились. Выбери озвучку ещё раз" }
        }
    }

    private static func playable(_ remote: [RemoteEpisode]) -> [Episode] {
        let regular = remote.filter(\.isRegular).sorted { ($0.number ?? 0) < ($1.number ?? 0) }
        var seen = Set<String>()
        return (regular + remote.filter { !$0.isRegular })
            .compactMap { $0.embedded(only: remote.count == 1) }
            .filter { seen.insert($0.id).inserted }
    }

    private var episodeList: some View {
        LazyVStack(spacing: 8) {
            ForEach(Array(current.enumerated()), id: \.element.id) { index, episode in
                Button { play(index) } label: { row(episode) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func row(_ episode: Episode) -> some View {
        let playing = engine.queue?.card == card
            && engine.queue?.source == source
            && engine.queue?.current.id == episode.id
        let seen = library.isWatched(episode.id, animeId: card.animeId) || account.isCompleted(card)

        return HStack(spacing: 13) {
            Image(systemName: playing ? "waveform" : (seen ? "checkmark" : "play"))
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(seen && !playing ? Theme.textTertiary : Theme.accent)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                Text(episode.title)
                    .font(.system(size: 14))
                    .foregroundStyle(seen && !playing ? Theme.textSecondary : Theme.textPrimary)
                if let subtitle = episode.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .card(cornerRadius: Theme.cornerSmall)
    }

    private func play(_ index: Int) {
        guard let source, current.indices.contains(index) else { return }
        engine.play(EpisodeQueue(card: card, source: source, episodes: current, index: index))
        AppRouter.shared.tab = .remote
    }

    // MARK: - Загрузка

    private func load() async {
        // Возврат с «Пульта» снова запускает task: серии уже есть, обновляем только место.
        guard source == nil else {
            await resync()
            return
        }
        failure = nil

        do {
            let loaded = try await AnimeAPI.details(
                id: card.animeId,
                userId: account.profile?.userId
            )

            // Озвучки грузим разом; упавшая не должна мешать остальным.
            var problem: Error?
            var found: [AnimeSource: [Episode]] = [:]
            await withTaskGroup(of: (AnimeSource, Result<[Episode], Error>).self) { group in
                for candidate in AnimeSource.native {
                    group.addTask {
                        do {
                            return (candidate, .success(try await AnimeAPI.episodes(for: loaded, card: card, source: candidate)))
                        } catch {
                            return (candidate, .failure(error))
                        }
                    }
                }
                for await (candidate, result) in group {
                    switch result {
                    case .success(let list): found[candidate] = list
                    case .failure(let error): problem = error
                    }
                }
            }
            guard !Task.isCancelled else { return }

            details = loaded
            found = await synced(found, with: loaded)
            guard !Task.isCancelled else { return }
            episodes = found
            let studios = Self.kodik(loaded)
            let record = library.record(for: card.animeId)
            // Своя AniLibria без рекламы и чётче, чем она же в Kodik.
            let better = studios.contains { $0.source == record?.source && $0.source.isAniLibria }
                && (found[.anilibria] ?? []).contains { $0.id == record?.episodeID }
            let remembered = better ? .anilibria : record?.source
            // Считаем от found, а не от @State: запись в него видна не сразу.
            let available = AnimeSource.native.filter { !(found[$0] ?? []).isEmpty }
            // Порядок: AniLibria, она же в Kodik, другая своя, популярная из Kodik.
            // Сильно неполные пропускаем: под именем тайтла бывает один фильм-пересказ.
            let all = available + studios.map(\.source)
            let size: (AnimeSource) -> Int = { item in
                found[item]?.count ?? studios.first { $0.source == item }?.episodesCount ?? 0
            }
            let widest = all.map(size).max() ?? 0
            let full = all.filter { size($0) * 2 >= widest }
            let chosen = all.first { $0 == remembered } ?? full.first(where: \.isAniLibria) ?? full.first
            source = chosen
            if let chosen { await loadDub(chosen) }
            if chosen == nil, let problem {
                failure = "Серии не загрузились\n\(problem.localizedDescription)"
            }
        } catch {
            guard !Task.isCancelled else { return }
            failure = "Не загрузилось\n\(error.localizedDescription)"
        }
    }

    /// Подтягивает из AniNet минуты, галочки и номера серий для отправки.
    /// Не вышло — не беда: смотреть можно и без синхронизации.
    private func synced(
        _ local: [AnimeSource: [Episode]], with details: AnimeDetails
    ) async -> [AnimeSource: [Episode]] {
        guard let userId = account.profile?.userId else { return local }

        let studios = details.kodikStudios ?? []
        // Свои озвучки и те из Kodik, что уже открывали.
        var wanted = studios.filter { !$0.source.isEmbedded || local[$0.source] != nil }
        // И та, в которой смотрели последний раз: место могло остаться в ней.
        if let last = details.continueEpisode?.studioId,
           !wanted.contains(where: { $0.id == last }),
           let other = studios.first(where: { $0.id == last }) {
            wanted.append(other)
        }

        var answers: [(source: AnimeSource, episodes: [RemoteEpisode])] = []
        await withTaskGroup(of: (AnimeSource, [RemoteEpisode]).self) { group in
            for studio in wanted {
                group.addTask {
                    let list = try? await AnimeAPI.remoteEpisodes(studioId: studio.id, userId: userId)
                    return (studio.source, list ?? [])
                }
            }
            for await answer in group { answers.append((answer.0, answer.1)) }
        }

        var result = local
        var latest: WatchRecord?
        var seen: [String] = []
        for (source, remote) in answers {
            if source.isEmbedded {
                let list = Self.playable(remote)
                if !list.isEmpty { result[source] = list }
            } else {
                attach(remote, to: &result[source])
            }

            for episode in remote where episode.isRegular || remote.count == 1 {
                guard let record = episode.record(card: card, source: source) else { continue }
                if record.isFinished { seen.append(record.episodeID) }
                if (record.updated ?? .distantPast) > (latest?.updated ?? .distantPast) { latest = record }
            }
        }
        library.markWatched(seen, animeId: card.animeId)
        if let latest { account.merge([latest]) }
        return result
    }

    private func resync() async {
        guard let details, source != nil else { return }
        let fresh = await synced(episodes, with: details)
        if !Task.isCancelled { episodes = fresh }
    }

    private func attach(_ remote: [RemoteEpisode], to episodes: inout [Episode]?) {
        guard var list = episodes, !list.isEmpty else { return }
        if list.count == 1 && remote.count == 1 {
            // Фильм: номера у источников могут не совпасть, но серия всё равно одна.
            list[0].remoteID = remote[0].id
        } else {
            var ids: [String: Int] = [:]
            for episode in remote where episode.isRegular {
                if let key = episode.key { ids[key] = episode.id }
            }
            for index in list.indices { list[index].remoteID = ids[list[index].id] }
        }
        episodes = list
    }
}
