import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        Theme.applyAppearance()

        // Прогреваем синглтоны до появления сцен.
        _ = Settings.shared
        _ = PlayerEngine.shared
        _ = StageHost.shared
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {

        // Сравниваем по rawValue: написание Swift-кейса различается между версиями SDK,
        // а строка роли стабильна.
        let role = connectingSceneSession.role.rawValue
        if role == "UIWindowSceneSessionRoleExternalDisplayNonInteractive"
            || role == "UIWindowSceneSessionRoleExternalDisplay" {
            let config = UISceneConfiguration(name: "External", sessionRole: connectingSceneSession.role)
            config.delegateClass = ExternalSceneDelegate.self
            return config
        }

        let config = UISceneConfiguration(name: "Phone", sessionRole: connectingSceneSession.role)
        config.delegateClass = PhoneSceneDelegate.self
        return config
    }
}
