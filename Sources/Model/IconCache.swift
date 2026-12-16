import UIKit

/// Качает иконку сайта напрямую с самого сайта и держит её в памяти и на диске.
/// Никаких сторонних сервисов-посредников: запрос уходит только на тот хост,
/// который ты сам добавил в лаунчер.
final class IconCache {

    static let shared = IconCache()

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL
    private let session: URLSession

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("SiteIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.httpAdditionalHeaders = ["Accept": "image/png,image/jpeg,image/*;q=0.8"]
        session = URLSession(configuration: configuration)
    }

    func icon(for host: String) async -> UIImage? {
        let key = host as NSString
        if let cached = memory.object(forKey: key) { return cached }

        let fileURL = directory.appendingPathComponent(host.replacingOccurrences(of: "/", with: "_") + ".png")
        if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
            memory.setObject(image, forKey: key)
            return image
        }

        guard let image = await download(host: host) else { return nil }
        memory.setObject(image, forKey: key)
        if let png = image.pngData() {
            try? png.write(to: fileURL, options: .atomic)
        }
        return image
    }

    // MARK: - Загрузка

    private func download(host: String) async -> UIImage? {
        // Сначала стандартные пути — это один короткий запрос.
        let direct = [
            "https://\(host)/apple-touch-icon.png",
            "https://\(host)/apple-touch-icon-precomposed.png",
            "https://\(host)/favicon.png"
        ]
        for candidate in direct {
            if let image = await fetchImage(candidate) { return image }
        }
        // Не нашлось — читаем <head> страницы и ищем ссылку на иконку.
        if let fromPage = await fetchFromMarkup(host: host) { return fromPage }
        return nil
    }

    private func fetchImage(_ urlString: String) async -> UIImage? {
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            // .ico iOS не декодирует — такие просто отсеются здесь.
            guard let image = UIImage(data: data), image.size.width >= 16 else { return nil }
            return image
        } catch {
            return nil
        }
    }

    private func fetchFromMarkup(host: String) async -> UIImage? {
        guard let pageURL = URL(string: "https://\(host)/") else { return nil }
        guard let html = try? await session.data(from: pageURL).0,
              let markup = String(data: html.prefix(200_000), encoding: .utf8)
                ?? String(data: html.prefix(200_000), encoding: .isoLatin1)
        else { return nil }

        for rel in ["apple-touch-icon", "apple-touch-icon-precomposed", "icon", "shortcut icon"] {
            if let href = Self.hrefForRel(rel, in: markup),
               let resolved = URL(string: href, relativeTo: pageURL)?.absoluteString,
               let image = await fetchImage(resolved) {
                return image
            }
        }
        return nil
    }

    /// Нарочно простой разбор: ищем <link ... rel="..." ... href="...">
    /// без полноценного HTML-парсера — для иконки этого достаточно.
    private static func hrefForRel(_ rel: String, in markup: String) -> String? {
        var searchStart = markup.startIndex

        while let linkRange = markup.range(
            of: "<link",
            options: .caseInsensitive,
            range: searchStart..<markup.endIndex
        ) {
            guard let tagEnd = markup.range(
                of: ">",
                range: linkRange.upperBound..<markup.endIndex
            ) else { return nil }

            let tag = String(markup[linkRange.upperBound..<tagEnd.lowerBound])
            searchStart = tagEnd.upperBound

            guard let relValue = attribute("rel", in: tag),
                  relValue.caseInsensitiveCompare(rel) == .orderedSame else { continue }

            if let href = attribute("href", in: tag) { return href }
        }
        return nil
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        for quote in ["\"", "'"] {
            let needle = "\(name)=\(quote)"
            guard let start = tag.range(of: needle, options: .caseInsensitive) else { continue }
            let rest = tag[start.upperBound...]
            guard let end = rest.range(of: quote) else { continue }
            let value = String(rest[rest.startIndex..<end.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }
}
