import SwiftUI

struct RemoteView: View {

    @EnvironmentObject private var engine: PlayerEngine
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    stage
                    statusRow
                    if engine.mode == .video { progress }
                    transport
                    dimButton
                    hint
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color.black)
            .navigationTitle("Пульт")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Картинка

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )

            if engine.externalConnected {
                VStack(spacing: 10) {
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 38, weight: .light))
                    Text("Картинка выведена на очки")
                        .font(.subheadline)
                    Text("Экран телефона можно гасить")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(Color.white.opacity(0.75))
            } else {
                StageView()
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: - Статус

    private var statusRow: some View {
        VStack(spacing: 6) {
            Text(engine.title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            HStack(spacing: 6) {
                Circle()
                    .fill(engine.externalConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(engine.externalConnected
                     ? "Внешний дисплей подключён"
                     : "Очки не найдены — играем на телефоне")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Перемотка

    private var progress: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { scrubbing ? scrubValue : engine.position },
                    set: { scrubValue = $0 }
                ),
                in: 0...max(engine.duration, 1),
                onEditingChanged: { editing in
                    scrubbing = editing
                    if !editing { engine.seek(to: scrubValue) }
                }
            )
            .tint(.orange)
            .disabled(engine.duration <= 0)

            HStack {
                Text(Self.timeString(scrubbing ? scrubValue : engine.position))
                Spacer()
                Text(engine.duration > 0 ? Self.timeString(engine.duration) : "прямой эфир")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Кнопки

    private var transport: some View {
        HStack(spacing: 34) {
            Button { engine.seek(by: -10) } label: {
                Image(systemName: "gobackward.10").font(.system(size: 30))
            }

            Button { engine.togglePlayPause() } label: {
                Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 62))
            }

            Button { engine.seek(by: 10) } label: {
                Image(systemName: "goforward.10").font(.system(size: 30))
            }
        }
        .foregroundStyle(.white)
        .padding(.top, 4)
    }

    private var dimButton: some View {
        Button {
            engine.setDimmed(true)
        } label: {
            Label("Погасить экран телефона", systemImage: "moon.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
        .disabled(engine.mode == .idle)
    }

    private var hint: some View {
        Text(engine.externalConnected
             ? "Кнопки наушников и Пункт управления тоже работают, пока экран погашен."
             : "Подключи очки кабелем USB-C — приложение само перенесёт картинку на них.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 2)
    }

    static func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
