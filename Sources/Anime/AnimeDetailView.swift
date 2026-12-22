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
    @State private var attempt = 0
    @State private var expanded = false

    private var sources: [AnimeSource] {
        AnimeSource.allCases.filter { !(episodes[$0] ?? []).isEmpty }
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
            Picker("", selection: $source) {
                ForEach(sources) { Text($0.title).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
        } else if let only = sources.first {
            SectionLabel(only.title)
        }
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
                for candidate in AnimeSource.allCases {
                    group.addTask {
                        do {
                            return (candidate, .success(try await AnimeAPI.episodes(for: loaded, source: candidate)))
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
            let remembered = library.record(for: card.animeId)?.source
            // Считаем от found, а не от @State: запись в него видна не сразу.
            let available = AnimeSource.allCases.filter { !(found[$0] ?? []).isEmpty }
            // Самая полная озвучка: у другой под тем же тайтлом бывает один фильм-пересказ.
            // При равенстве побеждает первая по списку.
            let most = available.map { found[$0]?.count ?? 0 }.max()
            let chosen = available.first { $0 == remembered }
                ?? available.first { found[$0]?.count == most }
            source = chosen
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
        var wanted = studios.filter { $0.source != nil }
        // В AniNet могли смотреть в озвучке, которой у нас нет: место берём и оттуда.
        if let last = details.continueEpisode?.studioId,
           !wanted.contains(where: { $0.id == last }),
           let other = studios.first(where: { $0.id == last }) {
            wanted.append(other)
        }

        var answers: [(source: AnimeSource?, episodes: [RemoteEpisode])] = []
        await withTaskGroup(of: (AnimeSource?, [RemoteEpisode]).self) { group in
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
            if let source { attach(remote, to: &result[source]) }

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
