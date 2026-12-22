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
        let studioId: Int?
    }

    /// Озвучка в базе AniNet. «internal…» — те, что играем сами, остальные живут в Kodik.
    struct Studio: Decodable {
        let id: Int
        let kodikId: String?
        let studioName: String?
        let episodesCount: Int?
        let isSubtitles: Bool?
        let popularity: Double?

        var source: AnimeSource {
            AnimeSource(studioID: id, kodikId: kodikId, name: studioName, subtitles: isSubtitles ?? false)
        }
    }

    let animeId: Int
    let continueEpisode: ContinueEpisode?
    let kodikStudios: [Studio]?
    let description: String?
    let genres: [Genre]?
    let score: Double?
    let animeVostId: Int?
    let anilibriId: Int?
    let sovetRomanticaEpisodes: [RomanticaEpisode]?
}

/// Озвучка. Свои три играет наш плеер, остальные — встроенный плеер Kodik.
/// В памяти телефона хранится строкой, как и раньше, когда озвучек было три.
struct AnimeSource: Hashable, Identifiable, Codable {

    static let anilibria = AnimeSource(id: "anilibria", title: "AniLibria")
    static let animevost = AnimeSource(id: "animevost", title: "AnimeVost")
    static let sovetromantica = AnimeSource(id: "sovetromantica", title: "Субтитры")
    static let native = [anilibria, animevost, sovetromantica]

    private static let kodikPrefix = "kodik:"

    let id: String
    let title: String

    /// Номер студии в базе AniNet — только у озвучек из Kodik.
    var studioID: Int? {
        id.hasPrefix(Self.kodikPrefix) ? Int(id.dropFirst(Self.kodikPrefix.count)) : nil
    }

    var isEmbedded: Bool { studioID != nil }
    var isAniLibria: Bool { title.contains("AniLibria") || title.contains("AniLiberty") }

    private init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    init(studioID: Int, kodikId: String?, name: String?, subtitles: Bool = false) {
        switch kodikId {
        case "internalAnilibria": self = .anilibria
        case "internalAnimeVost": self = .animevost
        default:
            self.init(
                id: Self.kodikPrefix + String(studioID),
                title: Self.kodikTitle(name ?? "Озвучка", subtitles: subtitles)
            )
        }
    }

    /// У AniLibria в базе несколько имён, а AnimeVost есть и своя, и в Kodik.
    private static func kodikTitle(_ name: String, subtitles: Bool) -> String {
        switch name {
        case "Anilibria", "AniLibria", "AniLibria.TV", "АниЛибрия (Kodik)": return "AniLibria (Kodik)"
        case "AnimeVost": return "AnimeVost (Kodik)"
        default: return subtitles ? "\(name) (субтитры)" : name
        }
    }

    init(from decoder: Decoder) throws {
        let id = try decoder.singleValueContainer().decode(String.self)
        self = Self.native.first { $0.id == id } ?? AnimeSource(id: id, title: "")
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }

    static func == (lhs: AnimeSource, rhs: AnimeSource) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct Episode: Identifiable, Hashable {
    /// Номер серии, если он есть, — общий для всех озвучек.
    /// Так отметка «просмотрено» не теряется при смене источника.
    let id: String
    let title: String
    let subtitle: String?
    /// Ссылки от лучшего качества к худшему: если верхняя не открылась, берём следующую.
    let candidates: [URL]
    /// Номер серии в базе AniNet: без него место просмотра не отправить.
    var remoteID: Int?

    var isFullHD: Bool { candidates.first?.path.contains("/1080/") ?? false }
}

/// Серия из базы AniNet вместе с местом, где остановился пользователь.
struct RemoteEpisode: Decodable {

    struct Status: Decodable {
        let hasFinished: Bool?
        let stopped: Double?
        let length: Double?
        let lastTimeVisited: String?

        /// У сервера шесть знаков долей секунды, ISO8601DateFormatter столько не обещает.
        var date: Date? {
            lastTimeVisited.flatMap { ISO8601DateFormatter().date(from: String($0.prefix(19)) + "Z") }
        }
    }

    struct StudioReference: Decodable {
        let id: Int
        let name: String?
        let kodikId: String?

        var source: AnimeSource { AnimeSource(studioID: id, kodikId: kodikId, name: name) }
    }

    let id: Int
    let number: Double?
    let isMovie: Bool?
    let isSpecial: Bool?
    let name: String?
    let sd: String?
    let hd: String?
    let fhd: String?
    let studio: StudioReference?
    let status: Status?

    /// У фильмов и спешлов номера свои и пересекаются с номерами серий.
    var isRegular: Bool { isMovie != true && isSpecial != true }

    var key: String? { number.map(Episode.numberString) }

    /// Серия для встроенного плеера. Ссылки приходят без схемы: «//kodikplayer.com/…».
    /// Единственное видео тайтла — фильм: номер у него общий для всех озвучек.
    func embedded(only: Bool) -> Episode? {
        let links = [fhd, hd, sd].compactMap { $0 }.filter { !$0.isEmpty }
        let urls = links.compactMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
        guard let key, let url = urls.first, url.scheme == "https" else { return nil }
        return Episode(
            id: isRegular || only ? key : "extra-\(id)",
            title: isRegular ? "Серия \(key)" : (name ?? "Спешл \(key)"),
            subtitle: nil,
            candidates: [url],
            remoteID: id
        )
    }

    func record(card: AnimeCard, source: AnimeSource?) -> WatchRecord? {
        guard let key, let status, let date = status.date else { return nil }
        return WatchRecord(
            card: card,
            source: source,
            episodeID: key,
            episodeTitle: "Серия \(key)",
            position: status.stopped ?? 0,
            duration: status.length ?? 0,
            updated: date,
            finished: status.hasFinished
        )
    }
}

extension Episode {
    static func numberString(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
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
