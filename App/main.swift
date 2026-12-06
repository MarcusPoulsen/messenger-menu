import AppKit
import OSLog
import WebKit

private final class UnreadDot: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
final class MessengerMenu: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
    private let messagesURL = URL(string: "https://www.facebook.com/messages/")!
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let unreadDot = UnreadDot()
    private let messagesWorld = WKContentWorld.world(name: "Messenger Menu")
    private lazy var webView = makeWebView()
    private lazy var reloadButton: NSButton = {
        let button = NSButton(title: "Reload Messages", target: self, action: #selector(reloadMessages))
        button.isHidden = true
        return button
    }()
    private var titleObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?
    private var webContentAvailable = false
    private var nextAutomaticReload = ContinuousClock.now
    private var pendingReload: Task<Void, Never>?
    private let loginCheck = CommandLine.arguments.contains("--check-login")
    private let showOnLaunch = CommandLine.arguments.contains("--show")
    private let logger = Logger(subsystem: "local.messenger-menu", category: "WebView")

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: "Messenger")
        button.target = self
        button.action = #selector(menuClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "Messenger"
        installUnreadDot(on: button)
        installEditMenu()

        let content = NSViewController()
        let panel = NSView(frame: webView.frame)
        webView.autoresizingMask = [.width, .height]
        panel.addSubview(webView)
        reloadButton.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(reloadButton)
        NSLayoutConstraint.activate([
            reloadButton.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            reloadButton.centerYAnchor.constraint(equalTo: panel.centerYAnchor)
        ])
        content.view = panel
        popover.behavior = .transient
        popover.contentViewController = content

        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.updateUnreadDot() }
        }
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.updateUnreadDot() }
        }
        webView.load(URLRequest(url: messagesURL))
        if loginCheck || showOnLaunch { togglePopover(relativeTo: button) }
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.messagesLayout,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true,
            in: messagesWorld
        ))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 940, height: 680), configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        return view
    }

    private func installUnreadDot(on button: NSStatusBarButton) {
        unreadDot.translatesAutoresizingMaskIntoConstraints = false
        unreadDot.wantsLayer = true
        unreadDot.layer?.backgroundColor = NSColor.systemBlue.cgColor
        unreadDot.layer?.cornerRadius = 3
        unreadDot.isHidden = true
        button.addSubview(unreadDot)
        NSLayoutConstraint.activate([
            unreadDot.widthAnchor.constraint(equalToConstant: 6),
            unreadDot.heightAnchor.constraint(equalToConstant: 6),
            unreadDot.topAnchor.constraint(equalTo: button.topAnchor, constant: 3),
            unreadDot.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -3)
        ])
    }

    private func updateUnreadDot() {
        let hasUnread = webContentAvailable && isMessages(webView.url) && (webView.title ?? "")
            .range(of: #"^\(0*[1-9][0-9]*\)\s*Messenger\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        unreadDot.isHidden = !hasUnread
        let label = hasUnread ? "Messenger, unread messages" : "Messenger"
        statusItem.button?.toolTip = label
        statusItem.button?.setAccessibilityLabel(label)
    }

    private func installEditMenu() {
        // The standard responder chain passes text and images to WebKit's paste handler.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Messenger Menu")
        appMenu.addItem(withTitle: "Quit Messenger Menu", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    private func isMessages(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.host == messagesURL.host else { return false }
        return url.path == "/messages" || url.path.hasPrefix("/messages/")
    }

    @objc private func menuClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            let menu = NSMenu()
            let reload = menu.addItem(withTitle: "Reload Messages", action: #selector(reloadMessages), keyEquivalent: "")
            reload.target = self
            menu.addItem(withTitle: "Quit Messenger Menu", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            NSMenu.popUpContextMenu(menu, with: event, for: sender)
        } else {
            togglePopover(relativeTo: sender)
        }
    }

    @objc private func reloadMessages() {
        pendingReload?.cancel()
        pendingReload = nil
        nextAutomaticReload = .now
        reloadButton.isHidden = true
        webView.isHidden = false
        webContentAvailable = false
        updateUnreadDot()
        webView.load(URLRequest(url: messagesURL))
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }

        let screen = button.window?.screen?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        popover.contentSize = CGSize(width: min(940, screen.width - 24), height: min(680, screen.height - 24))
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if webContentAvailable, !webView.isLoading, reloadButton.isHidden, isMessages(webView.url) {
            webView.evaluateJavaScript("globalThis.refreshMessenger?.()", in: nil, in: messagesWorld, completionHandler: nil)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard action.targetFrame?.isMainFrame != false, let url = action.request.url else {
            decisionHandler(.allow)
            return
        }
        let leavesMessages = isMessages(webView.url) && !isMessages(url) && action.navigationType == .linkActivated
        if !leavesMessages, url.scheme == "https", let host = url.host,
           host == "facebook.com" || host.hasSuffix(".facebook.com") {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, ["http", "https"].contains(url.scheme) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if action.targetFrame == nil {
            webView.load(action.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        webContentAvailable = true
        updateUnreadDot()
        guard loginCheck else { return }
        Task { @MainActor in
            for _ in 0..<10 {
                try? await Task.sleep(for: .seconds(1))
                let result = try? await webView.evaluateJavaScript(
                    "location.hostname === 'www.facebook.com' && document.querySelector('input[type=password]') !== null"
                )
                if result as? Bool == true {
                    logger.notice("Facebook sign-in form loaded.")
                    return
                }
            }
            logger.notice("Page loaded without a Facebook sign-in form.")
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let failure = error as NSError
        if loginCheck, failure.code != NSURLErrorCancelled {
            logger.error("Navigation error \(failure.domain, privacy: .public) (\(failure.code, privacy: .public)).")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webContentAvailable = false
        updateUnreadDot()
        guard pendingReload == nil, reloadButton.isHidden else { return }
        let now = ContinuousClock.now
        guard now >= nextAutomaticReload else {
            logger.error("Messenger's web process stopped again. Waiting for a manual reload.")
            webView.isHidden = true
            reloadButton.isHidden = false
            return
        }

        nextAutomaticReload = now.advanced(by: .seconds(60))
        logger.notice("Messenger's web process stopped. Retrying once.")
        pendingReload = Task { [weak self, weak webView] in
            do { try await Task.sleep(for: .seconds(1)) }
            catch { return }
            guard let self, let webView else { return }
            pendingReload = nil
            if webView.reload() == nil {
                webView.load(URLRequest(url: messagesURL))
            }
        }
    }

    private static let messagesLayout = #"""
        if (location.origin === 'https://www.facebook.com' && /^\/messages(?:\/|$)/.test(location.pathname)) {
            const style = document.createElement('style');
            style.id = 'messenger-menu-layout';
            style.textContent = `
                html { --header-height: 0px !important; }
                [role="banner"], [role="navigation"][aria-label="Facebook" i] {
                    display: none !important;
                }
            `;
            document.head.append(style);

            // shortcut: any file handoff keeps the page intact until a deliberate reload.
            // The site doesn't expose a stable signal that an attachment has finished sending.
            let fileMayBePending = false;
            document.addEventListener('paste', event => {
                if (event.clipboardData?.files?.length ||
                    Array.from(event.clipboardData?.items ?? []).some(item => item.kind === 'file')) {
                    fileMayBePending = true;
                }
            }, true);
            document.addEventListener('drop', event => {
                if (event.dataTransfer?.files.length) fileMayBePending = true;
            }, true);
            document.addEventListener('change', event => {
                if (event.target.matches?.('input[type="file"]') && event.target.files.length) fileMayBePending = true;
            }, true);

            globalThis.refreshMessenger = () => {
                const main = document.querySelector('[role="main"]');
                if (fileMayBePending || !main || main.closest('[aria-hidden="true"]') ||
                    document.querySelector('[role="dialog"][aria-modal="true"]')) return;

                const editors = Array.from(main.querySelectorAll('[contenteditable="true"], textarea'));
                const inbox = /^\/messages\/?$/.test(location.pathname);
                if (!editors.length && !inbox) return;
                if (editors.some(editor => (editor.value ?? editor.textContent).replace(/\u200b/g, '').trim())) return;

                // Prevent a new draft from starting during the navigation.
                const page = document.documentElement;
                if (page.inert) return;
                page.inert = true;
                setTimeout(() => { page.inert = false; }, 2500);
                location.reload();
            };
        }
        """#
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = MessengerMenu()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
