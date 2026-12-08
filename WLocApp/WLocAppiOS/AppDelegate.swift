import IQKeyboardManagerSwift
import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private weak var mapController: WLocMapViewController?
    private var pendingDeepLinkURL: URL?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        IQKeyboardManager.shared.enable = true
        AppWLocUtils.debugLog("\(AppWLocConfig.displayName) App 启动签名信息 \(AppWLocConfig.signingDiagnostics)")

        let window = UIWindow(frame: UIScreen.main.bounds)
        self.window = window
        // 先走卡密校验：未激活只显示激活页，绝不进主界面。
        showLicenseGate()
        window.makeKeyAndVisible()

        if let url = launchOptions?[.url] as? URL {
            // 激活通过后再交给地图页处理，避免未激活时先打开主界面。
            pendingDeepLinkURL = url
        }
        return true
    }

    /// 卡密入口：显示激活页并在后台校验本地 token，通过后自动切主界面。
    func showLicenseGate() {
        let activation = WLocLicenseActivationViewController()
        activation.onActivated = { [weak self] in self?.showMainInterface() }
        window?.rootViewController = activation
        activation.startVerification()
    }

    private func showMainInterface() {
        let controller = WLocMapViewController()
        mapController = controller
        window?.rootViewController = UINavigationController(rootViewController: controller)
        if let url = pendingDeepLinkURL {
            pendingDeepLinkURL = nil
            controller.handleDeepLink(url)
        }
    }

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        guard let mapController else {
            // 未激活时先存下链接，激活通过后在 showMainInterface 里再处理。
            pendingDeepLinkURL = url
            return false
        }
        return mapController.handleDeepLink(url)
    }

    func applicationWillTerminate(_ application: UIApplication) {
//        mapController?.disconnectVPNForAppTermination()
    }
}
