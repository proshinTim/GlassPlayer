import Foundation

enum AppTab: Hashable {
    case remote, anime, media, sites, settings
}

/// Нужен, чтобы запуск серии мог перевести на «Пульт».
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var tab: AppTab = .remote
    private init() {}
}
