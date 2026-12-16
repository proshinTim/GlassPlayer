import AVFoundation
import Combine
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

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var savedBrightness: CGFloat = 0.5

    private override init() {
        super.init()

        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = false   // выводим сами, через внешнюю сцену

        configureAudioSession()
        configureRemoteCommands()

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            let seconds = time.seconds
            self.position = seconds.isFinite ? seconds : 0
            if let itemDuration = self.player.currentItem?.duration.seconds,
               itemDuration.isFinite, itemDuration > 0 {
                self.duration = itemDuration
            }
            self.refreshNowPlaying()
        }

        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPlaying = (player.timeControlStatus == .playing)
                UIApplication.shared.isIdleTimerDisabled = self.isPlaying || self.mode == .web
                self.refreshNowPlaying()
            }
        }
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
        self.title = title
        self.position = 0
        self.duration = 0
        mode = .video
        StageHost.shared.show(.video)
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        play()
    }

    func openWeb(_ url: URL, title: String, desktop: Bool = false) {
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
        if mode == .web {
            StageHost.shared.webPlay()
        } else {
            player.play()
        }
    }

    func pause() {
        if mode == .web {
            StageHost.shared.webPause()
        } else {
            player.pause()
        }
    }

    func togglePlayPause() {
        if mode == .web {
            StageHost.shared.webToggle()
        } else {
            isPlaying ? player.pause() : player.play()
        }
    }

    func seek(by delta: Double) {
        if mode == .web {
            StageHost.shared.webSeek(by: delta)
            return
        }
        guard player.currentItem != nil else { return }
        let target = max(0, position + delta)
        seek(to: duration > 0 ? min(target, duration - 0.5) : target)
    }

    func seek(to seconds: Double) {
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
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            guard dimmed else { return }
            UIScreen.main.brightness = savedBrightness
        }
        dimmed = on
    }
}
