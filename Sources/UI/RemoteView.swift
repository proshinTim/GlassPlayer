import SwiftUI

struct RemoteView: View {

    @EnvironmentObject private var engine: PlayerEngine

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    stage
                        .padding(.horizontal, 20)

                    titleBlock
                        .padding(.horizontal, 24)
                        .padding(.top, 26)

                    if engine.mode == .video {
                        scrubber
                            .padding(.horizontal, 24)
                            .padding(.top, 22)
                    }

                    Spacer(minLength: 20)

                    transport

                    Spacer(minLength: 24)

                    dimButton
                        .padding(.horizontal, 24)
                        .padding(.bottom, 18)
                }
                .padding(.top, 8)
            }
            .navigationTitle("Пульт")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Картинка

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .fill(Color.black)

            if engine.externalConnected {
                VStack(spacing: 12) {
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 34, weight: .ultraLight))
                    Text("На очках")
                        .font(.system(size: 13, weight: .medium))
                        .tracking(0.3)
                }
                .foregroundStyle(Theme.textSecondary)
            } else {
                StageView()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }

    // MARK: - Название и статус

    private var titleBlock: some View {
        VStack(spacing: 7) {
            Text(engine.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            HStack(spacing: 6) {
                Circle()
                    .fill(engine.externalConnected ? Theme.accent : Theme.textTertiary)
                    .frame(width: 5, height: 5)

                Text(engine.externalConnected ? "Внешний дисплей" : "Экран телефона")
                    .font(.system(size: 12))
                    .tracking(0.2)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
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
        HStack(spacing: 40) {
            Button { engine.seek(by: -10) } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Theme.textPrimary)
            }

            Button { engine.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(Theme.surfaceRaised)
                    Circle().stroke(Theme.hairline, lineWidth: 1)
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Theme.accent)
                        .offset(x: engine.isPlaying ? 0 : 2)
                }
                .frame(width: 78, height: 78)
            }

            Button { engine.seek(by: 10) } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .buttonStyle(.plain)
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
            .padding(.vertical, 16)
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

// MARK: - Тонкая полоса перемотки

private struct Scrubber: View {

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
