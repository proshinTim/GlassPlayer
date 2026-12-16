import UIKit

/// Сцена, которая живёт на внешнем дисплее (очки XREAL по USB-C DisplayPort).
/// Именно наличие такой сцены позволяет гасить экран телефона, не прерывая видео:
/// это не зеркалирование, а отдельное окно приложения.
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let controller = ExternalRootController()

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = controller
        window.backgroundColor = .black
        window.isHidden = false
        self.window = window

        // Сначала поднимаем флаг, потом переносим сцену: порядок важен,
        // иначе StageView на телефоне успеет перехватить контейнер обратно.
        PlayerEngine.shared.setExternalConnected(true)
        StageHost.shared.attach(to: controller.stageContainer)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        StageHost.shared.detach()
        PlayerEngine.shared.setExternalConnected(false)
        window = nil
    }
}

private final class ExternalRootController: UIViewController {

    let stageContainer = UIView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        stageContainer.backgroundColor = .black
        stageContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stageContainer)
        NSLayoutConstraint.activate([
            stageContainer.topAnchor.constraint(equalTo: view.topAnchor),
            stageContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stageContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}
