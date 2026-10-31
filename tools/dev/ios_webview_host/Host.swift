import UIKit
import WebKit

#if !DEBUG || !targetEnvironment(simulator)
#error("This isolated preview host is Debug/iOS Simulator only.")
#endif

@main
@MainActor
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        precondition(Bundle.main.bundleIdentifier == "com.blubberandbyte.waddlewars.revenuecatwebdev")
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = PreviewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

@MainActor
final class PreviewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let entryURL = URL(string: "http://127.0.0.1:54620/")!
    private var webView: WKWebView!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.09, green: 0.20, blue: 0.28, alpha: 1)
        let configuration = WKWebViewConfiguration()
        // Default persistent WebKit storage belongs only to this isolated bundle.
        // No JS injection, purchase bridge, SDK dependency or native grant path.
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isInspectable = true
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        webView.load(URLRequest(url: entryURL))
    }

    private func isLocal(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "http" && url.host == "127.0.0.1" && url.port == 54620
            && url.user == nil && url.password == nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Existing same-origin shell and game iframe only. HTTPS SDK requests
        // remain controlled by the existing preview page's CSP, not this delegate.
        decisionHandler(isLocal(action.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if isLocal(action.request.url) { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        showFailure(code: (error as NSError).code)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showFailure(code: 0)
    }

    private func showFailure(code: Int) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Local preview unavailable",
            message: "Keep the local Test Store preview running. WebKit error \(code).",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Close", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reload", style: .default) { [weak self] _ in
            guard let self else { return }
            self.webView.load(URLRequest(url: self.entryURL))
        })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: "Waddle Web Test", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }
}
