import SwiftUI
import UIKit

@main
struct JingYingApp: App {
    init() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0xF4/255.0, green: 0xF5/255.0, blue: 0xF7/255.0, alpha: 1)
        appearance.titleTextAttributes = [
            .font: UIFont.systemFont(ofSize: 32, weight: .semibold),
            .foregroundColor: UIColor(red: 0.09, green: 0.09, blue: 0.1, alpha: 1)
        ]
        let button = UIBarButtonItemAppearance(style: .plain)
        button.normal.titleTextAttributes = [
            .font: UIFont.systemFont(ofSize: 28),
            .foregroundColor: UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1)
        ]
        appearance.buttonAppearance = button
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }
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
    @State private var chatRefresh: Int = 0
    @State private var chatReset: Int = 0
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 780.0
            let h = geo.size.height / s
            ZStack(alignment: .bottom) {
                ZStack {
                    OverviewView(store: store, active: tab == .overview)
                        .opacity(tab == .overview ? 1 : 0)
                        .allowsHitTesting(tab == .overview)
                    ChatHomeView(active: tab == .chat, refreshToken: chatRefresh, resetToken: chatReset)
                        .opacity(tab == .chat ? 1 : 0)
                        .allowsHitTesting(tab == .chat)
                    RedpackView(store: store, active: tab == .redpack)
                        .opacity(tab == .redpack ? 1 : 0)
                        .allowsHitTesting(tab == .redpack)
                    PricingView(store: store, active: tab == .pricing)
                        .opacity(tab == .pricing ? 1 : 0)
                        .allowsHitTesting(tab == .pricing)
                }
                .frame(width: 780, height: h, alignment: .topLeading)
                BoardNav(tab: $tab, onSelect: { t in
                    if t == .chat { chatReset += 1 }
                })
                    .padding(.bottom, 18)
                if let t = store.toastText {
                    Text(t)
                        .font(.app(22, .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.8)))
                        .padding(.bottom, 150)
                }
            }
            .frame(width: 780, height: h)
            .background(cBg)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .background(cBg.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("globalToast"))) { n in
            if let t = n.object as? String { store.showToast(t) }
        }
        .task {
            while !Task.isCancelled {
                if tab == .overview {
                    await store.loadOverview()
                }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
        .onChange(of: phase) { p in
            if p == .active {
                switch tab {
                case .overview: Task { await store.loadOverview() }
                case .redpack: Task { await store.loadKouling() }
                case .pricing: Task { await store.loadPrices() }
                case .chat: chatRefresh += 1
                }
            }
        }
    }
}

struct BoardNav: View {
    @Binding var tab: BoardTab
    var onSelect: (BoardTab) -> Void = { _ in }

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
                    let nt = BoardTab(rawValue: i) ?? .overview
                    tab = nt
                    onSelect(nt)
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
