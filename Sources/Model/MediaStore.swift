import Combine
import Foundation

struct LinkItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var urlString: String

    var url: URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("://") { return URL(string: trimmed) }
        return URL(string: "https://" + trimmed)
    }
}

final class MediaStore: ObservableObject {

    static let shared = MediaStore()

    @Published var streams: [LinkItem] {
        didSet { save(streams, key: Keys.streams) }
    }

    @Published var webApps: [WebApp] {
        didSet { save(webApps, key: Keys.webApps) }
    }

    @Published private(set) var files: [URL] = []

    private enum Keys {
        static let streams = "glassplayer.streams"
        static let webApps = "glassplayer.webapps.v1"
    }

    static let documentsURL: URL = {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }()

    private init() {
        streams = MediaStore.load(key: Keys.streams) ?? []
        webApps = MediaStore.load(key: Keys.webApps) ?? MediaStore.defaultWebApps
        reloadFiles()
    }

    /// Стартовый набор — просто чтобы экран не был пустым.
    /// Удаляй и добавляй что угодно: это обычные закладки.
    static let defaultWebApps: [WebApp] = [
        WebApp(title: "VK Видео", urlString: "https://vk.com/video", tintHex: "007AFF"),
        WebApp(title: "RuTube", urlString: "https://rutube.ru", tintHex: "FF3B30"),
        WebApp(title: "Кинопоиск", urlString: "https://hd.kinopoisk.ru", tintHex: "FF9500"),
        WebApp(title: "Twitch", urlString: "https://m.twitch.tv", tintHex: "AF52DE")
    ]

    func moveWebApps(from offsets: IndexSet, to destination: Int) {
        webApps.move(fromOffsets: offsets, toOffset: destination)
    }

    // MARK: - Локальные файлы

    /// Расширения, которые AVPlayer играет без плясок с бубном.
    static let playableExtensions: Set<String> = [
        "mp4", "m4v", "mov", "m3u8", "mp3", "m4a", "aac", "wav", "caf"
    ]

    func reloadFiles() {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: MediaStore.documentsURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        files = contents
            .filter { MediaStore.playableExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Копируем выбранный файл внутрь приложения, чтобы он остался доступен после перезапуска.
    @discardableResult
    func importFile(from source: URL) -> Bool {
        let needsScope = source.startAccessingSecurityScopedResource()
        defer { if needsScope { source.stopAccessingSecurityScopedResource() } }

        var destination = MediaStore.documentsURL.appendingPathComponent(source.lastPathComponent)
        var attempt = 1
        while FileManager.default.fileExists(atPath: destination.path) {
            let base = source.deletingPathExtension().lastPathComponent
            let ext = source.pathExtension
            destination = MediaStore.documentsURL
                .appendingPathComponent("\(base) (\(attempt)).\(ext)")
            attempt += 1
        }

        do {
            try FileManager.default.copyItem(at: source, to: destination)
            reloadFiles()
            return true
        } catch {
            NSLog("GlassPlayer: не удалось скопировать файл — \(error)")
            return false
        }
    }

    func deleteFile(at url: URL) {
        try? FileManager.default.removeItem(at: url)
        reloadFiles()
    }

    // MARK: - Хранение

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
