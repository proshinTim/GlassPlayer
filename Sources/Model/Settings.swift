import Combine
import CoreGraphics
import Foundation

/// Как выводить кадр на очки.
enum StereoMode: String, Codable, CaseIterable, Identifiable {
    /// Обычное 2D. Очки должны быть в 2D-режиме.
    case flat
    /// Контент уже side-by-side (3D-рип). Отдаём кадр целиком, без полей.
    /// Очки переключи в 3D-режим — они сами разведут половины по глазам.
    case sbsSource
    /// 2D-контент, продублированный в обе половины.
    /// Для тех, кто держит очки в 3D-режиме постоянно и не хочет переключать.
    case duplicate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flat:      return "2D"
        case .sbsSource: return "3D (SBS)"
        case .duplicate: return "2D → SBS"
        }
    }

    var detail: String {
        switch self {
        case .flat:
            return "Обычное видео. Очки — в 2D-режиме."
        case .sbsSource:
            return "Для 3D-рипов side-by-side. Кадр отдаётся целиком, очки переключи в 3D."
        case .duplicate:
            return "Обычное видео дублируется в обе половины — чтобы не выходить из 3D-режима очков."
        }
    }
}

final class Settings: ObservableObject {

    static let shared = Settings()

    // MARK: - Картинка

    @Published var stereo: StereoMode = .flat { didSet { save(); notify() } }

    /// Масштаб кадра. Меньше единицы — картинка компактнее, удобнее для угла обзора очков.
    @Published var zoom: Double = 1.0 { didSet { save(); notify() } }
    /// Сдвиг кадра в долях экрана, чтобы скомпенсировать посадку очков.
    @Published var offsetX: Double = 0 { didSet { save(); notify() } }
    @Published var offsetY: Double = 0 { didSet { save(); notify() } }

    // MARK: - Цвет (только для локальных файлов)

    @Published var brightness: Double = 0 { didSet { save(); notify() } }   // -0.3…0.3
    @Published var contrast: Double = 1.0 { didSet { save(); notify() } }   // 0.7…1.6
    @Published var saturation: Double = 1.0 { didSet { save(); notify() } } // 0…2
    @Published var sharpness: Double = 0 { didSet { save(); notify() } }    // 0…1.2

    // MARK: - Качество

    /// Снимать ограничения iOS на битрейт и разрешение потока.
    @Published var unlockQuality: Bool = true { didSet { save() } }

    /// Отдать вывод на внешний экран самой iOS: только так видео может
    /// пережить блокировку телефона. Масштаб и стереорежимы при этом не действуют.
    @Published var playWhenLocked: Bool = false { didSet { save() } }

    /// Принудительная тёмная тема для сайтов, у которых своей нет.
    @Published var webDarkMode: Bool = false { didSet { save(); notify() } }

    // MARK: - Тачпад

    @Published var pointerSpeed: Double = 1.6 { didSet { save() } }
    @Published var naturalScroll: Bool = true { didSet { save() } }

    /// Шлёт сигнал сцене, что пора пересчитать геометрию.
    let geometryChanged = PassthroughSubject<Void, Never>()

    var hasColorAdjustments: Bool {
        abs(brightness) > 0.001
            || abs(contrast - 1.0) > 0.001
            || abs(saturation - 1.0) > 0.001
            || sharpness > 0.001
    }

    func resetPicture() {
        zoom = 1.0
        offsetX = 0
        offsetY = 0
        brightness = 0
        contrast = 1.0
        saturation = 1.0
        sharpness = 0
    }

    var offset: CGPoint { CGPoint(x: offsetX, y: offsetY) }

    // MARK: - Хранение

    private var loading = false
    private let key = "glassplayer.settings.v1"

    private struct Snapshot: Codable {
        var stereo: StereoMode
        var zoom: Double
        var offsetX: Double
        var offsetY: Double
        var brightness: Double
        var contrast: Double
        var saturation: Double
        var sharpness: Double
        var unlockQuality: Bool
        var webDarkMode: Bool?
        var playWhenLocked: Bool?
        var pointerSpeed: Double
        var naturalScroll: Bool
    }

    private init() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }

        loading = true
        stereo = snapshot.stereo
        zoom = snapshot.zoom
        offsetX = snapshot.offsetX
        offsetY = snapshot.offsetY
        brightness = snapshot.brightness
        contrast = snapshot.contrast
        saturation = snapshot.saturation
        sharpness = snapshot.sharpness
        unlockQuality = snapshot.unlockQuality
        webDarkMode = snapshot.webDarkMode ?? false
        playWhenLocked = snapshot.playWhenLocked ?? false
        pointerSpeed = snapshot.pointerSpeed
        naturalScroll = snapshot.naturalScroll
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let snapshot = Snapshot(
            stereo: stereo,
            zoom: zoom,
            offsetX: offsetX,
            offsetY: offsetY,
            brightness: brightness,
            contrast: contrast,
            saturation: saturation,
            sharpness: sharpness,
            unlockQuality: unlockQuality,
            webDarkMode: webDarkMode,
            playWhenLocked: playWhenLocked,
            pointerSpeed: pointerSpeed,
            naturalScroll: naturalScroll
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func notify() {
        guard !loading else { return }
        geometryChanged.send()
    }
}
