import SwiftUI
import Combine
import UIKit

struct RedpackView: View {
    @ObservedObject var store: Store
    var active: Bool = true
    @State private var input: String = ""
    @State private var message: String = ""
    @State private var busy: Bool = false
    @State private var expanded: Set<String> = []
    @State private var devPanelHeight: CGFloat = 0
    @State private var viewerTs: Double? = nil
    @State private var viewerImage: UIImage? = nil

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                composer
                if let k = store.kouling {
                    contentGrid(k)
                    imageCodesPanel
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
        .refreshable { await store.loadKouling(); await store.loadImgCodes() }
        .task {
            guard active else { return }
            if store.kouling == nil { await store.loadKouling() }
            await store.loadImgCodes()
        }
        .onChange(of: active) { on in
            if on { Task { await store.loadKouling(); await store.loadImgCodes() } }
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            if active { Task { await store.loadImgCodes() } }
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if active { Task { await store.loadKouling() } }
        }

        .overlay {
            if let ts = viewerTs {
                ZStack {
                    Color.black.ignoresSafeArea()
                    if let im = viewerImage {
                        Image(uiImage: im).resizable().scaledToFit().padding(8)
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .onTapGesture { viewerTs = nil; viewerImage = nil }
                .task(id: ts) { await loadImgCodeViewer(ts) }
            }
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
        let code = koulingNormalize(input)
        if let err = koulingValidate(code) {
            message = err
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
                            historyRow(id: historyID(item, fallback: idx), item: item)
                        }
                    }
                }
            }
        }
    }

    private func historyID(_ item: [String: Any], fallback: Int) -> String {
        let code = str(item["code"])
        let time = str(item["time"])
        let amount = str(item["amount"])
        let base = [code, time, amount].joined(separator: "|")
        return base == "||" ? "history-\(fallback)" : base
    }

    @ViewBuilder
    private func historyRow(id: String, item: [String: Any]) -> some View {
        let _amt = num(item["amount"])
        let _unkCnt = intVal(item["unknown_count"])
        let _cnt = intVal(item["count"])
        let _okAmt = _amt > 0 || _unkCnt > 0
        let amtText: String = _okAmt ? (_amt > 0 ? money(_amt) : "未知金额") : "失败"
        let amtColor: Color = _okAmt ? (_amt > 0 ? cBlue : cOrange) : cRed
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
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
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    UIPasteboard.general.string = str(item["code"])
                    store.showToast("已复制")
                } label: {
                    Text("复制")
                        .font(.app(14, .semibold))
                        .foregroundColor(cInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(hex: 0xEEF1F5)))
                }
                .buttonStyle(.plain)
                Text(amtText)
                    .font(.app(19.2, .bold))
                    .foregroundColor(amtColor)
                    .monospacedDigit()
                Text(str(item["time"]))
                    .font(.app(17.5))
                    .foregroundColor(cFaint)
                    .frame(width: 88, alignment: .trailing)
            }
            .padding(.vertical, 14)

            if expanded.contains(id) {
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

    private var imageCodesPanel: some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeading(eyebrow: "IMAGE CODES", title: "图片口令",
                             meta: "\(store.imgCodes.count) 条")
                    .padding(.bottom, 12)
                if store.imgCodes.isEmpty {
                    Text("暂无图片口令")
                        .font(.app(19.2))
                        .foregroundColor(cFaint)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 18)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(store.imgCodes.enumerated()), id: \.offset) { _, item in
                                imageCodeRow(item)
                            }
                        }
                    }
                    .frame(maxHeight: 262)
                }
            }
        }
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func imageCodeRow(_ item: [String: Any]) -> some View {
        let ts = num(item["ts"])
        let text = str(item["text"])
        let pend = str(item["pending"])
        let pending = text.isEmpty && !pend.isEmpty && pend != "0"
        let shown = pending ? "识别中…" : (text.isEmpty ? "（无文字）" : text)
        let dur = imgCodeDuration(item)
        let err = str(item["ocr_error"])
        HStack(spacing: 10) {
            ImageCodeThumb(ts: ts) { img, t in
                viewerImage = img
                viewerTs = t
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(str(item["time"]) + dur)
                    .font(.app(14))
                    .foregroundColor(cMuted)
                    .lineLimit(1)
                Text(shown)
                    .font(.app(17, .semibold))
                    .foregroundColor(cInk)
                    .lineLimit(1)
                if !err.isEmpty {
                    Text(err).font(.app(13)).foregroundColor(cRed).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if !text.isEmpty && !pending {
                Button {
                    UIPasteboard.general.string = text
                    store.showToast("已复制")
                } label: {
                    Text("复制")
                        .font(.app(14, .semibold))
                        .foregroundColor(cInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(hex: 0xEEF1F5)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(height: 82)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).stroke(cLine, lineWidth: 1))
    }


    private func loadImgCodeViewer(_ ts: Double) async {
        let k = ChatCache.tsKey(ts)
        if let f = ChatCache.shared.image(key: "icode_f_" + k) {
            DispatchQueue.main.async { if viewerTs == ts { viewerImage = f } }
            return
        }
        let u = "http://82.157.149.93/liuzhi/api/kouling_img?ts=" + String(ts)
        if let data = await ChatNet.loadData(URL(string: u)!) {
            if let im = UIImage(data: data) {
                ChatCache.shared.saveImage(key: "icode_f_" + k, image: im, data: data)
                DispatchQueue.main.async { if viewerTs == ts { viewerImage = im } }
            }
        }
    }
}

struct ImageCodeThumb: View {
    let ts: Double
    let onTap: (UIImage?, Double) -> Void
    @State private var thumb: UIImage?
    @State private var full: UIImage?

    var body: some View {
        Group {
            if let im = full ?? thumb {
                Image(uiImage: im).resizable().scaledToFill()
            } else {
                Rectangle().fill(Color(hex: 0xF2F4F7))
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture { onTap(full ?? thumb, ts) }
        .task(id: ts) { await load() }
    }

    private func load() async {
        let k = ChatCache.tsKey(ts)
        if let t = ChatCache.shared.image(key: "icode_t_" + k) { thumb = t }
        if let f = ChatCache.shared.image(key: "icode_f_" + k) { full = f; return }
        let base = "http://82.157.149.93/liuzhi/api/kouling_img?ts=" + String(ts)
        if thumb == nil, let data = await ChatNet.loadData(URL(string: base + "&thumb=1")!) {
            if let im = UIImage(data: data) {
                ChatCache.shared.saveImage(key: "icode_t_" + k, image: im, data: data)
                thumb = im
            }
        }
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
                    let _msg = str(item["msg"])
                    let _unknown = amount <= 0 && _msg.contains("未知金额")
                    HStack(spacing: 8) {
                        Text(str(item["device"]) + " · " + str(item["code"]))
                            .font(.app(19.2))
                            .foregroundColor(cInk)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(_unknown ? "未知金额" : (amount >= 0 ? money(amount) : _msg))
                            .font(.app(19.2, .semibold))
                            .foregroundColor(_unknown ? cOrange : cGreen)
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
        let unknown = ((dv["unknown"] as? Bool) ?? false) || str(dv["msg"]).contains("未知金额")
        HStack(spacing: 10) {
            Text(str(dv["device"]))
                .font(.app(17.5, .semibold))
                .foregroundColor(ok ? cGreen : cOrange)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: ok ? 0xE7F6EC : 0xFFF4E5)))
            Spacer(minLength: 6)
            Text(ok ? money(amount) : (unknown ? "未知金额" : "未领取"))
                .font(.app(17.5, .semibold))
                .foregroundColor(ok ? cGreen : (unknown ? cOrange : cRed))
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

// 图片口令耗时：与网页一致（最快耗时 + Paddle + Qwen）
func imgCodeDuration(_ item: [String: Any]) -> String {
    let t = (item["ocr_timing"] as? [String: Any]) ?? [:]
    let srcRaw = str(item["ocr_src"])
    var fast = 0.0
    var fastName = ""
    for k in ["paddle", "qwen", "tencent"] {
        let v = num(t[k])
        if v > 0 && (fast == 0 || v < fast) { fast = v; fastName = k }
    }
    if fast <= 0 {
        let tot = num(t["total"]) > 0 ? num(t["total"]) : num(item["ocr_ms"])
        if tot > 0 { fast = tot; fastName = srcRaw }
    }
    if fast <= 0 { return "" }
    let s = fast >= 1000 ? String(format: "%.1fs", fast / 1000) : String(format: "%.0fms", fast)
    return " · 识别耗时 " + s + (fastName.isEmpty ? "" : " · " + fastName)
}
