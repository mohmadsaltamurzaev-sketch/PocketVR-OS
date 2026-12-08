import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let win = UIWindow(frame: UIScreen.main.bounds)
        win.rootViewController = SplashViewController()
        win.makeKeyAndVisible()
        self.window = win
        return true
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard ext == "ftvr" || ext == "nvr" else { return false }
        StoragePaths.ensureDirectoriesAndSeedAssets()
        let baseName = url.deletingPathExtension().lastPathComponent
        let dstName = ext == "nvr" ? "\(baseName).ftvr" : url.lastPathComponent
        let dst = StoragePaths.gamesDir.appendingPathComponent(dstName)
        _ = url.startAccessingSecurityScopedResource()
        defer { url.stopAccessingSecurityScopedResource() }
        try? FileManager.default.removeItem(at: dst)
        try? FileManager.default.copyItem(at: url, to: dst)
        if let vrVc = window?.rootViewController as? VrMainViewController {
            vrVc.launchNvrUrl(dst)
        }
        return true
    }
}
