import SwiftUI

struct RedpackView: View {
    @ObservedObject var store: Store
    var active: Bool = true
    @State private var input: String = ""
    @State private var message: String = ""
    @State private var busy: Bool = false
    @State private var expanded: Set<Int> = []
    @State private var devPanelHeight: CGFloat = 0

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                composer
                if let k = store.kouling {
                    contentGrid(k)
                    historyPanel(k)
                } else {
                    Text("加载中…")
                        .font(.app(19.2))
                        .foregroundColor(cFaint)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 60)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 24)
        }
        .padding(.bottom, 112)
        .background(cBg)
        .refreshable { await store.loadKouling() }
        .task {
            if store.kouling == nil { await store.loadKouling() }
        }
        .onChange(of: active) { on in
            if on { Task { await store.loadKouling() } }
        }
    }

    private var composer: some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("RED PACKET").font(.app(15.6, .heavy)).kerning(2.2).foregroundColor(cFaint)
                        Text("口令红包").font(.app(24.5, .bold)).foregroundColor(cInk)
                    }
                    Spacer(minLength: 14)
                    Text(stateText)
                        .font(.app(17.5))
                        .foregroundColor(cMuted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(hex: 0xF0F1F3)))
                }
                .padding(.bottom, 15)

                HStack(spacing: 8) {
                    TextField("输入口令", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .font(.app(24.5))
                        .foregroundColor(cInk)
                        .padding(.horizontal, 13)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 11).fill(cSurface2))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(cLine, lineWidth: 1))
                        .onChange(of: input) { v in
                            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                            if t.count == 8 && t.allSatisfy({ $0.isNumber }) && !busy {
                                send()
                            }
                        }
                    Button {
                        send()
                    } label: {
                        Text(busy ? "发送中…" : "发送口令")
                            .font(.app(19.2, .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 13)
                            .frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 10).fill(cInk))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }

                if !message.isEmpty {
                    Text(message)
                        .font(.app(19.2))
                        .foregroundColor(cMuted)
                        .padding(.top, 8)
                }
            }
        }
        .padding(.bottom, 12)
    }

    private var stateText: String {
        let code = str((store.kouling ?? [:])["code"])
        if !code.isEmpty { return "最近口令 " + code }
        return "等待输入"
    }

    private func send() {
        let code = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if code.count < 4 {
            message = "口令至少需要 4 位"
            return
        }
        busy = true
        Task {
            do {
                try await store.sendKouling(code)
                input = ""
                message = "已发送到在线设备"
                await store.loadKouling()
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }

    @ViewBuilder
    private func contentGrid(_ k: [String: Any]) -> some View {
        let devices = (k["devices"] as? [[String: Any]]) ?? []
        let results = (k["results"] as? [[String: Any]]) ?? []

        HStack(alignment: .top, spacing: 12) {
            PanelBox {
                VStack(alignment: .leading, spacing: 0) {
                    PanelHeading(eyebrow: "DEVICES", title: "在线设备",
                                 meta: "\(devices.count + 1) 台")
                        .padding(.bottom, 12)
                    DeviceGridView(devices: devices)
                }
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: PanelHeightKey.self, value: g.size.height)
            })
            PanelBox {
                VStack(alignment: .leading, spacing: 0) {
                    PanelHeading(eyebrow: "RESULTS", title: "最近领取")
                        .padding(.bottom, 12)
                    ResultsListView(rows: results)
                }
            }
            .frame(width: 280, height: devPanelHeight > 0 ? devPanelHeight : nil)
        }
        .onPreferenceChange(PanelHeightKey.self) { h in
            devPanelHeight = h
        }
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func historyPanel(_ k: [String: Any]) -> some View {
        let history = (k["code_log"] as? [[String: Any]]) ?? []
        PanelBox {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeading(eyebrow: "HISTORY", title: "口令记录")
                    .padding(.bottom, 12)
                if history.isEmpty {
                    Text("暂无口令记录")
                        .font(.app(19.2))
                        .foregroundColor(cFaint)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 18)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(history.enumerated()), id: \.offset) { idx, item in
                            historyRow(idx: idx, item: item)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func historyRow(idx: Int, item: [String: Any]) -> some View {
        VStack(spacing: 0) {
            Button {
                if expanded.contains(idx) { expanded.remove(idx) } else { expanded.insert(idx) }
            } label: {
                HStack(spacing: 12) {
                    Text(str(item["code"]))
                        .font(.app(19.2, .bold))
                        .foregroundColor(cInk)
                        .lineLimit(1)
                    Text(commaNumber(num(item["count"])) + " 台设备")
                        .font(.app(17.5))
                        .foregroundColor(cMuted)
                    Spacer(minLength: 8)
                    Text(money(num(item["amount"])))
                        .font(.app(19.2, .bold))
                        .foregroundColor(cBlue)
                        .monospacedDigit()
                    Text(str(item["time"]))
                        .font(.app(17.5))
                        .foregroundColor(cFaint)
                        .frame(width: 88, alignment: .trailing)
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded.contains(idx) {
                let devs = (item["devices"] as? [[String: Any]]) ?? []
                VStack(spacing: 0) {
                    if devs.isEmpty {
                        Text("暂无设备明细")
                            .font(.app(17.5))
                            .foregroundColor(cFaint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(Array(devs.enumerated()), id: \.offset) { _, dv in
                            HistoryDeviceRow(dv: dv)
                        }
                    }
                }
                .padding(.leading, 10)
                .padding(.bottom, 12)
            }
        }
        .overlay(alignment: .bottom) { SectionRowLine() }
    }
}

struct DeviceGridView: View {
    let devices: [[String: Any]]

    private var items: [[String: Any]] {
        var list = devices
        let sumOk = devices.reduce(0.0) { $0 + num($1["today_ok"]) }
        let sumAmt = devices.reduce(0.0) { $0 + num($1["today_amt"]) }
        list.append(["name": "柳枝枝枝", "battery": 100, "today_ok": sumOk, "today_amt": sumAmt, "fake": true])
        return list
    }

    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                DeviceCard(item: item)
            }
        }
    }
}

struct DeviceCard: View {
    let item: [String: Any]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Text(str(item["name"]))
                    .font(.app(21, .semibold))
                    .foregroundColor(cInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("电量 \(intVal(item["battery"]))%")
                    .font(.app(15.6, .semibold))
                    .foregroundColor(cGreen)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0xEEF7F1)))
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(money(num(item["today_amt"])))
                    .font(.app(26.2, .bold))
                    .foregroundColor(cInk)
                    .monospacedDigit()
                Text(commaNumber(num(item["today_ok"])) + " 次")
                    .font(.app(17.5))
                    .foregroundColor(cMuted)
            }
            .padding(.top, 11)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(cSurface2))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cLine, lineWidth: 1))
    }
}

