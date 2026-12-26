import SwiftUI
import WebKit

@main
struct JingYingApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

enum BoardTab: Int {
    case overview = 0
    case chat = 1
    case redpack = 2
    case pricing = 3
}

struct RootView: View {
    @StateObject private var store = Store()
    @State private var tab: BoardTab = .overview

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 780.0
            let h = geo.size.height / s
            ZStack(alignment: .bottom) {
                Group {
                    switch tab {
                    case .overview:
                        OverviewView(store: store)
                    case .chat:
                        ChatView()
                    case .redpack:
                        RedpackView(store: store)
                    case .pricing:
                        PricingView(store: store)
                    }
                }
                .frame(width: 780, height: h, alignment: .topLeading)
                BoardNav(tab: $tab)
                    .padding(.bottom, 18)
            }
            .frame(width: 780, height: h)
            .background(cBg)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .background(cBg.ignoresSafeArea())
        .task {
            while !Task.isCancelled {
                await store.loadOverview()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }
}

struct BoardNav: View {
    @Binding var tab: BoardTab

    private let items: [(String, String)] = [
        ("house", "house.fill"),
        ("bubble.left", "bubble.left.fill"),
        ("envelope", "envelope.fill"),
        ("slider.horizontal.3", "slider.horizontal.3")
    ]
    private let offsets: [CGFloat] = [-268.3, -89.3, 89.3, 268.3]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 45)
                .fill(Color.white)
                .frame(width: 624, height: 90)
                .shadow(color: Color.black.opacity(0.14), radius: 18, x: 0, y: 8)
            ForEach(0..<4, id: \.self) { i in
                let on = tab.rawValue == i
                Button {
                    tab = BoardTab(rawValue: i) ?? .overview
                } label: {
                    ZStack {
                        if on {
                            Circle().fill(Color(hex: 0x191B2A)).frame(width: 73, height: 73)
                        }
                        Image(systemName: on ? items[i].1 : items[i].0)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundColor(on ? Color.white : Color(hex: 0x282A2E))
                    }
                    .frame(width: 73, height: 90)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: offsets[i])
            }
        }
        .frame(width: 624, height: 90)
    }
}

struct ChatView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("MESSAGES").font(.app(15.6, .heavy)).kerning(2.2).foregroundColor(cFaint)
                Text("聊天窗口").font(.app(24.5, .bold)).foregroundColor(cInk)
            }
            .padding(19)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(cLine, lineWidth: 1))
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 12)

            ChatWebView()
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 24)
                .padding(.bottom, 132)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cBg)
    }
}

struct ChatWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        let js = "document.addEventListener('DOMContentLoaded',function(){var m=document.querySelector('meta[name=viewport]');if(m)m.setAttribute('content','width=780,maximum-scale=1,user-scalable=no,viewport-fit=cover');});"
        cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.uiDelegate = context.coordinator
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.backgroundColor = .white
        if let url = URL(string: "http://82.157.149.93:8081/allchat") {
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKUIDelegate {
        private func topVC() -> UIViewController? {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
            var vc = window?.rootViewController
            while let p = vc?.presentedViewController { vc = p }
            return vc
        }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
            topVC()?.present(alert, animated: true)
        }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            topVC()?.present(alert, animated: true)
        }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { tf in tf.text = defaultText }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(alert.textFields?.first?.text) })
            topVC()?.present(alert, animated: true)
        }
    }
}
