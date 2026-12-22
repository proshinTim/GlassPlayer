import SwiftUI

struct RemoteView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @EnvironmentObject private var settings: Settings
    @ObservedObject private var stage = StageHost.shared

    @State private var typing = false
    @State private var typedText = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                VStack(spacing: 14) {
                    header

                    if engine.embedded {
                        if let note = engine.embeddedNote {
                            Text(note)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        } else {
                            scrubber
                        }
                        // Нажать кнопку в самом плеере: пропуск рекламы, качество.
                        TrackpadSurface()
                            .frame(maxHeight: .infinity)
                    } else if engine.mode == .web {
                        if stage.popupOpen { popupBanner }
                        TrackpadSurface()
                            .frame(maxHeight: .infinity)
                        webToolbar
                    } else {
                        if engine.duration > 0 || engine.mode == .video {
                            scrubber
                        }
                        Spacer(minLength: 0)
                    }

                    transport

                    dimButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 14)
            }
            .navigationTitle("Пульт")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $typing) {
                KeyboardSheet(text: $typedText)
            }
        }
    }

    // MARK: - Верх: картинка или компактный статус

    @ViewBuilder
    private var header: some View {
        if engine.externalConnected {
            HStack(spacing: 12) {
                Image(systemName: "eyeglasses")
                    .font(.system(size: 22, weight: .ultraLight))
                    .foregroundStyle(Theme.accent)

                VStack(alignment: .leading, spacing: 3) {
                    Text(engine.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text("Выведено на очки · \(settings.stereo.title)")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .card(cornerRadius: Theme.cornerSmall)
        } else {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                        .fill(Color.black)
                    StageView()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 1)
                )

                HStack(spacing: 6) {
                    Circle()
                        .fill(Theme.textTertiary)
                        .frame(width: 5, height: 5)
                    Text(engine.title)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Навигация по сайту

    /// Окно входа через Apple ID и подобные: видно, где ты,
    /// и чем его закрыть, не перезагружая сайт.
    private var popupBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.badge.key")
                .font(.system(size: 14, weight: .light))
                .foregroundStyle(Theme.accent)

            Text("Окно входа")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)

            Spacer(minLength: 0)

            Button("Обновить") { StageHost.shared.webReload() }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .buttonStyle(.plain)

            Button("Закрыть") { StageHost.shared.closePopup() }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .card(cornerRadius: Theme.cornerSmall)
    }

    private var webToolbar: some View {
        HStack(spacing: 0) {
            toolButton("chevron.left", "Назад") { StageHost.shared.webGoBack() }
            toolButton("house", "Домой") { StageHost.shared.webGoHome() }
            toolButton("arrow.clockwise", "Обновить") { StageHost.shared.webReload() }
            toolButton("scope", "Центр") { StageHost.shared.pointerCenter() }
            toolButton("arrow.up.left.and.arrow.down.right", "Экран") { StageHost.shared.toggleExpand() }
            toolButton("keyboard", "Ввод") {
                typedText = ""
                typing = true
            }
        }
        .padding(.vertical, 11)
        .card(cornerRadius: Theme.cornerSmall)
    }

    private func toolButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .light))
                Text(label)
                    .font(.system(size: 9))
            }
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Перемотка

    private var scrubber: some View {
        VStack(spacing: 9) {
            Scrubber(
                value: engine.position,
                total: engine.duration,
                onScrub: { engine.seek(to: $0) }
            )

            HStack {
                Text(Self.timeString(engine.position))
                Spacer()
                Text(engine.duration > 0 ? Self.timeString(engine.duration) : "эфир")
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(Theme.textTertiary)
        }
    }

    // MARK: - Транспорт

    private var transport: some View {
        HStack(spacing: engine.queue == nil ? 38 : 24) {
            if let queue = engine.queue {
                episodeButton("backward.end.fill", step: -1, enabled: queue.hasPrevious)
            }

            Button { engine.seek(by: -10) } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Theme.textPrimary)
            }

            Button { engine.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(Theme.surfaceRaised)
                    Circle().stroke(Theme.hairline, lineWidth: 1)
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.accent)
                        .offset(x: engine.isPlaying ? 0 : 2)
                }
                .frame(width: 70, height: 70)
            }

            Button { engine.seek(by: 10) } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Theme.textPrimary)
            }

            if let queue = engine.queue {
                episodeButton("forward.end.fill", step: 1, enabled: queue.hasNext)
            }
        }
        .buttonStyle(.plain)
    }

    private func episodeButton(_ icon: String, step: Int, enabled: Bool) -> some View {
        Button { engine.stepEpisode(by: step) } label: {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(enabled ? Theme.textPrimary : Theme.textTertiary)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
    }

    // MARK: - Гашение

    private var dimButton: some View {
        Button {
            engine.setDimmed(true)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 13))
                Text("Погасить экран")
                    .font(.system(size: 15, weight: .medium))
            }
            .foregroundStyle(engine.mode == .idle ? Theme.textTertiary : Theme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .card(cornerRadius: 15)
        }
        .buttonStyle(.plain)
        .disabled(engine.mode == .idle)
    }

    static func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}

// MARK: - Ввод текста в поле на странице

private struct KeyboardSheet: View {

    @Binding var text: String
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                VStack(spacing: 16) {
                    Text("Сначала наведи курсор на поле ввода и нажми на тачпаде — потом печатай здесь.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)

                    TextField(
                        "",
                        text: $text,
                        prompt: Text("Текст для страницы").foregroundColor(Theme.textTertiary)
                    )
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 15)
                    .card(cornerRadius: Theme.cornerSmall)
                    .onChange(of: text) { newValue in
                        StageHost.shared.typeIntoPage(newValue)
                    }

                    HStack(spacing: 10) {
                        actionButton("Стереть") {
                            text = ""
                            StageHost.shared.typeIntoPage("")
                        }
                        actionButton("Enter") {
                            StageHost.shared.typeIntoPage(text)
                            StageHost.shared.pressKey("Enter")
                            dismiss()
                        }
                    }

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Клавиатура")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
            .onAppear { focused = true }
        }
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .card(cornerRadius: Theme.cornerSmall)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Тонкая полоса перемотки

struct Scrubber: View {

    let value: Double
    let total: Double
    let onScrub: (Double) -> Void

    @State private var dragging = false
    @State private var dragValue: Double = 0

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let shown = dragging ? dragValue : value
            let ratio = total > 0 ? min(max(shown / total, 0), 1) : 0

            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.11))
                Capsule().fill(Theme.accent).frame(width: width * ratio)
            }
            .frame(height: dragging ? 7 : 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard total > 0 else { return }
                        dragging = true
                        dragValue = Double(min(max(gesture.location.x / width, 0), 1)) * total
                    }
                    .onEnded { _ in
                        guard total > 0 else { return }
                        onScrub(dragValue)
                        dragging = false
                    }
            )
            .animation(.easeOut(duration: 0.15), value: dragging)
        }
        .frame(height: 20)
    }
}
