import AVFoundation
import Combine
import CoreImage
import MediaPlayer
import UIKit

enum StageMode: Equatable {
    case idle
    case video
    case web
}

/// Единый «мозг» воспроизведения: один AVPlayer на всё приложение,
/// чтобы картинку можно было перекидывать между экраном телефона и очками,
/// не прерывая поток.
final class PlayerEngine: NSObject, ObservableObject {

    static let shared = PlayerEngine()

    let player = AVPlayer()

    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var externalConnected = false
    @Published private(set) var dimmed = false
    @Published var title: String = "Ничего не выбрано"
    @Published var mode: StageMode = .idle
    /// Серии аниме. У файлов, ссылок и сайтов очереди нет.
    @Published private(set) var queue: EpisodeQueue?
    /// Серия идёт во встроенном плеере Kodik, а не в нашем AVPlayer.
    @Published private(set) var embedded = false
    /// Что происходит, пока серия в Kodik ещё не пошла: загрузка, потом реклама.
    @Published private(set) var embeddedNote: String?

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var savedBrightness: CGFloat = 0.5
    private var currentURL: URL?
    private var itemStatusObservation: NSKeyValueObservation?
    /// Запасные ссылки текущей серии, качеством ниже.
    private var fallbackURLs: [URL] = []
    /// Куда перемотать, когда поток будет готов. Пока не nil, позицию в историю не пишем.
    private var pendingStart: Double?
    private var lastProgressSave = Date.distantPast
    private var lastEmbeddedSeek = Date.distantPast
    private var switchTask: UIBackgroundTaskIdentifier = .invalid
    private var lastColourSignature = ""
    private var cancellables = Set<AnyCancellable>()

