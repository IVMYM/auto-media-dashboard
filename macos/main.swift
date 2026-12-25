import Cocoa
import WebKit

private let defaultServerURL = "http://127.0.0.1:3000"
private let serverURLKey = "AutoMediaDashboard.ServerURL"

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var statusItem: NSStatusItem!
    private var errorOverlay: NSView!
    private var errorLabel: NSTextField!

    private var serverURLString: String {
        get {
            let saved = UserDefaults.standard.string(forKey: serverURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (saved?.isEmpty == false) ? saved! : defaultServerURL
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(cleaned.isEmpty ? defaultServerURL : cleaned, forKey: serverURLKey)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        setupWindow()
        loadDashboard()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // MARK: - Window & WebView

    private func setupWindow() {
        let contentRect = NSRect(x: 0, y: 0, width: 1320, height: 840)
        window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Auto Media Dashboard"
        window.minSize = NSSize(width: 420, height: 560)
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedRed: 0.043, green: 0.059, blue: 0.090, alpha: 1.0)
        window.setFrameAutosaveName("AutoMediaDashboardMainWindow")

        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.websiteDataStore = WKWebsiteDataStore.default()

        // Inject native clipboard bridge fallback for HTTP origins
        let clipScript = WKUserScript(
            source: """
            (function() {
              if (!window.__amdNativeClip) {
                window.__amdNativeClip = true;
                var origWrite = navigator.clipboard && navigator.clipboard.writeText
                  ? navigator.clipboard.writeText.bind(navigator.clipboard)
                  : null;
                if (!navigator.clipboard) {
                  Object.defineProperty(navigator, 'clipboard', { value: {}, configurable: true });
                }
                navigator.clipboard.writeText = function(text) {
                  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.clipboard) {
                    window.webkit.messageHandlers.clipboard.postMessage(String(text));
                    return Promise.resolve();
                  }
                  if (origWrite) return origWrite(text);
                  return Promise.reject(new Error('Clipboard unavailable'));
                };
              }
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(clipScript)
        config.userContentController.add(ClipboardHandler(), name: "clipboard")

        webView = WKWebView(frame: contentRect, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.autoresizingMask = [.width, .height]
        webView.allowsBackForwardNavigationGestures = true
        webView.setValue(false, forKey: "drawsBackground")

        let container = NSView(frame: contentRect)
        container.autoresizingMask = [.width, .height]
        container.addSubview(webView)
        setupErrorOverlay(in: container)

        window.contentView = container
        window.makeKeyAndOrderFront(nil)
    }

    private func setupErrorOverlay(in parent: NSView) {
        errorOverlay = NSView(frame: parent.bounds)
        errorOverlay.autoresizingMask = [.width, .height]
        errorOverlay.wantsLayer = true
        errorOverlay.layer?.backgroundColor = NSColor(calibratedRed: 0.043, green: 0.059, blue: 0.090, alpha: 1.0).cgColor
        errorOverlay.isHidden = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "无法连接到控制台")
        title.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        title.textColor = .white

        errorLabel = NSTextField(labelWithString: "")
        errorLabel.font = NSFont.systemFont(ofSize: 13)
        errorLabel.textColor = NSColor(white: 0.72, alpha: 1.0)
        errorLabel.alignment = .center
        errorLabel.lineBreakMode = .byWordWrapping
        errorLabel.preferredMaxLayoutWidth = 460

        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        btnRow.spacing = 10

        let retryBtn = NSButton(title: "重试连接", target: self, action: #selector(reloadPage))
        retryBtn.bezelStyle = .rounded
        retryBtn.keyEquivalent = "\r"

        let cfgBtn = NSButton(title: "修改服务器地址…", target: self, action: #selector(promptServerURL))
        cfgBtn.bezelStyle = .rounded

        btnRow.addArrangedSubview(retryBtn)
        btnRow.addArrangedSubview(cfgBtn)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(errorLabel)
        stack.addArrangedSubview(btnRow)

        errorOverlay.addSubview(stack)
        parent.addSubview(errorOverlay)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: errorOverlay.centerYAnchor),
        ])
    }

    // MARK: - Menu Bar & Status Item

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 Auto Media Dashboard", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "服务器地址设置…", action: #selector(promptServerURL), keyEquivalent: ",")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "隐藏到菜单栏", action: #selector(hideWindow), keyEquivalent: "w")
        appMenu.addItem(withTitle: "退出 Auto Media Dashboard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Edit menu (essential for Cmd+C / Cmd+V / Cmd+A inside WKWebView inputs)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // View menu
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "重新加载", action: #selector(reloadPage), keyEquivalent: "r")
        viewMenu.addItem(withTitle: "在浏览器中打开", action: #selector(openInBrowser), keyEquivalent: "o")
        viewMenuItem.submenu = viewMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "play.tv.fill", accessibilityDescription: "Auto Media Dashboard")
            button.image?.isTemplate = true
            button.toolTip = "Auto Media Dashboard"
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "显示控制台", action: #selector(showWindow), keyEquivalent: "")
        menu.addItem(withTitle: "重新加载", action: #selector(reloadPage), keyEquivalent: "")
        menu.addItem(withTitle: "在浏览器中打开", action: #selector(openInBrowser), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "服务器地址设置…", action: #selector(promptServerURL), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        statusItem.menu = menu
    }

    // MARK: - Actions

    private func loadDashboard() {
        errorOverlay.isHidden = true
        guard let url = URL(string: serverURLString) else {
            showError("服务器地址格式无效：\(serverURLString)")
            return
        }
        window.title = "Auto Media Dashboard — \(url.host ?? serverURLString)"
        let req = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 15)
        webView.load(req)
    }

    private func showError(_ message: String) {
        errorLabel.stringValue = "\(message)\n\n当前地址：\(serverURLString)\n请确认本机已连接 Tailscale 或服务器正常在线。"
        errorOverlay.isHidden = false
    }

    @objc private func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func hideWindow() {
        window.orderOut(nil)
    }

    @objc private func reloadPage() {
        loadDashboard()
    }

    @objc private func openInBrowser() {
        if let url = URL(string: serverURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func promptServerURL() {
        showWindow()
        let alert = NSAlert()
        alert.messageText = "设置控制台服务器地址"
        alert.informativeText = "默认连接 http://127.0.0.1:3000，可修改为你的局域网或 Tailscale 地址"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "保存并连接")
        alert.addButton(withTitle: "取消")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.stringValue = serverURLString
        input.placeholderString = defaultServerURL
        alert.accessoryView = input

        if alert.runModal() == .alertFirstButtonReturn {
            serverURLString = input.stringValue
            loadDashboard()
        }
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Auto Media Dashboard"
        alert.informativeText = "版本 2.0.0\n原生 macOS 影音自动化控制台\n连接地址：\(serverURLString)"
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    // MARK: - Window Close -> Minimize to Menu Bar

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        errorOverlay.isHidden = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        showError(error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        showError(error.localizedDescription)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url,
           let baseHost = URL(string: serverURLString)?.host,
           navigationAction.navigationType == .linkActivated,
           let targetHost = url.host,
           targetHost != baseHost || (url.port != URL(string: serverURLString)?.port) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: - WKUIDelegate (target="_blank" links & JS confirm/alert)

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
        completionHandler()
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }
}

final class ClipboardHandler: NSObject, WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let text = message.body as? String {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
