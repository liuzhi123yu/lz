import SwiftUI

struct PricingView: View {
    @ObservedObject var store: Store
    var active: Bool = true
    @State private var busyName: String? = nil
    @State private var toastText: String? = nil

    private var autoOn: [[String: Any]] {
        store.prices.filter { ($0["auto_enabled"] as? Bool) == true }
    }
    private var autoOff: [[String: Any]] {
        store.prices.filter { ($0["auto_enabled"] as? Bool) != true }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .padding(.bottom, 12)
                rules
                if !store.runMessage.isEmpty {
                    Text(store.runMessage)
                        .font(.app(19.2))
                        .foregroundColor(cMuted)
                        .padding(.top, 10)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 24)
        }
        .padding(.bottom, 112)
        .background(cBg)
        .refreshable { await store.loadPrices() }
        .task { await store.loadPrices() }
        .onChange(of: active) { on in
            if on { Task { await store.loadPrices() } }
        }
        .overlay(alignment: .bottom) {
            if let t = toastText {
                Text(t)
                    .font(.app(22, .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.8)))
                    .padding(.bottom, 24)
            }
        }
    }

    private var hero: some View {
        HStack(alignment: .bottom, spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                Text("PRICING ENGINE")
                    .font(.app(15.6, .heavy)).kerning(2.2)
                    .foregroundColor(Color(hex: 0xAEB4BD))
                Text("自动改价")
                    .font(.app(33.2, .bold))
                    .foregroundColor(.white)
                Text("控制商品是否参与自动价格同步")
                    .font(.app(19.2))
                    .foregroundColor(Color(hex: 0xB8BDC6))
            }
            Spacer(minLength: 10)
            VStack(alignment: .trailing, spacing: 5) {
                Text("启用商品")
                    .font(.app(17.5))
                    .foregroundColor(Color(hex: 0xB8BDC6))
                Text("\(autoOn.count) / \(store.prices.count)")
                    .font(.app(45.5, .heavy))
                    .foregroundColor(.white)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(cInk))
    }

    private var rules: some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeading(eyebrow: "PRODUCT RULES", title: "商品策略", meta: "点击切换")
                    .padding(.bottom, 12)
                HStack(alignment: .top, spacing: 16) {
                    PriceListCard(title: "自动改价商品", count: autoOn.count, items: autoOn,
                                  isAuto: true, busyName: $busyName, toggle: toggle)
                    PriceListCard(title: "兜底商品列表", count: autoOff.count, items: autoOff,
                                  isAuto: false, busyName: $busyName, toggle: toggle)
                }
            }
        }
    }

    private func toggle(_ item: [String: Any], _ isAuto: Bool) {
        let name = str(item["name"])
        if busyName != nil { return }
        busyName = name
        Task {
            do {
                try await store.togglePrice(name: name, kind: "auto", enabled: !isAuto)
                await store.loadPrices()
                toastText = "商品策略已更新"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    if toastText == "商品策略已更新" { toastText = nil }
                }
            } catch {
                store.runMessage = error.localizedDescription
            }
            busyName = nil
        }
    }
}

struct PriceListCard: View {
    let title: String
    let count: Int
    let items: [[String: Any]]
    let isAuto: Bool
    @Binding var busyName: String?
    let toggle: ([String: Any], Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(isAuto ? cGreen : cOrange).frame(width: 9, height: 9)
                Text(title).font(.app(18, .bold)).foregroundColor(cInk)
                Spacer(minLength: 8)
                Text("\(count) 个")
                    .font(.app(14, .semibold))
                    .foregroundColor(cMuted)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(hex: 0xEEF1F5)))
            }
            .padding(.bottom, 8)

            if items.isEmpty {
                Text(isAuto ? "暂无开启自动改价的商品" : "暂无兜底商品")
                    .font(.app(17.5))
                    .foregroundColor(cFaint)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 10) {
                            Text(str(item["name"]))
                                .font(.app(21, .semibold))
                                .foregroundColor(Color(hex: 0x303238))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Button {
                                toggle(item, isAuto)
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(isAuto ? cGreen : cOrange)
                                        .frame(width: 6, height: 6)
                                    Text(isAuto ? "已开启" : "兜底中")
                                        .font(.app(14.5, .semibold))
                                        .foregroundColor(isAuto ? cGreen : cOrange)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color(hex: isAuto ? 0xE7F6EC : 0xFFF4E5)))
                            }
                            .buttonStyle(.plain)
                            .disabled(busyName != nil)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xFBFCFD)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cLine, lineWidth: 1))
    }
}