    private override init() {
        super.init()

        player.automaticallyWaitsToMinimizeStalling = true
        // Без этого iOS ставит видео на паузу, как только телефон заблокирован.
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible

        // Обычно выводим сами, через внешнюю сцену. Но сцену iOS останавливает
        // вместе с блокировкой, а системный вывод плеера — не обязательно.
        Settings.shared.$playWhenLocked
            .sink { [weak self] on in
                self?.player.usesExternalPlaybackWhileExternalScreenIsActive = on
                self?.player.allowsExternalPlayback = on
            }
            .store(in: &cancellables)

        configureAudioSession()
        configureRemoteCommands()

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self, !self.embedded else { return }
            let seconds = time.seconds
            self.position = seconds.isFinite ? seconds : 0
            if let itemDuration = self.player.currentItem?.duration.seconds,
               itemDuration.isFinite, itemDuration > 0 {
                self.duration = itemDuration
            }
            self.refreshNowPlaying()
            if Date().timeIntervalSince(self.lastProgressSave) > 5 { self.saveProgress(urgent: false) }
        }

        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self = self, !self.embedded else { return }
                self.isPlaying = (player.timeControlStatus == .playing)
                if self.isPlaying { self.releaseBackground() }
                self.updateIdleTimer()
                self.refreshNowPlaying()
                if player.timeControlStatus == .paused { self.saveProgress() }
            }
        }

        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self = self,
                      let item = note.object as? AVPlayerItem,
                      item === self.player.currentItem
                else { return }
                self.episodeFinished()
            }
            .store(in: &cancellables)

        // Ползунки цвета дёргают сигнал на каждое движение — ждём, пока рука
        // остановится, иначе плеер будет пересобираться десятки раз подряд.
        Settings.shared.geometryChanged
            .debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] in self?.reapplyPictureSettings() }
            .store(in: &cancellables)
    }

    // MARK: - Аудио

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            NSLog("GlassPlayer: не удалось настроить аудиосессию — \(error)")
        }
    }

    // MARK: - Внешние органы управления (наушники, Пункт управления)

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        _ = center.playCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            self?.play()
            return .success
        }
        _ = center.pauseCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            self?.pause()
            return .success
        }
        _ = center.togglePlayPauseCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            self?.togglePlayPause()
            return .success
        }

        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]

        _ = center.skipForwardCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            self?.seek(by: 10)
            return .success
        }
        _ = center.skipBackwardCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            self?.seek(by: -10)
            return .success
        }

        // Двойное и тройное нажатие на наушниках: соседние серии.
        _ = center.nextTrackCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            (self?.stepEpisode(by: 1) ?? false) ? .success : .noSuchContent
        }
        _ = center.previousTrackCommand.addTarget { [weak self] _ -> MPRemoteCommandHandlerStatus in
            (self?.stepEpisode(by: -1) ?? false) ? .success : .noSuchContent
        }
        updateTrackCommands()
    }

    private func updateTrackCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = queue?.hasNext ?? false
        center.previousTrackCommand.isEnabled = queue?.hasPrevious ?? false
    }

    /// Автоблокировка обрывает вывод на очки, поэтому её нельзя включать,
    /// пока экран погашен — даже если видео встало на буферизацию.
    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled =
            player.timeControlStatus != .paused || mode == .web || dimmed
    }

    private func refreshNowPlaying() {
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = title
        info[MPMediaItemPropertyArtist] = externalConnected ? "Очки XREAL" : "Экран iPhone"
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Загрузка

    func load(url: URL, title: String) {
        clearQueue()
        start(url: url, title: title)
    }

    private func start(url: URL, title: String) {
        self.title = title
        self.position = 0
        self.duration = 0
        self.currentURL = url
        leaveEmbedded()
        mode = .video
        StageHost.shared.show(.video)

        let item = AVPlayerItem(url: url)
        applyPictureSettings(to: item, url: url)
        observeStatus(of: item)
        player.replaceCurrentItem(with: item)
        play()
    }

    // MARK: - Серии

    func play(_ newQueue: EpisodeQueue) {
        saveProgress()
        queue = newQueue
        startCurrentEpisode()
    }

    /// Возвращает false, если в эту сторону серий больше нет.
    @discardableResult
    func stepEpisode(by step: Int) -> Bool {
        guard let index = queue?.index,
              queue?.episodes.indices.contains(index + step) == true
        else { return false }
        saveProgress()
        queue?.index = index + step
        startCurrentEpisode()
        return true
    }

    private func startCurrentEpisode() {
        guard let queue = queue, let best = queue.current.candidates.first else { return }
        updateTrackCommands()

        let record = AnimeLibrary.shared.record(for: queue.card.animeId)
        if let record = record, record.episodeID == queue.current.id, !record.isFinished {
            pendingStart = record.position
        } else {
            pendingStart = 0
        }
        let title = "\(queue.card.title) — \(queue.current.title)"
        if queue.source.isEmbedded {
            startEmbedded(url: best, title: title)
            return
        }
        fallbackURLs = Array(queue.current.candidates.dropFirst())
        holdBackground()
        start(url: best, title: title)
    }

    // MARK: - Серии во встроенном плеере Kodik

    private func startEmbedded(url: URL, title: String) {
        // Сначала флаг: пауза AVPlayer ниже не должна сойти за паузу серии.
        embedded = true
        embeddedNote = "Загружается плеер Kodik"
        fallbackURLs = []
        currentURL = nil
        lastEmbeddedSeek = .distantPast
        player.pause()
        player.replaceCurrentItem(with: nil)
        self.title = title
        position = 0
        duration = 0
        isPlaying = false
        mode = .web
        StageHost.shared.show(.web)
        StageHost.shared.loadKodik(url)
        updateIdleTimer()
        refreshNowPlaying()
    }

    private func leaveEmbedded() {
        guard embedded else { return }
        embedded = false
        embeddedNote = nil
        isPlaying = false
        StageHost.shared.closeKodik()
    }

    func handleKodik(_ key: String, value: Double?) {
        guard embedded else { return }
        switch key {
        case "player-rendered":
            embeddedNote = "Плеер Kodik открыт. Перед серией бывает реклама"
        case "kodik_player_duration_update":
            if let value, value.isFinite, value > 0 { duration = value }
        case "kodik_player_time_update":
            if let value, value.isFinite { embeddedTime(value) }
        case "kodik_player_play":
            isPlaying = true
            refreshNowPlaying()
        case "kodik_player_pause":
            isPlaying = false
            refreshNowPlaying()
            saveProgress()
        case "kodik_player_video_ended":
            guard duration > 0, position > duration * 0.8 else { return }
            episodeFinished()
        default:
            break
        }
    }

    private func embeddedTime(_ seconds: Double) {
        embeddedNote = nil
        if let start = pendingStart {
            if start > 1, seconds < start - 10 {
                // Плеер глотает перемотку, пока не прогрузился, — повторяем.
                if Date().timeIntervalSince(lastEmbeddedSeek) > 3 {
                    lastEmbeddedSeek = Date()
                    StageHost.shared.kodikSeek(to: start)
                }
                return
            }
            pendingStart = nil
        }
        position = seconds
        refreshNowPlaying()
        if Date().timeIntervalSince(lastProgressSave) > 5 { saveProgress(urgent: false) }
    }

    /// Между сериями звука нет, и заблокированный телефон успел бы усыпить
    /// приложение раньше, чем загрузится следующая.
    private func holdBackground() {
        releaseBackground()
        switchTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            self?.releaseBackground()
        }
    }

    private func releaseBackground() {
        guard switchTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(switchTask)
        switchTask = .invalid
    }

    private func episodeFinished() {
        guard queue != nil else { return }
        saveProgress(finished: true)
        stepEpisode(by: 1)
    }

    private func clearQueue() {
        saveProgress()
        queue = nil
        pendingStart = nil
        fallbackURLs = []
        updateTrackCommands()
    }

    private func saveProgress(finished: Bool = false, urgent: Bool = true) {
        guard mode == .video || embedded, let queue = queue, pendingStart == nil, duration > 0 else { return }
        lastProgressSave = Date()
        let record = WatchRecord(
            card: queue.card,
            source: queue.source,
            episodeID: queue.current.id,
            episodeTitle: queue.current.title,
            position: finished ? duration : position,
            duration: duration
        )
        AnimeLibrary.shared.note(record)
        report(record, of: queue, urgent: urgent)
    }

    /// То же место — в аккаунт AniNet, если в него вошли.
    private func report(_ record: WatchRecord, of queue: EpisodeQueue, urgent: Bool) {
        // Последняя серия всего тайтла, а не последняя из вышедших.
        let titleDone = record.isFinished && !queue.hasNext
            && (queue.card.episodes ?? 0) > 0
            && Double(queue.current.id) == Double(queue.card.episodes ?? 0)
        let progress = queue.current.remoteID.map {
            AniNetAccount.Progress(
                animeId: queue.card.animeId,
                episodeId: $0,
                label: "\(queue.card.title), \(queue.current.title)",
                stopped: Int(record.position),
                length: Int(record.duration),
                finished: record.isFinished,
                date: Date()
            )
        }
        Task { @MainActor in
            if let progress { AniNetAccount.shared.report(progress, urgent: urgent) }
            if titleDone { AniNetAccount.shared.reportFinished(queue.card) }
        }
    }

    private func observeStatus(of item: AVPlayerItem) {
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self, item === self.player.currentItem, self.queue != nil else { return }
                switch item.status {
                case .readyToPlay: self.applyPendingStart(to: item)
                case .failed:      self.tryNextQuality(after: item.error)
                default:           break
                }
            }
        }
    }

    private func applyPendingStart(to item: AVPlayerItem) {
        guard let start = pendingStart else { return }
        guard start > 1 else {
            pendingStart = nil
            return
        }
        item.seek(to: CMTime(seconds: start, preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, item === self.player.currentItem else { return }
                self.pendingStart = nil
            }
        }
    }

    /// HD-версия серии иногда числится в списке, но файла на сервере нет.
    private func tryNextQuality(after error: Error?) {
        guard !fallbackURLs.isEmpty else {
            NSLog("GlassPlayer: серия не открылась — \(error?.localizedDescription ?? "без описания")")
            releaseBackground()
            player.pause()
            title = "Серия не открылась — попробуй другую озвучку"
            return
        }
        // Если поток оборвался посреди серии, продолжаем с того же места.
        if pendingStart == nil { pendingStart = position }
        start(url: fallbackURLs.removeFirst(), title: title)
    }

    // MARK: - Качество и цвет

    /// Снимаем ограничения iOS на качество потока и, для локальных файлов,
    /// вешаем цветокоррекцию через Core Image.
    private func applyPictureSettings(to item: AVPlayerItem, url: URL) {
        let settings = Settings.shared

        if settings.unlockQuality {
            // По умолчанию iOS занижает битрейт и разрешение — особенно
            // когда картинка идёт на внешний дисплей. Просим максимум.
            item.preferredPeakBitRate = 0
            item.preferredPeakBitRateForExpensiveNetworks = 0
            item.preferredMaximumResolution = .zero
            item.preferredMaximumResolutionForExpensiveNetworks = .zero
        }

        lastColourSignature = Self.colourSignature(settings)

        guard url.isFileURL, settings.hasColorAdjustments else {
            item.videoComposition = nil
            return
        }

        let brightness = Float(settings.brightness)
        let contrast = Float(settings.contrast)
        let saturation = Float(settings.saturation)
        let sharpness = Float(settings.sharpness)
        let context = CIContext(options: [.useSoftwareRenderer: false])

        item.videoComposition = AVVideoComposition(
            asset: item.asset,
            applyingCIFiltersWithHandler: { request in
                var image = request.sourceImage

                if let colour = CIFilter(name: "CIColorControls") {
                    colour.setValue(image, forKey: kCIInputImageKey)
                    colour.setValue(brightness, forKey: kCIInputBrightnessKey)
                    colour.setValue(contrast, forKey: kCIInputContrastKey)
                    colour.setValue(saturation, forKey: kCIInputSaturationKey)
                    image = colour.outputImage ?? image
                }

                if sharpness > 0.001, let sharpen = CIFilter(name: "CISharpenLuminance") {
                    sharpen.setValue(image, forKey: kCIInputImageKey)
                    sharpen.setValue(sharpness, forKey: kCIInputSharpnessKey)
                    image = sharpen.outputImage ?? image
                }

                request.finish(
                    with: image.cropped(to: request.sourceImage.extent),
                    context: context
                )
            }
        )
    }

    private static func colourSignature(_ settings: Settings) -> String {
        "\(settings.brightness)|\(settings.contrast)|\(settings.saturation)|\(settings.sharpness)|\(settings.unlockQuality)"
    }

    /// Цвет поменяли на ходу. Пересобрать элемент — единственный способ
    /// подменить видеокомпозицию, поэтому делаем это аккуратно и с сохранением позиции.
    private func reapplyPictureSettings() {
        guard mode == .video,
              let url = currentURL,
              url.isFileURL,
              player.currentItem != nil,
              lastColourSignature != Self.colourSignature(Settings.shared)
        else { return }

        let wasPlaying = isPlaying
        let time = player.currentTime()

        let item = AVPlayerItem(url: url)
        applyPictureSettings(to: item, url: url)
        player.replaceCurrentItem(with: item)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        if wasPlaying { player.play() }
    }

    func openWeb(_ url: URL, title: String, desktop: Bool = false) {
        clearQueue()
        leaveEmbedded()
        player.pause()
        self.title = title
        mode = .web
        StageHost.shared.show(.web)
        StageHost.shared.loadWeb(url, desktop: desktop)
        UIApplication.shared.isIdleTimerDisabled = true
        refreshNowPlaying()
    }

    // MARK: - Транспорт

    func play() {
        if embedded {
            StageHost.shared.kodik("play")
        } else if mode == .web {
            StageHost.shared.webPlay()
        } else {
            player.play()
        }
    }

    func pause() {
        if embedded {
            StageHost.shared.kodik("pause")
        } else if mode == .web {
            StageHost.shared.webPause()
        } else {
            player.pause()
        }
    }

    func togglePlayPause() {
        if embedded {
            isPlaying ? pause() : play()
        } else if mode == .web {
            StageHost.shared.webToggle()
        } else {
            isPlaying ? player.pause() : player.play()
        }
    }

    func seek(by delta: Double) {
        if embedded {
            guard duration > 0 else { return }
            seek(to: min(max(0, position + delta), duration - 1))
            return
        }
        if mode == .web {
            StageHost.shared.webSeek(by: delta)
            return
        }
        guard player.currentItem != nil else { return }
        let target = max(0, position + delta)
        seek(to: duration > 0 ? min(target, duration - 0.5) : target)
    }

    func seek(to seconds: Double) {
        if embedded {
            guard duration > 0 else { return }
            pendingStart = nil
            position = seconds
            StageHost.shared.kodikSeek(to: seconds)
            return
        }
        guard player.currentItem != nil else { return }
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    // MARK: - Внешний дисплей и гашение экрана

    /// Вызывается делегатом сцены, то есть всегда с главного потока.
    /// Синхронно — иначе SwiftUI успеет перерисовать StageView и утащить
    /// контейнер обратно на телефон прямо после подключения очков.
    func setExternalConnected(_ connected: Bool) {
        externalConnected = connected
        if !connected {
            // Очки отключили — возвращаем яркость на телефон.
            setDimmed(false)
        }
        refreshNowPlaying()
    }

    /// Публичного API «выключить экран» в iOS нет.
    /// Рабочий приём — нулевая яркость плюс полностью чёрный интерфейс:
    /// на OLED-экранах iPhone это почти не потребляет энергии,
    /// а приложение остаётся активным, поэтому видео на очках не прерывается.
    func setDimmed(_ on: Bool) {
        if on {
            guard !dimmed else { return }
            savedBrightness = UIScreen.main.brightness
            UIScreen.main.brightness = 0.0
        } else {
            guard dimmed else { return }
            UIScreen.main.brightness = savedBrightness
        }
        dimmed = on
        updateIdleTimer()
    }
}
