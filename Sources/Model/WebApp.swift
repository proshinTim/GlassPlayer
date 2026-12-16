import SwiftUI

/// Сайт, сохранённый как «веб-приложение»: плитка в лаунчере.
struct WebApp: Identifiable, Codable, Hashable {

    var id: UUID = UUID()
    var title: String
    var urlString: String
    /// Запрашивать десктопную версию сайта — иногда так плеер ведёт себя лучше.
    var desktopMode: Bool = false
    /// Цвет плитки, пока не загрузилась иконка сайта.
    var tintHex: String = "FF9500"

    var url: URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("://") { return URL(string: trimmed) }
        return URL(string: "https://" + trimmed)
    }

    var host: String? { url?.host }

    var tint: Color { Color(hex: tintHex) ?? .orange }

    /// Что рисуем на плитке, пока нет иконки: одна-две буквы.
    var monogram: String {
        let source = title.trimmingCharacters(in: .whitespaces).isEmpty
            ? (host ?? "?")
            : title
        let letters = source
            .split(whereSeparator: { $0 == " " || $0 == "." || $0 == "-" })
            .prefix(2)
            .compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }

    static let palette: [String] = [
        "FF9500", "FF3B30", "FF2D55", "AF52DE",
        "5856D6", "007AFF", "32ADE6", "34C759",
        "A2845E", "8E8E93"
    ]
}

extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }
}
