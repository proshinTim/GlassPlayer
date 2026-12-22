import Foundation

/// Аккаунт AniNet: списки и место просмотра, в обе стороны.
/// При расхождении побеждает более поздний просмотр.
@MainActor
final class AniNetAccount: ObservableObject {

    static let shared = AniNetAccount()

    struct Profile: Codable {
        let userId: Int
        let name: String
    }

    /// Место в серии, которое ещё не дошло до сервера.
    struct Progress: Codable, Equatable {
        let animeId: Int
        let episodeId: Int
        let label: String
        let stopped: Int
        let length: Int
        let finished: Bool
        let date: Date
    }

    @Published private(set) var profile: Profile?
    @Published private(set) var completed: [AnimeCard] = []
    @Published private(set) var planned: [AnimeCard] = []
    @Published private(set) var refreshing = false
    @Published private(set) var problem: String?
    /// Что последним ушло в AniNet — чтобы было видно, что запись работает.
    @Published private(set) var lastSent: String?

    /// Не отправленное переживает и потерю сети, и перезапуск.
    private struct Outbox: Codable {
        var progress: [String: Progress] = [:]
        var finishedTitles: [AnimeCard] = []
    }

    private let profileKey = "glassplayer.aninet.v1"
    private let outboxKey = "glassplayer.aninet.outbox.v1"
    private var tokens: AniNetTokens?
    private var outbox = Outbox() {
        didSet {
            if let data = try? JSONEncoder().encode(outbox) {
                UserDefaults.standard.set(data, forKey: outboxKey)
            }
        }
    }
    private var sending = false
    private var lastQueued: [Int: Progress] = [:]
    private var lastRefresh = Date.distantPast

    private init() {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: profileKey),
              let saved = try? JSONDecoder().decode(Profile.self, from: data),
              let stored = TokenStore.load()
        else { return }
        profile = saved
        tokens = stored
        if let data = defaults.data(forKey: outboxKey),
           let waiting = try? JSONDecoder().decode(Outbox.self, from: data) {
            outbox = waiting
        }
    }

    func isCompleted(_ card: AnimeCard) -> Bool { completed.contains(card) }

    // MARK: - Вход

    func signIn(email: String, password: String) async throws {
        let answer = try await AnimeAPI.signIn(email: email, password: password)
        profile = answer.profile
        tokens = answer.tokens
        TokenStore.save(answer.tokens)
        if let data = try? JSONEncoder().encode(answer.profile) {
            UserDefaults.standard.set(data, forKey: profileKey)
        }
        await refresh(force: true)
    }

    func signOut() {
        profile = nil
        tokens = nil
        TokenStore.save(nil)
        completed = []
        planned = []
        problem = nil
        lastSent = nil
        outbox = Outbox()
        lastQueued = [:]
        lastRefresh = .distantPast
        UserDefaults.standard.removeObject(forKey: profileKey)
    }

    // MARK: - Из AniNet

    /// Без force — не чаще раза в минуту: зовётся при каждом показе вкладки.
    func refresh(force: Bool = false) async {
        guard let id = profile?.userId, !refreshing else { return }
        guard force || Date().timeIntervalSince(lastRefresh) > 60 else { return }

        refreshing = true
        defer { refreshing = false }
        do {
            async let done = AnimeAPI.userList("completed", userId: id)
            async let plan = AnimeAPI.userList("plantowatch", userId: id)
            async let recent = AnimeAPI.latestWatch(userId: id)
            let (doneCards, planCards, records) = try await (done, plan, recent)
            // Пока грузилось, могли выйти из аккаунта.
            guard profile?.userId == id else { return }
            completed = doneCards
            planned = planCards
            merge(records)
            problem = nil
            lastRefresh = Date()
        } catch {
            problem = "AniNet не ответил: \(error.localizedDescription)"
        }
        await send()
    }

    /// Принимает просмотр из AniNet. Если там смотрели позже, наша
    /// неотправленная позиция устарела и уходить уже не должна.
    func merge(_ records: [WatchRecord]) {
        for record in records where AnimeLibrary.shared.accept(record) {
            let stale = outbox.progress.filter {
                $0.value.animeId == record.card.animeId && $0.value.date < (record.updated ?? .distantPast)
            }
            for key in stale.keys { outbox.progress[key] = nil }
        }
    }

    // MARK: - В AniNet

    /// urgent — пауза, конец или смена серии; иначе не чаще раза в полминуты.
    func report(_ progress: Progress, urgent: Bool) {
        guard profile != nil, progress.length > 0, progress.stopped > 5 else { return }
        if let last = lastQueued[progress.episodeId] {
            if last.stopped == progress.stopped && last.finished == progress.finished { return }
            if !urgent && progress.date.timeIntervalSince(last.date) < 30 { return }
        }
        lastQueued[progress.episodeId] = progress
        outbox.progress[String(progress.episodeId)] = progress
        Task { await send() }
    }

    func reportFinished(_ card: AnimeCard) {
        guard profile != nil, !isCompleted(card), !outbox.finishedTitles.contains(card) else { return }
        outbox.finishedTitles.append(card)
        Task { await send() }
    }

    /// Строго по одному: параллельные запросы одновременно продлили бы токен,
    /// и второй получил бы отказ.
    private func send() async {
        guard !sending, let id = profile?.userId else { return }
        sending = true
        defer { sending = false }

        while profile?.userId == id {
            if let next = outbox.progress.values.min(by: { $0.date < $1.date }) {
                let result = await deliver { try await AnimeAPI.saveProgress(next, userId: id, token: $0) }
                guard result != .later else { return }
                // За время отправки могла появиться позиция посвежее.
                if outbox.progress[String(next.episodeId)] == next {
                    outbox.progress[String(next.episodeId)] = nil
                }
                if result == .sent { lastSent = "\(next.label) · \(RemoteView.timeString(Double(next.stopped)))" }
            } else if let card = outbox.finishedTitles.first {
                let result = await deliver { try await AnimeAPI.markCompleted(card.animeId, userId: id, token: $0) }
                guard result != .later else { return }
                outbox.finishedTitles.removeAll { $0 == card }
                guard result == .sent else { continue }
                planned.removeAll { $0 == card }
                if !completed.contains(card) { completed.insert(card, at: 0) }
            } else {
                return
            }
        }
    }

    private enum Delivery {
        case sent
        /// Сервер отказал насовсем: повторять бессмысленно, иначе встанет вся очередь.
        case rejected
        /// Сеть, перегрузка или вход: оставляем в очереди.
        case later
    }

    private func deliver(_ request: (String) async throws -> Int) async -> Delivery {
        guard let current = tokens else { return .later }
        do {
            var status = try await request(current.token)
            if status == 401 {
                guard let fresh = try await AnimeAPI.renew(current) else {
                    problem = "Вход в AniNet устарел. Выйди и войди снова."
                    return .later
                }
                guard profile != nil else { return .later }
                tokens = fresh
                TokenStore.save(fresh)
                status = try await request(fresh.token)
            }
            guard (200..<300).contains(status) else {
                problem = "AniNet не принял просмотр: ошибка \(status)"
                let permanent = (400..<500).contains(status) && ![401, 403, 408, 429].contains(status)
                return permanent ? .rejected : .later
            }
            problem = nil
            return .sent
        } catch {
            problem = "Просмотр пока не отправлен: \(error.localizedDescription)"
            return .later
        }
    }
}
