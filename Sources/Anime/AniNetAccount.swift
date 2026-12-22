import Foundation

/// Аккаунт AniNet: списки и серия, на которой остановились.
/// Пока только чтение, а списки сервер отдаёт по номеру пользователя,
/// поэтому ни пароль, ни токен приложение не хранит.
@MainActor
final class AniNetAccount: ObservableObject {

    static let shared = AniNetAccount()

    struct Profile: Codable {
        let userId: Int
        let name: String
    }

    @Published private(set) var profile: Profile?
    @Published private(set) var completed: [AnimeCard] = []
    @Published private(set) var planned: [AnimeCard] = []
    @Published private(set) var refreshing = false
    @Published private(set) var problem: String?

    private let key = "glassplayer.aninet.v1"
    private var lastRefresh = Date.distantPast

    private init() {
        guard let data = UserDefaults.standard.data(forKey: key) else { return }
        profile = try? JSONDecoder().decode(Profile.self, from: data)
    }

    func isCompleted(_ card: AnimeCard) -> Bool { completed.contains(card) }

    func signIn(email: String, password: String) async throws {
        let user = try await AnimeAPI.signIn(email: email, password: password)
        profile = user
        if let data = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(data, forKey: key)
        }
        await refresh(force: true)
    }

    func signOut() {
        profile = nil
        completed = []
        planned = []
        problem = nil
        lastRefresh = .distantPast
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Без force — не чаще раза в пять минут: зовётся при каждом показе вкладки.
    func refresh(force: Bool = false) async {
        guard let id = profile?.userId, !refreshing else { return }
        guard force || Date().timeIntervalSince(lastRefresh) > 300 else { return }

        refreshing = true
        defer { refreshing = false }
        do {
            async let done = AnimeAPI.userList("completed", userId: id)
            async let plan = AnimeAPI.userList("plantowatch", userId: id)
            let (doneCards, planCards) = try await (done, plan)
            // Пока грузилось, могли выйти из аккаунта.
            guard profile?.userId == id else { return }
            completed = doneCards
            planned = planCards
            problem = nil
            lastRefresh = Date()
        } catch {
            problem = "Списки не обновились: \(error.localizedDescription)"
        }
    }
}
