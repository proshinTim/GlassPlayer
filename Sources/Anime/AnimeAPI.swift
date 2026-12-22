import Foundation

enum AnimeAPIError: LocalizedError {
    case badStatus(Int)
    case badAddress
    case signInRefused

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "Сервер ответил ошибкой \(code)"
        case .badAddress:          return "Не удалось собрать адрес запроса"
        case .signInRefused:       return "Почта или пароль не подошли"
        }
    }
}

/// Каталог, серии и списки с сервера AniNet. Для просмотра аккаунт не нужен.
enum AnimeAPI {

    private static let base = "https://api.aninetapi.com/api/"

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        configuration.httpAdditionalHeaders = ["User-Agent": "GlassPlayer"]
        return URLSession(configuration: configuration)
    }()

    // MARK: - Каталог

    static func season(year: Int, quarter: Int) async throws -> [AnimeCard] {
        try await catalogue(["year": "\(year)", "quarter": "\(quarter)"])
    }

    /// Нулевой квартал сервер понимает как «за всё время, по популярности».
    static func popular() async throws -> [AnimeCard] {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        return try await catalogue(["year": "\(year)", "quarter": "0"])
    }

    private static func catalogue(_ query: [String: String]) async throws -> [AnimeCard] {
        let data = try await fetch(base + "SeasonAnime", query)
        let cards = try JSONDecoder().decode([AnimeCard].self, from: data)
        return cards.filter { $0.hasVideo != false }
    }

    /// Собственный поиск AniNet возвращает только названия, без номеров.
    /// Номера у него общие с Shikimori, поэтому ищем там, а карточки берём у AniNet.
    static func search(_ text: String) async throws -> [AnimeCard] {
        struct Hit: Decodable { let id: Int }

        let found = try await fetch(
            "https://shikimori.io/api/animes",
            ["search": text, "limit": "40"]
        )
        let ids = try JSONDecoder().decode([Hit].self, from: found).map(\.id)
        guard !ids.isEmpty else { return [] }

        let data = try await fetch(
            base + "AnimeByIds",
            ["ids": ids.map(String.init).joined(separator: ",")]
        )
        let cards = try JSONDecoder().decode([AnimeCard].self, from: data)
        let order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return cards.sorted { (order[$0.animeId] ?? .max) < (order[$1.animeId] ?? .max) }
    }

    // MARK: - Аккаунт

    static func signIn(
        email: String, password: String
    ) async throws -> (profile: AniNetAccount.Profile, tokens: AniNetTokens) {
        struct Answer: Decodable {
            let error: Bool?
            let userId: Int?
            let name: String?
            let token: String?
            let refreshToken: String?
        }

        guard let url = URL(string: base + "Login") else { throw AnimeAPIError.badAddress }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("email=\(formEncoded(email))&password=\(formEncoded(password))".utf8)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 500 {
            throw AnimeAPIError.badStatus(http.statusCode)
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              answer.error != true, let id = answer.userId, id > 0,
              let token = answer.token, let refreshToken = answer.refreshToken
        else { throw AnimeAPIError.signInRefused }
        return (
            AniNetAccount.Profile(userId: id, name: answer.name ?? "AniNet"),
            AniNetTokens(token: token, refreshToken: refreshToken)
        )
    }

    /// nil — сервер отказал, нужен новый вход.
    static func renew(_ tokens: AniNetTokens) async throws -> AniNetTokens? {
        let (data, status) = try await send(
            "POST", "RefreshToken",
            body: try JSONEncoder().encode(tokens.refreshToken),
            type: "application/json-patch+json"
        )
        if status >= 500 { throw AnimeAPIError.badStatus(status) }
        guard status == 200 else { return nil }
        return try? JSONDecoder().decode(AniNetTokens.self, from: data)
    }

    // MARK: - Место просмотра

    static func latestWatch(userId: Int) async throws -> [WatchRecord] {
        struct Item: Decodable {
            let anime: AnimeCard
            let episode: RemoteEpisode
        }
        let data = try await fetch(base + "LatestWatch", ["userId": "\(userId)", "skip": "0", "take": "30"])
        guard !data.isEmpty else { return [] }
        return try JSONDecoder().decode([Item]?.self, from: data)?.compactMap {
            $0.episode.record(card: $0.anime, source: $0.episode.studio?.source)
        } ?? []
    }

    static func remoteEpisodes(studioId: Int, userId: Int?) async throws -> [RemoteEpisode] {
        struct Answer: Decodable { let episodes: [RemoteEpisode]? }
        var query = ["studioId": "\(studioId)"]
        if let userId { query["userId"] = "\(userId)" }
        let data = try await fetch(base + "Episode", query)
        return try JSONDecoder().decode(Answer.self, from: data).episodes ?? []
    }

    static func saveProgress(_ progress: AniNetAccount.Progress, userId: Int, token: String) async throws -> Int {
        struct Body: Encodable {
            let episodeId: Int
            let userId: Int
            let hasFinished: Bool
            let stopped: Int
            let length: Int
        }
        let body = Body(
            episodeId: progress.episodeId, userId: userId, hasFinished: progress.finished,
            stopped: progress.stopped, length: progress.length
        )
        return try await send(
            "POST", "Episode",
            body: try JSONEncoder().encode(body),
            type: "application/json-patch+json",
            token: token
        ).status
    }

    static func markCompleted(_ animeId: Int, userId: Int, token: String) async throws -> Int {
        try await send(
            "PUT", "UserAnimeList",
            query: ["userId": "\(userId)", "animeId": "\(animeId)", "rating": "0", "willWatch": "false"],
            type: "application/json",
            token: token
        ).status
    }

    private static func send(
        _ method: String, _ path: String, query: [String: String] = [:],
        body: Data? = nil, type: String, token: String? = nil
    ) async throws -> (data: Data, status: Int) {
        guard var components = URLComponents(string: base + path) else { throw AnimeAPIError.badAddress }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw AnimeAPIError.badAddress }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Плюс и амперсанд в пароле иначе исказились бы по дороге.
    private static func formEncoded(_ text: String) -> String {
        let safe = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
    }

    /// Без count сервер молча обрезает список до 50 тайтлов.
    static func userList(_ type: String, userId: Int) async throws -> [AnimeCard] {
        let page = 200
        var all: [AnimeCard] = []
        var seen = Set<Int>()
        while true {
            let data = try await fetch(base + "SpecificList", [
                "listType": type, "userId": "\(userId)", "count": "\(page)", "skip": "\(all.count)"
            ])
            // Пустой список приходит как 204 без тела.
            guard !data.isEmpty else { return all }
            let cards = try JSONDecoder().decode([AnimeCard].self, from: data)
            let fresh = cards.filter { seen.insert($0.animeId).inserted }
            all += fresh
            if cards.count < page || fresh.isEmpty { return all }
        }
    }

    // MARK: - Тайтл

    static func details(id: Int, userId: Int?) async throws -> AnimeDetails {
        // Без showAllVideos сервер отдаёт нули вместо номеров озвучек.
        var query = ["id": "\(id)", "showAllVideos": "true", "isBlocked": "false", "newVersion": "true"]
        if let userId { query["userId"] = "\(userId)" }
        let data = try await fetch(base + "GetDescription", query)
        return try JSONDecoder().decode(AnimeDetails.self, from: data)
    }

    static func episodes(for details: AnimeDetails, card: AnimeCard, source: AnimeSource) async throws -> [Episode] {
        switch source {
        case .anilibria:
            var list: [Episode] = []
            if let id = details.anilibriId, id > 0 { list = (try? await anilibria(id: id)) ?? [] }
            // Из каталога AniLibria часть тайтлов убрана, а в базе AniNet их серии остались.
            let stored = details.kodikStudios?.first { $0.source == .anilibria }
            if let stored, (stored.episodesCount ?? 0) > list.count {
                let more = direct(try await remoteEpisodes(studioId: stored.id, userId: nil))
                if more.count > list.count { list = more }
            }
            // А бывает наоборот: у AniLibria тайтл есть, но AniNet о нём не знает.
            if list.isEmpty { list = (try? await anilibriaCatalogue(card)) ?? [] }
            return list
        case .animevost:
            guard let id = details.animeVostId, id > 0 else { return [] }
            return try await animevost(id: id)
        case .sovetromantica:
            return romantica(details.sovetRomanticaEpisodes ?? [])
        default:
            return []
        }
    }

    // MARK: - Источники

    private static func anilibria(id: Int) async throws -> [Episode] {
        struct Item: Decodable {
            let ordinal: Double?
            let name: String?
            let title: String?
            let sd: String?
            let hd: String?
            let fullhd: String?
        }
        struct Release: Decodable { let playlist: [Item]? }
        struct Answer: Decodable { let data: Release? }

        let data = try await fetch(base + "anilibria", ["id": "\(id)"])
        // Нет релиза — приходит объект с ошибкой, для нас это просто «серий нет».
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return [] }

        let items = (answer.data?.playlist ?? [])
            .sorted { ($0.ordinal ?? .greatestFiniteMagnitude) < ($1.ordinal ?? .greatestFiniteMagnitude) }

        return unique(items.enumerated().map { index, item in
            let number = item.ordinal.map(Episode.numberString)
            return Episode(
                id: number ?? "#\(index + 1)",
                title: item.title ?? "Серия \(number ?? String(index + 1))",
                subtitle: item.name,
                candidates: urls([item.fullhd, item.hd, item.sd])
            )
        })
    }

    /// Серии из базы AniNet с прямыми ссылками на видео.
    private static func direct(_ remote: [RemoteEpisode]) -> [Episode] {
        let ordered = remote.filter(\.isRegular).sorted { ($0.number ?? 0) < ($1.number ?? 0) }
        return unique((ordered.isEmpty ? remote : ordered).enumerated().map { index, item in
            let number = item.key ?? String(index + 1)
            return Episode(
                id: number,
                title: "Серия \(number)",
                subtitle: nil,
                candidates: urls([item.fhd, item.hd, item.sd])
            )
        })
    }

    /// Каталог самой AniLibria. Название и год должны совпасть точно:
    /// её поиск на неизвестное название отвечает просто похожими.
    private static func anilibriaCatalogue(_ card: AnimeCard) async throws -> [Episode] {
        struct Name: Decodable { let main: String?; let english: String? }
        struct Hit: Decodable { let id: Int; let year: Int?; let name: Name }
        struct Item: Decodable {
            let ordinal: Double?
            let name: String?
            let hls_480: String?
            let hls_720: String?
            let hls_1080: String?
        }
        struct Release: Decodable { let episodes: [Item]? }

        guard let year = card.year.flatMap(Int.init) else { return [] }
        let catalogue = "https://anilibria.top/api/v1/"
        let found = try await fetch(catalogue + "app/search/releases", ["query": card.name])
        let match = try JSONDecoder().decode([Hit].self, from: found).first {
            $0.year == year && (same($0.name.english, card.name) || same($0.name.main, card.russianName))
        }
        guard let match else { return [] }

        let data = try await fetch(catalogue + "anime/releases/\(match.id)", [:])
        let items = (try JSONDecoder().decode(Release.self, from: data).episodes ?? [])
            .sorted { ($0.ordinal ?? .greatestFiniteMagnitude) < ($1.ordinal ?? .greatestFiniteMagnitude) }
        return unique(items.enumerated().map { index, item in
            let number = item.ordinal.map(Episode.numberString) ?? String(index + 1)
            return Episode(
                id: number,
                title: "Серия \(number)",
                subtitle: item.name,
                candidates: urls([item.hls_1080, item.hls_720, item.hls_480])
            )
        })
    }

    private static func same(_ left: String?, _ right: String?) -> Bool {
        func plain(_ text: String?) -> String { (text ?? "").lowercased().filter { $0.isLetter || $0.isNumber } }
        return !plain(left).isEmpty && plain(left) == plain(right)
    }

    private static func animevost(id: Int) async throws -> [Episode] {
        struct Item: Decodable {
            let name: String?
            let hd: String?
            let std: String?
        }

        let data = try await fetch(base + "animevost", ["id": "\(id)"])
        guard let items = try? JSONDecoder().decode([Item].self, from: data) else { return [] }

        // Обычные серии называются «12 серия», всё остальное («OVA», «Фильм») номера не имеет.
        let numbered = items.map { item -> (item: Item, number: Int?) in
            let words = (item.name ?? "").split(separator: " ")
            let isPlain = words.count == 2 && words[1].lowercased().hasPrefix("сери")
            return (item, isPlain ? Int(words[0]) : nil)
        }
        let ordered = numbered.allSatisfy({ $0.number != nil })
            ? numbered.sorted { ($0.number ?? 0) < ($1.number ?? 0) }
            : numbered

        return unique(ordered.enumerated().map { index, entry in
            let name = entry.item.name ?? "Серия \(index + 1)"
            return Episode(
                id: entry.number.map(String.init) ?? "vost:\(name)",
                title: entry.number.map { "Серия \($0)" } ?? name,
                subtitle: nil,
                candidates: urls([entry.item.hd, entry.item.std])
            )
        })
    }

    private static func romantica(_ items: [AnimeDetails.RomanticaEpisode]) -> [Episode] {
        let ordered = items.sorted { ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0) }
        return unique(ordered.enumerated().map { index, item in
            let number = item.episodeNumber.map(Episode.numberString) ?? String(index + 1)
            return Episode(
                id: number,
                title: "Серия \(number)",
                subtitle: nil,
                candidates: urls([item.videoLink])
            )
        })
    }

    // MARK: - Мелочи

    private static func urls(_ links: [String?]) -> [URL] {
        links.compactMap { $0 }.filter { !$0.isEmpty }
            .compactMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
    }

    /// Серии без ссылок не показываем, а одинаковые номера не дублируем:
    /// SwiftUI не переносит повторяющихся идентификаторов в списке.
    private static func unique(_ episodes: [Episode]) -> [Episode] {
        var seen = Set<String>()
        return episodes.filter { !$0.candidates.isEmpty && seen.insert($0.id).inserted }
    }

    private static func fetch(_ address: String, _ query: [String: String]) async throws -> Data {
        guard var components = URLComponents(string: address) else { throw AnimeAPIError.badAddress }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw AnimeAPIError.badAddress }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AnimeAPIError.badStatus(http.statusCode)
        }
        return data
    }
}
