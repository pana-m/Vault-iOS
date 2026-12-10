import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = VaultController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

final class VaultController: UIViewController, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    private var web: WKWebView!
    private var download: URLSessionDownloadTask?
    private var progress: UIAlertController?
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 900
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.075, green: 0.09, blue: 0.13, alpha: 1)
        overrideUserInterfaceStyle = .dark
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        c.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "repo")
        c.userContentController.add(self, name: "download")
        web = WKWebView(frame: .zero, configuration: c)
        web.uiDelegate = self
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = view.backgroundColor
        web.scrollView.backgroundColor = view.backgroundColor
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        if let page = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else { alert("Startfehler", "Die Oberfläche fehlt im App-Paket.") }
    }
    private func secureURL(_ body: Any) -> URL? {
        guard let value = body as? String, let url = URL(string: value), url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.name == "repo", message.frameInfo.isMainFrame, let url = secureURL(message.body) else { replyHandler(nil, "Nur gültige HTTPS-Quellen werden unterstützt."); return }
        var req = URLRequest(url: url)
        req.setValue("Vault-iOS/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, application/vnd.github+json, */*", forHTTPHeaderField: "Accept")
        session.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                if let error = error { replyHandler(nil, error.localizedDescription); return }
                guard let response = response as? HTTPURLResponse else { replyHandler(nil, "Keine HTTP-Antwort."); return }
                guard (200...299).contains(response.statusCode) else { replyHandler(nil, "HTTP \(response.statusCode)"); return }
                guard let data = data, data.count <= 100 * 1024 * 1024, let str = String(data: data, encoding: .utf8) else { replyHandler(nil, "Antwort zu groß oder ungültig."); return }
                replyHandler(str, nil)
            }
        }.resume()
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "download", message.frameInfo.isMainFrame, let url = secureURL(message.body) else { alert("Ungültiger Link", "Nur HTTPS-Downloads werden unterstützt."); return }
        startDownload(url)
    }
    private func startDownload(_ url: URL) {
        guard download == nil else { return }
        let a = UIAlertController(title: "IPA wird geladen", message: "\nBitte Vault geöffnet lassen.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { [weak self] _ in self?.download?.cancel() })
        progress = a
        let task = session.downloadTask(with: url) { [weak self] file, response, error in
            guard let self = self else { return }
            var saved: URL?; var failure: String?
            if let error = error { failure = error.localizedDescription }
            else if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { failure = "HTTP \(http.statusCode)" }
            else if let file = file {
                do {
                    let handle = try FileHandle(forReadingFrom: file)
                    let magic = try handle.read(upToCount: 2); try handle.close()
                    guard magic == Data([0x50, 0x4b]) else { throw NSError(domain: "Vault", code: 1, userInfo: [NSLocalizedDescriptionKey: "Die Quelle liefert keine ZIP/IPA-Datei. Möglicherweise ist es eine Download-Webseite."]) }
                    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let suggested = response?.suggestedFilename ?? "App.ipa"
                    let name = (suggested as NSString).lastPathComponent
                    let dest = folder.appendingPathComponent(name.lowercased().hasSuffix(".ipa") ? name : "App.ipa")
                    try FileManager.default.moveItem(at: file, to: dest); saved = dest
                } catch { failure = error.localizedDescription }
            } else { failure = "Keine Datei empfangen." }
            DispatchQueue.main.async {
                self.download = nil
                let finish = {
                    self.progress = nil
                    if let saved = saved {
                        let share = UIActivityViewController(activityItems: [saved], applicationActivities: nil)
                        share.popoverPresentationController?.sourceView = self.view
                        share.popoverPresentationController?.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 1, height: 1)
                        self.present(share, animated: true)
                    } else if (error as NSError?)?.code != NSURLErrorCancelled { self.alert("Download fehlgeschlagen", failure ?? "Unbekannter Fehler") }
                }
                if self.progress?.presentingViewController != nil { self.progress?.dismiss(animated: true, completion: finish) } else { finish() }
            }
        }
        download = task
        present(a, animated: true); task.resume()
    }
    private func alert(_ title: String, _ message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default)); present(a, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: "Vault", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) }); present(a, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if prompt == "Downloadlink kopieren:" { UIPasteboard.general.string = defaultText; completionHandler(defaultText); alert("Kopiert", "Der Downloadlink befindet sich in der Zwischenablage."); return }
        let a = UIAlertController(title: "Vault", message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) }); present(a, animated: true)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, url.isFileURL, url.lastPathComponent == "index.html" { decisionHandler(.allow) } else { decisionHandler(.cancel) }
    }
}
