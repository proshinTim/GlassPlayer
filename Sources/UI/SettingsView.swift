import SwiftUI

struct SettingsView: View {

    @EnvironmentObject private var settings: Settings
    @EnvironmentObject private var engine: PlayerEngine

    @State private var browsing = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 26) {
                        AccountSection()
                        stereoSection
                        geometrySection
                        colorSection
                        lockSection
                        qualitySection
                        sitesSection
                        trackpadSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $browsing) {
                PhoneBrowserView(start: nil)
            }
        }
    }

    // MARK: - Режим вывода

    private var stereoSection: some View {
        VStack(spacing: 10) {
            SectionLabel("Режим вывода")

            VStack(spacing: 0) {
                ForEach(Array(StereoMode.allCases.enumerated()), id: \.element.id) { index, mode in
                    Button {
                        settings.stereo = mode
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: settings.stereo == mode ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 17, weight: .light))
                                .foregroundStyle(settings.stereo == mode ? Theme.accent : Theme.textTertiary)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(mode.title)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(mode.detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineSpacing(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < StereoMode.allCases.count - 1 {
                        Divider().overlay(Theme.hairline).padding(.leading, 44)
                    }
                }
            }
            .card()
        }
    }

    // MARK: - Геометрия

    private var geometrySection: some View {
        VStack(spacing: 10) {
            HStack {
                SectionLabel("Размер и положение")
                Button("Сбросить") { settings.resetPicture() }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                sliderRow(
                    "Масштаб",
                    value: $settings.zoom,
                    range: 0.4...1.0,
                    format: { String(format: "%.0f %%", $0 * 100) }
                )
                Divider().overlay(Theme.hairline).padding(.leading, 15)
                sliderRow(
                    "Сдвиг по горизонтали",
                    value: $settings.offsetX,
                    range: -0.25...0.25,
                    format: { String(format: "%+.0f %%", $0 * 100) }
                )
                Divider().overlay(Theme.hairline).padding(.leading, 15)
                sliderRow(
                    "Сдвиг по вертикали",
                    value: $settings.offsetY,
                    range: -0.25...0.25,
                    format: { String(format: "%+.0f %%", $0 * 100) }
                )
            }
            .card()

            hint("Уменьшай масштаб, если края кадра не помещаются в поле зрения очков. Сдвиг компенсирует посадку оправы.")
        }
    }

    // MARK: - Цвет

    private var colorSection: some View {
        VStack(spacing: 10) {
            SectionLabel("Цвет и резкость")

            VStack(spacing: 0) {
                sliderRow(
                    "Яркость",
                    value: $settings.brightness,
                    range: -0.3...0.3,
                    format: { String(format: "%+.2f", $0) }
                )
                Divider().overlay(Theme.hairline).padding(.leading, 15)
                sliderRow(
                    "Контраст",
                    value: $settings.contrast,
                    range: 0.7...1.6,
                    format: { String(format: "%.2f", $0) }
                )
                Divider().overlay(Theme.hairline).padding(.leading, 15)
                sliderRow(
                    "Насыщенность",
                    value: $settings.saturation,
                    range: 0...2,
                    format: { String(format: "%.2f", $0) }
                )
                Divider().overlay(Theme.hairline).padding(.leading, 15)
                sliderRow(
                    "Резкость",
                    value: $settings.sharpness,
                    range: 0...1.2,
                    format: { String(format: "%.2f", $0) }
                )
            }
            .card()

            hint("Работает для видео из «Файлов» и прямых ссылок на файл. На HLS-потоки и страницы в браузере не влияет — там кадр рисует система, вмешаться в него нельзя.")
        }
    }

    // MARK: - Качество

    private var lockSection: some View {
        VStack(spacing: 10) {
            SectionLabel("Блокировка телефона")

            VStack(spacing: 0) {
                Toggle(isOn: $settings.playWhenLocked) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Играть при заблокированном телефоне")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Аниме, файлы и ссылки. На сайты не действует")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
            }
            .card()

            hint("Видео на очки выводит сама iOS, поэтому режимы 3D, размер и сдвиг картинки не действуют. Продолжится ли картинка после блокировки, зависит от версии iOS. Если пропадает — выключи и пользуйся кнопкой «Погасить экран».")
        }
    }

    private var qualitySection: some View {
        VStack(spacing: 10) {
            SectionLabel("Качество")

            VStack(spacing: 0) {
                Toggle(isOn: $settings.unlockQuality) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Снять ограничения потока")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Запрещает iOS экономить трафик и резать разрешение")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
            }
            .card()

            hint("По умолчанию iOS сама занижает битрейт и разрешение HLS-потоков, особенно при выводе на внешний экран. С этим переключателем плеер просит максимум, который отдаёт источник. Выше исходника качество не поднимется — апскейла здесь нет, он требует нейросети и съедает батарею быстрее, чем даёт выигрыш.")
        }
    }

    // MARK: - Тачпад

    private var sitesSection: some View {
        VStack(spacing: 10) {
            SectionLabel("Сайты")

            VStack(spacing: 0) {
                Toggle(isOn: $settings.webDarkMode) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Тёмная тема принудительно")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Затемняет сайты, у которых своей тёмной темы нет")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
            }
            .card()

            VStack(spacing: 0) {
                Button {
                    browsing = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "globe")
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Браузер на телефоне")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                            Text("Войти в аккаунты пальцем, без тачпада")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }

                        Spacer(minLength: 0)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .card()

            hint("Вход, сделанный в браузере на телефоне, действует и на очках — хранилище сессий общее. Паролей он не хранит, их подставляет связка ключей iOS.")

            hint("Страница инвертируется, а картинки и видео возвращаются в исходный вид. На ярких сайтах вроде ВКонтакте это заметно щадит глаза в очках. Если где-то поплыли цвета — выключи.")
        }
    }

    private var trackpadSection: some View {
        VStack(spacing: 10) {
            SectionLabel("Тачпад")

            VStack(spacing: 0) {
                sliderRow(
                    "Скорость курсора",
                    value: $settings.pointerSpeed,
                    range: 0.6...3.5,
                    format: { String(format: "%.1f×", $0) }
                )
                Divider().overlay(Theme.hairline).padding(.leading, 15)
                Toggle(isOn: $settings.naturalScroll) {
                    Text("Естественная прокрутка")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.accent)
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
            }
            .card()
        }
    }

    // MARK: - Детали

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: @escaping (Double) -> String
    ) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(format(value.wrappedValue))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            Slider(value: value, in: range)
                .tint(Theme.accent)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.textTertiary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}
