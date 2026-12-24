import SwiftUI
import WebKit

/// The full original Bluetooth console (v3.17.1 page), bundled unchanged and
/// backed by the native P4-CAN BLE link. It has its own five tabs, so it is
/// presented over the main app as a full-screen cover (never stacking a second
/// tab bar inside the main four-tab shell).
struct BluetoothConsoleView: View {
    @Environment(\.dismiss) private var dismiss
    let link: P4BLELink

    var body: some View {
        BluetoothConsoleWebView(link: link)
            .ignoresSafeArea(.container, edges: .bottom)
            .background(Color.p4Background.ignoresSafeArea())
            .navigationTitle(L10n.t("蓝牙车控台", "Bluetooth console"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("完成", "Done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                link.prepare()
                link.autoConnectIfNeeded()
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
            }
    }
}

/// The exact `index.html` from baicyber's P4-CAN v3.17.1 Bluetooth IPA.
/// `WKScriptMessageHandlerWithReply` lets the page's `api()` wrapper await the
/// JSON answer directly, without an injected promise shim.
struct BluetoothConsoleWebView: UIViewRepresentable {
    let link: P4BLELink

    @MainActor final class Coordinator: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
        let bridge: P4BluetoothBridge
        weak var webView: WKWebView?

        init(link: P4BLELink) {
            bridge = P4BluetoothBridge(link: link)
            super.init()
        }

        nonisolated func userContentController(_ userContentController: WKUserContentController,
                                               didReceive message: WKScriptMessage,
                                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            MainActor.assumeIsolated {
                bridge.handle(message.body) { value, error in
                    replyHandler(value, error)
                }
            }
        }

        // JS confirm/alert are used for irreversible/possibly surprising actions.
        // Present real native alerts instead of silently auto-accepting them.
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.t("好", "OK"), style: .default) { _ in completionHandler() })
            topViewController()?.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.t("取消", "Cancel"), style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: L10n.t("确认", "Confirm"), style: .default) { _ in completionHandler(true) })
            topViewController()?.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { field in field.text = defaultText }
            alert.addAction(UIAlertAction(title: L10n.t("取消", "Cancel"), style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: L10n.t("确认", "Confirm"), style: .default) { [weak alert] _ in
                completionHandler(alert?.textFields?.first?.text)
            })
            topViewController()?.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            if url.isFileURL { decisionHandler(.allow); return }
            if navigationAction.navigationType == .linkActivated,
               let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url { UIApplication.shared.open(url) }
            return nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            #if DEBUG
            // Screenshot hook: SIMCTL_CHILD_P4CAN_BLE_CONSOLE_TAB=drive opens
            // the original page's control tab after it finishes loading.
            let tab = ProcessInfo.processInfo.environment["P4CAN_BLE_CONSOLE_TAB"] ?? ""
            if ["home", "drive", "device", "keys", "net"].contains(tab) {
                webView.evaluateJavaScript("showTab('\(tab)')")
            }
            #endif
        }

        func detach(from webView: WKWebView) {
            webView.configuration.userContentController
                .removeScriptMessageHandler(forName: "p4", contentWorld: .page)
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            self.webView = nil
        }

        private func topViewController() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
                ?? scenes.flatMap(\.windows).first
            var top = window?.rootViewController
            while let presented = top?.presentedViewController { top = presented }
            while let navigation = top as? UINavigationController {
                top = navigation.visibleViewController ?? navigation
            }
            while let tab = top as? UITabBarController {
                top = tab.selectedViewController ?? tab
            }
            return top
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(link: link) }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "p4")

        let saved = UserDefaults.standard.string(forKey: "p4can.ble.appearance") ?? "system"
        let mode = ["system", "light", "dark"].contains(saved) ? saved : "system"
        let source = "window.p4InitialAppearance = \(jsonString(mode));"
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .clear
        context.coordinator.webView = webView

        if let url = Bundle.main.url(forResource: "BluetoothConsole", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.loadHTMLString("<h1>BluetoothConsole.html missing</h1>", baseURL: nil)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        MainActor.assumeIsolated { coordinator.detach(from: webView) }
    }

    private func jsonString(_ value: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [value])
        let array = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"system\"]"
        return String(array.dropFirst().dropLast())
    }
}
