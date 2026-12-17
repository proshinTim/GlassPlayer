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

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var savedBrightness: CGFloat = 0.5
    private var currentURL: URL?
    private var lastColourSignature = ""
    private var cancellables = Set<AnyCancellable>()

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
        self.currentURL = url
        mode = .video
        StageHost.shared.show(.video)

        let item = AVPlayerItem(url: url)
        applyPictureSettings(to: item, url: url)
        player.replaceCurrentItem(with: item)
        play()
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
