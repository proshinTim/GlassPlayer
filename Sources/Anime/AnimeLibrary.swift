import Foundation

/// Где остановились в конкретном тайтле.
struct WatchRecord: Codable, Identifiable {
    let card: AnimeCard
    let source: AnimeSource
    let episodeID: String
    let episodeTitle: String
    let position: Double
    let duration: Double
    /// Нужна, чтобы сравнить с отметкой в аккаунте AniNet: побеждает более поздняя.
    var updated: Date? = Date()

    var id: Int { card.animeId }

    var isFinished: Bool { duration > 0 && position / duration > 0.92 }
}

/// Избранное и история просмотра. Хранится только на телефоне.
final class AnimeLibrary: ObservableObject {

    static let shared = AnimeLibrary()

    @Published private(set) var favourites: [AnimeCard] = []
    /// Свежие — первыми, по одной записи на тайтл.
    @Published private(set) var history: [WatchRecord] = []
    /// Номер тайтла → просмотренные серии.
    @Published private(set) var watched: [String: Set<String>] = [:]

    private struct Snapshot: Codable {
        var favourites: [AnimeCard]
        var history: [WatchRecord]
        var watched: [String: Set<String>]
    }

    private let key = "glassplayer.anime.v1"
    private let historyLimit = 60

    private init() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        favourites = snapshot.favourites
        history = snapshot.history
        watched = snapshot.watched
    }

    func isFavourite(_ card: AnimeCard) -> Bool { favourites.contains(card) }

    func toggleFavourite(_ card: AnimeCard) {
        if let index = favourites.firstIndex(of: card) {
            favourites.remove(at: index)
        } else {
            favourites.insert(card, at: 0)
        }
        save()
    }

    func record(for animeId: Int) -> WatchRecord? {
        history.first { $0.card.animeId == animeId }
    }

    func isWatched(_ episodeID: String, animeId: Int) -> Bool {
        watched[String(animeId)]?.contains(episodeID) ?? false
    }

    func removeFromHistory(_ record: WatchRecord) {
        history.removeAll { $0.id == record.id }
        save()
    }

    func note(_ record: WatchRecord) {
        history.removeAll { $0.id == record.id }
        history.insert(record, at: 0)
        if history.count > historyLimit { history.removeLast(history.count - historyLimit) }
        if record.isFinished {
            watched[String(record.card.animeId), default: []].insert(record.episodeID)
        }
        save()
    }

    private func save() {
        let snapshot = Snapshot(favourites: favourites, history: history, watched: watched)
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
