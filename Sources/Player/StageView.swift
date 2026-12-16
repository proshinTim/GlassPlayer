import SwiftUI
import UIKit

/// Обёртка SwiftUI вокруг общей сцены: пока очки не подключены,
/// картинка живёт прямо здесь, на экране телефона.
struct StageView: UIViewRepresentable {

    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.backgroundColor = .black
        return holder
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        StageHost.shared.registerFallback(uiView)
    }
}
