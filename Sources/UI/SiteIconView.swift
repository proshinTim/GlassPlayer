import SwiftUI

/// Плитка сайта: иконка с самого сайта, а пока её нет — монограмма на цветном фоне.
struct SiteIconView: View {

    let app: WebApp
    var side: CGFloat = 64

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                .fill(app.tint.gradient)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(side * 0.14)
            } else {
                Text(app.monogram)
                    .font(.system(size: side * 0.36, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: side, height: side)
        .overlay(
            RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .task(id: app.host) {
            guard let host = app.host else { return }
            image = await IconCache.shared.icon(for: host)
        }
    }
}
