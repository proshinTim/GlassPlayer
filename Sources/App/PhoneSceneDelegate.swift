import SwiftUI
import UIKit

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let root = UIHostingController(
            rootView: RootView()
                .environmentObject(PlayerEngine.shared)
                .environmentObject(MediaStore.shared)
                .environmentObject(Settings.shared)
        )
        root.overrideUserInterfaceStyle = .dark

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = root
        window.backgroundColor = .black
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Возвращаем яркость, чтобы не оставить телефон «мёртвым» после выхода.
        PlayerEngine.shared.setDimmed(false)
    }
}
