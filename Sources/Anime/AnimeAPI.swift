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
        configuration.timeoutIntervalForRequest = 20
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

    static func signIn(email: String, password: String) async throws -> AniNetAccount.Profile {
        struct Answer: Decodable {
            let error: Bool?
            let userId: Int?
            let name: String?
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
              answer.error != true, let id = answer.userId, id > 0
        else { throw AnimeAPIError.signInRefused }
        return AniNetAccount.Profile(userId: id, name: answer.name ?? "AniNet")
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
        var query = ["id": "\(id)", "showAllVideos": "true", "isBlocked": "false"]
        if let userId { query["userId"] = "\(userId)" }
        let data = try await fetch(base + "GetDescription", query)
        return try JSONDecoder().decode(AnimeDetails.self, from: data)
    }

    static func episodes(for details: AnimeDetails, source: AnimeSource) async throws -> [Episode] {
        switch source {
        case .anilibria:
            guard let id = details.anilibriId, id > 0 else { return [] }
            return try await anilibria(id: id)
        case .animevost:
            guard let id = details.animeVostId, id > 0 else { return [] }
            return try await animevost(id: id)
        case .sovetromantica:
            return romantica(details.sovetRomanticaEpisodes ?? [])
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
            let number = item.ordinal.map(numberString)
            return Episode(
                id: number ?? "#\(index + 1)",
                title: item.title ?? "Серия \(number ?? String(index + 1))",
                subtitle: item.name,
                candidates: urls([item.fullhd, item.hd, item.sd])
            )
        })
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
            let number = item.episodeNumber.map(numberString) ?? String(index + 1)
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
        links.compactMap { $0 }.filter { !$0.isEmpty }.compactMap { URL(string: $0) }
    }

    /// Серии без ссылок не показываем, а одинаковые номера не дублируем:
    /// SwiftUI не переносит повторяющихся идентификаторов в списке.
    private static func unique(_ episodes: [Episode]) -> [Episode] {
        var seen = Set<String>()
        return episodes.filter { !$0.candidates.isEmpty && seen.insert($0.id).inserted }
    }

    private static func numberString(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    private static func fetch(_ address: String, _ query: [String: String]) async throws -> Data {
        guard var components = URLComponents(string: address) else { throw AnimeAPIError.badAddress }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw AnimeAPIError.badAddress }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AnimeAPIError.badStatus(http.statusCode)
        }
        return data
    }
}
