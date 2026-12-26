import SwiftUI
import WebKit

@main
struct JingYingApp: App {
    var body: some Scene {
        WindowGroup { WebScreen().ignoresSafeArea() }
    }
}

struct WebScreen: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.backgroundColor = UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1)
        if let url = URL(string: "http://82.157.149.93/liuzhi") {
            web.load(URLRequest(url: url))
        }
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}