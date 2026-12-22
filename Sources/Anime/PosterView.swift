import SwiftUI
import UIKit

/// Постер с кэшем в памяти. AsyncImage здесь не годится: при быстрой прокрутке
/// сетки он отменяет загрузку и навсегда остаётся пустым.
struct PosterView: View {

    let card: AnimeCard
    var cornerRadius: CGFloat = Theme.cornerSmall

    @State private var image: UIImage?

    private static let cache: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 250
        return cache
    }()

    var body: some View {
        Theme.surface
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
            .task(id: card.animeId) { await load() }
    }

    private func load() async {
        let key = NSNumber(value: card.animeId)
        if let cached = Self.cache.object(forKey: key) {
            image = cached
            return
        }
        image = nil
        for url in card.posterURLs {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let full = UIImage(data: data)
            else { continue }
            // Уменьшаем сразу: сотня полноразмерных постеров съела бы память.
            let width: CGFloat = 400
            let size = CGSize(width: width, height: width * full.size.height / max(full.size.width, 1))
            let small = await full.byPreparingThumbnail(ofSize: size) ?? full
            Self.cache.setObject(small, forKey: key)
            if !Task.isCancelled { image = small }
            return
        }
    }
}
