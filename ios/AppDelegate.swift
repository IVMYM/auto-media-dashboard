import UIKit
import WebKit

private let defaultServerURL = "http://100.88.189.65:3000"
private let serverURLKey = "FamilyCinema.ServerURL"

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = WatchViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class WatchViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, UIScrollViewDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
    private var webView: WKWebView!
    private var errorOverlay: UIView!
    private var errorLabel: UILabel!
    private var refreshControl: UIRefreshControl!
    private var loadingIndicator: UIActivityIndicatorView!

    private var serverURLString: String {
        get {
            if let override = ProcessInfo.processInfo.environment["FAMILY_CINEMA_SERVER_URL"]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !override.isEmpty {
                return override
            }
            if let argIndex = CommandLine.arguments.firstIndex(of: "-serverURL"),
               CommandLine.arguments.indices.contains(argIndex + 1) {
                let value = CommandLine.arguments[argIndex + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
            let saved = UserDefaults.standard.string(forKey: serverURLKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (saved?.isEmpty == false) ? saved! : defaultServerURL
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(cleaned.isEmpty ? defaultServerURL : cleaned, forKey: serverURLKey)
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override var prefersHomeIndicatorAutoHidden: Bool { false }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.043, green: 0.059, blue: 0.090, alpha: 1)
        setupWebView()
        setupErrorOverlay()
        setupGestures()
        loadWatchApp()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            promptServerURL()
        }
    }

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let nativeScript = WKUserScript(
            source: """
            window.__amdNativeApp = true;
            document.documentElement.classList.add('amd-native-app');
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(nativeScript)
        config.userContentController.add(self, name: "settings")

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = view.backgroundColor
        webView.scrollView.backgroundColor = view.backgroundColor
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.delegate = self

        refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1)
        refreshControl.addTarget(self, action: #selector(reloadPage), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        loadingIndicator = UIActivityIndicatorView(style: .large)
        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.color = UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1)
        loadingIndicator.hidesWhenStopped = true

        view.addSubview(webView)
        view.addSubview(loadingIndicator)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private func setupErrorOverlay() {
        errorOverlay = UIView()
        errorOverlay.translatesAutoresizingMaskIntoConstraints = false
        errorOverlay.backgroundColor = view.backgroundColor
        errorOverlay.isHidden = true

        let title = UILabel()
        title.text = "无法连接到家庭影院"
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.textColor = .white
        title.textAlignment = .center

        errorLabel = UILabel()
        errorLabel.font = .systemFont(ofSize: 14)
        errorLabel.textColor = UIColor(white: 0.72, alpha: 1)
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0

        let retry = UIButton(type: .system)
        retry.setTitle("重试连接", for: .normal)
        retry.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        retry.addTarget(self, action: #selector(reloadPage), for: .touchUpInside)

        let settings = UIButton(type: .system)
        settings.setTitle("修改服务器地址", for: .normal)
        settings.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        settings.addTarget(self, action: #selector(promptServerURL), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, errorLabel, retry, settings])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        errorOverlay.addSubview(stack)
        view.addSubview(errorOverlay)
        NSLayoutConstraint.activate([
            errorOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorOverlay.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: errorOverlay.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: errorOverlay.trailingAnchor, constant: -28),
        ])
    }

    private func setupGestures() {
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 1.1
        longPress.delegate = self
        longPress.cancelsTouchesInView = false
        webView.addGestureRecognizer(longPress)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "settings" {
            promptServerURL()
        }
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: view)
        if point.y < view.safeAreaInsets.top + 56 {
            promptServerURL()
        }
    }

    private func watchURL() -> URL? {
        guard var components = URLComponents(string: serverURLString) else { return nil }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        if path.isEmpty || path == "/" {
            components.path = "/watch"
        } else if !path.hasSuffix("/watch") {
            components.path = path + "/watch"
        }
        return components.url
    }

    private func loadWatchApp() {
        errorOverlay.isHidden = true
        guard let url = watchURL() else {
            showError("服务器地址格式无效：\(serverURLString)")
            return
        }
        loadingIndicator.startAnimating()
        let request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 15)
        webView.load(request)
    }

    private func showError(_ message: String) {
        loadingIndicator.stopAnimating()
        refreshControl.endRefreshing()
        errorLabel.text = "\(message)\n\n当前地址：\(serverURLString)\n请确认已连接 Tailscale，或服务器在线。摇一摇也可修改地址。"
        errorOverlay.isHidden = false
    }

    @objc private func reloadPage() {
        loadWatchApp()
    }

    @objc private func promptServerURL() {
        let alert = UIAlertController(
            title: "设置家庭影院服务器",
            message: "默认连接 Tailscale 地址 \(defaultServerURL)",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.text = self.serverURLString
            field.placeholder = defaultServerURL
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存并连接", style: .default, handler: { _ in
            self.serverURLString = alert.textFields?.first?.text ?? defaultServerURL
            self.loadWatchApp()
        }))
        present(alert, animated: true)
    }

    private func isInternalURL(_ url: URL) -> Bool {
        guard let base = URL(string: serverURLString) else { return false }
        let sameHost = url.host == base.host
        let samePort = (url.port ?? defaultPort(for: url)) == (base.port ?? defaultPort(for: base))
        return sameHost && samePort
    }

    private func defaultPort(for url: URL) -> Int {
        url.scheme == "https" ? 443 : 80
    }

    private func openExternally(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadingIndicator.stopAnimating()
        refreshControl.endRefreshing()
        errorOverlay.isHidden = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    private func handleLoadFailure(_ error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        showError(error.localizedDescription)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if url.scheme == "about" || url.scheme == "blob" {
            decisionHandler(.allow)
            return
        }
        if let scheme = url.scheme, scheme != "http", scheme != "https" {
            openExternally(url)
            decisionHandler(.cancel)
            return
        }
        if navigationAction.navigationType == .linkActivated, !isInternalURL(url) {
            openExternally(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if isInternalURL(url) {
                webView.load(URLRequest(url: url))
            } else {
                openExternally(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default, handler: { _ in completionHandler() }))
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: { _ in completionHandler(false) }))
        alert.addAction(UIAlertAction(title: "确定", style: .default, handler: { _ in completionHandler(true) }))
        present(alert, animated: true)
    }
}