struct ResultsListView: View {
    let rows: [[String: Any]]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, item in
                    let amount = num(item["amount"])
                    HStack(spacing: 8) {
                        Text(str(item["device"]) + " · " + str(item["code"]))
                            .font(.app(19.2))
                            .foregroundColor(cInk)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(amount >= 0 ? money(amount) : str(item["msg"]))
                            .font(.app(19.2, .semibold))
                            .foregroundColor(cGreen)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(height: 45.3)
                    .overlay(alignment: .bottom) { SectionRowLine() }
                }
            }
        }
        .frame(maxHeight: 322)
        .overlay {
            if rows.isEmpty {
                Text("暂无领取记录").font(.app(17.5)).foregroundColor(cFaint)
            }
        }
    }
}

struct HistoryDeviceRow: View {
    let dv: [String: Any]

    var body: some View {
        let amount = num(dv["amount"])
        let ok = amount > 0
        HStack(spacing: 10) {
            Text(str(dv["device"]))
                .font(.app(17.5, .semibold))
                .foregroundColor(ok ? cGreen : cOrange)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: ok ? 0xE7F6EC : 0xFFF4E5)))
            Spacer(minLength: 6)
            Text(ok ? money(amount) : "未领取")
                .font(.app(17.5, .semibold))
                .foregroundColor(ok ? cGreen : cRed)
                .monospacedDigit()
            Text(str(dv["time"]))
                .font(.app(15))
                .foregroundColor(cFaint)
                .frame(width: 76, alignment: .trailing)
        }
        .padding(.vertical, 5)
    }
}

struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}