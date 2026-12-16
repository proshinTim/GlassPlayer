import SwiftUI
import UIKit

/// Одна палитра на всё приложение.
/// Фон — настоящий чёрный: на OLED-экране iPhone он не светится вообще,
/// то есть не только выглядит строго, но и экономит батарею — ровно то,
/// ради чего всё это приложение и затевалось.
enum Theme {

    static let background = Color.black
    static let surface = Color(white: 0.075)
    static let surfaceRaised = Color(white: 0.12)
    static let hairline = Color.white.opacity(0.09)

    static let accent = Color(red: 1.0, green: 0.624, blue: 0.039)      // #FF9F0A
    static let accentUI = UIColor(red: 1.0, green: 0.624, blue: 0.039, alpha: 1)

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.45)
    static let textTertiary = Color.white.opacity(0.26)

    static let corner: CGFloat = 18
    static let cornerSmall: CGFloat = 12

    /// Системные панели UIKit тоже нужно привести к чёрному,
    /// иначе SwiftUI рисует их полупрозрачно-серыми.
    static func applyAppearance() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = .black
        tabAppearance.shadowColor = UIColor.white.withAlphaComponent(0.08)

        let item = UITabBarItemAppearance()
        let inactive = UIColor.white.withAlphaComponent(0.32)
        let font = UIFont.systemFont(ofSize: 10, weight: .medium)

        item.normal.iconColor = inactive
        item.normal.titleTextAttributes = [.foregroundColor: inactive, .font: font]
        item.selected.iconColor = accentUI
        item.selected.titleTextAttributes = [.foregroundColor: accentUI, .font: font]

        tabAppearance.stackedLayoutAppearance = item
        tabAppearance.inlineLayoutAppearance = item
        tabAppearance.compactInlineLayoutAppearance = item

        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = .black
        navAppearance.shadowColor = .clear
        navAppearance.titleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 16, weight: .semibold)
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 32, weight: .bold)
        ]

        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        UINavigationBar.appearance().tintColor = accentUI
    }
}

// MARK: - Мелкие строительные блоки

extension View {
    /// Приподнятая карточка: едва заметная заливка и волосяная рамка.
    func card(cornerRadius: CGFloat = Theme.corner) -> some View {
        background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
    }
}

/// Заголовок секции: мелкий, разреженный, без лишнего веса.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
