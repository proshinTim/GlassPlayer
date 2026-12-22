import Foundation

/// Карточка тайтла: одинаково разбирается из каталога сервера и из своего хранилища.
struct AnimeCard: Codable, Identifiable, Hashable {

    let animeId: Int
    let name: String
    let russianName: String?
    let date: String?
    let rating: Double?
    let episodes: Int?
    let currentEpisodes: Int?
    let fullImageLink: String?
    let imageWorldArt: String?
    /// Есть только в сезонном каталоге; в ответе поиска поля нет.
    let hasVideo: Bool?

    var id: Int { animeId }

    var title: String {
        if let russianName, !russianName.isEmpty { return russianName }
        return name
    }

    /// Сервер отдаёт «0001-01-01», когда дата неизвестна.
    var year: String? {
        guard let prefix = date?.prefix(4), let value = Int(prefix), value > 1900 else { return nil }
        return String(value)
    }

    var posterURLs: [URL] {
        [fullImageLink, imageWorldArt].compactMap { $0 }.compactMap { URL(string: $0) }
    }

    static func == (lhs: AnimeCard, rhs: AnimeCard) -> Bool { lhs.animeId == rhs.animeId }
    func hash(into hasher: inout Hasher) { hasher.combine(animeId) }
}

struct AnimeDetails: Decodable {

    struct Genre: Decodable {
        let name: String?
        let russName: String?
        var title: String { russName ?? name ?? "" }
    }

    struct RomanticaEpisode: Decodable {
        let videoLink: String?
        let episodeNumber: Double?
    }

    /// Приходит, только если в запросе есть номер пользователя.
    struct ContinueEpisode: Decodable {
        let number: Double?
        let lastTimeVisited: String?

        /// У сервера шесть знаков долей секунды, ISO8601DateFormatter столько не обещает.
        var date: Date? {
            lastTimeVisited.flatMap { ISO8601DateFormatter().date(from: String($0.prefix(19)) + "Z") }
        }
    }

    let animeId: Int
    let continueEpisode: ContinueEpisode?
    let description: String?
    let genres: [Genre]?
    let score: Double?
    let animeVostId: Int?
    let anilibriId: Int?
    let sovetRomanticaEpisodes: [RomanticaEpisode]?
}

enum AnimeSource: String, Codable, CaseIterable, Identifiable {
    case anilibria
    case animevost
    case sovetromantica

    var id: String { rawValue }

    var title: String {
        switch self {
        case .anilibria:      return "AniLibria"
        case .animevost:      return "AnimeVost"
        case .sovetromantica: return "Субтитры"
        }
    }
}

struct Episode: Identifiable, Hashable {
    /// Номер серии, если он есть, — общий для всех озвучек.
    /// Так отметка «просмотрено» не теряется при смене источника.
    let id: String
    let title: String
    let subtitle: String?
    /// Ссылки от лучшего качества к худшему: если верхняя не открылась, берём следующую.
    let candidates: [URL]
}

/// Что сейчас играет и что будет дальше.
struct EpisodeQueue {
    let card: AnimeCard
    let source: AnimeSource
    let episodes: [Episode]
    var index: Int

    var current: Episode { episodes[index] }
    var hasNext: Bool { index + 1 < episodes.count }
    var hasPrevious: Bool { index > 0 }
}
