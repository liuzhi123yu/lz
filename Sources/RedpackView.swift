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
    @State private var dispatchItems: [[String: Any]] = []
    @State private var dispatchLoading: Bool = false
    @State private var editingRecord: [String: Any]? = nil
    @State private var selectedDetail: [String: Any]? = nil
    @State private var navPath: [String] = []

    // NavigationStack 隐藏导航栏后，根页面在缩放容器里内容会顶到状态栏下面，补回状态栏高度
    private var topSafeDesign: CGFloat {
        let w = UIScreen.main.bounds.width
        let s = w > 0 ? w / 780.0 : 0.5
        let top = (UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets.top) ?? 0
        return top / s
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            ZStack {
                mainScroll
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
            .background(cBg.ignoresSafeArea())
            .navigationTitle("口令红包")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { dest in
                if dest == "dispatch" {
                    DispatchLogView(items: dispatchItems, loading: dispatchLoading) { it in
                        selectedDetail = it
                        navPath.append("detail")
                    }
                    .toolbar(.visible, for: .navigationBar)
                    .navigationTitle("下发记录")
                    .navigationBarTitleDisplayMode(.inline)
                } else if dest == "detail" {
                    if let it = selectedDetail {
                        DispatchDetailView(item: it)
                            .toolbar(.visible, for: .navigationBar)
                            .navigationTitle("下发详情")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                } else if dest == "edit" {
                    if let ed = editingRecord {
                        RecordEditView(store: store, item: ed) {
                            if !navPath.isEmpty { navPath.removeLast() }
                        }
                        .toolbar(.visible, for: .navigationBar)
                        .navigationTitle("修改口令记录")
                        .navigationBarTitleDisplayMode(.inline)
                    }
                }
            }
        }
        .background(cBg.ignoresSafeArea())
    }

    private var mainScroll: some View {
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
    }

    private func openDispatchLog() {
        dispatchLoading = true
        dispatchItems = []
        navPath.append("dispatch")
        Task {
            let items = await store.loadDispatchLog()
            await MainActor.run {
                dispatchItems = items
                dispatchLoading = false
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
        let totalAmt = devices.reduce(0.0) { $0 + num($1["today_amt"]) }

        HStack(alignment: .top, spacing: 12) {
            PanelBox {
                VStack(alignment: .leading, spacing: 0) {
                    PanelHeading(eyebrow: "DEVICES", title: "在线设备",
                                 meta: "总金额 " + money(totalAmt))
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
                    ResultsListView(rows: results) { _ in
                        openDispatchLog()
                    }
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
        .onLongPressGesture(minimumDuration: 0.45) {
            editingRecord = item
            navPath.append("edit")
        }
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
        return devices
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
    var onTap: ([String: Any]) -> Void = { _ in }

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
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(item) }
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

// MARK: - 下发记录新页面（所有设备、所有记录、不去重）

struct DispatchLogView: View {
    let items: [[String: Any]]
    let loading: Bool
    var onOpen: ([String: Any]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if loading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            } else if items.isEmpty {
                Text("暂无下发记录").font(.app(19.2)).foregroundColor(cFaint)
                    .frame(maxWidth: .infinity).padding(.top, 40)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                            card(it)
                        }
                    }
                    .padding(.bottom, 100)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cBg)
    }

    @ViewBuilder
    private func card(_ it: [String: Any]) -> some View {
        let evs = (it["events"] as? [[String: Any]]) ?? []
        let rows = deviceRows(it)
        PanelBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(str(it["code"])).font(.app(21, .bold)).foregroundColor(cInk)
                        Text("时间 " + str(it["time"])).font(.app(15.6)).foregroundColor(cFaint)
                        Text("触发：" + triggerText(it))
                            .font(.app(15.6)).foregroundColor(cMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        let txt = str(it["text"])
                        if !txt.isEmpty {
                            Text("原文：" + txt)
                                .font(.app(15.6)).foregroundColor(cMuted)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                }
                SectionRowLine().padding(.vertical, 4)
                if rows.isEmpty {
                    Text("暂无设备回传").font(.app(17.5)).foregroundColor(cFaint)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .top, spacing: 10) {
                            Text(row.0).font(.app(17.5, .semibold)).foregroundColor(cInk).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(row.1).font(.app(17.5, .semibold)).foregroundColor(row.2)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onOpen(it) }
    }

    private func triggerText(_ it: [String: Any]) -> String {
        let ch = str(it["channel"])
        let rule = str(it["rule"])
        if !ch.isEmpty {
            return rule.isEmpty ? ch : (ch + " · " + rule)
        }
        return str(it["trigger"])
    }

        private func deviceRows(_ it: [String: Any]) -> [(String, String, Color)] {
        let evs = (it["events"] as? [[String: Any]]) ?? []
        var nos: [String: String] = [:]
        for e in evs {
            let d = str(e["device"])
            let no = str(e["device_no"])
            if !d.isEmpty, !no.isEmpty, nos[d] == nil { nos[d] = no }
        }
        if let devs = it["devices"] as? [[String: Any]], !devs.isEmpty {
            var out: [(String, String, Color)] = []
            for d in devs {
                let dev = str(d["device"])
                if dev.isEmpty { continue }
                let no = nos[dev] ?? ""
                let title = no.isEmpty ? dev : "#\(no) \(dev)"
                let st = str(d["status"])
                let amt = num(d["amount"])
                let msg = str(d["msg"])
                let rt = str(d["report_time"])
                let dt = str(d["deliver_time"])
                let to = str(d["timeout_time"])
                var txt = ""
                var col = cMuted
                if st == "已回传" {
                    if amt > 0 {
                        txt = money(amt)
                        if !rt.isEmpty { txt += " · 回传 " + rt }
                        col = cGreen
                    } else {
                        txt = (msg.isEmpty ? "未领取" : msg)
                        if !rt.isEmpty { txt += " · 回传 " + rt }
                        col = cOrange
                    }
                } else if st == "已下发未回传" {
                    txt = "已下发未回传"
                    if !dt.isEmpty { txt += " · 下发 " + dt }
                    if !to.isEmpty { txt += " · 超时 " + to }
                    col = cOrange
                } else {
                    txt = st.isEmpty ? "未下发" : st
                    if !dt.isEmpty { txt += " · 下发 " + dt }
                }
                out.append((title, txt, col))
            }
            return out
        }
        var order: [String] = []
        var names: [String: String] = [:]
        var reports: [String: [[String: Any]]] = [:]
        var delivered: Set<String> = []
        for e in evs {
            let ev = str(e["event"])
            let dev = str(e["device"])
            if dev.isEmpty { continue }
            if names[dev] == nil {
                order.append(dev)
                let no = str(e["device_no"])
                names[dev] = no.isEmpty ? dev : "#\(no) \(dev)"
            }
            if ev == "deliver" || ev == "tw_deliver" { delivered.insert(dev) }
            if ev == "report" || ev == "late_report" { reports[dev, default: []].append(e) }
        }
        var out: [(String, String, Color)] = []
        for dev in order {
            let title = names[dev] ?? dev
            let rs = reports[dev] ?? []
            if rs.isEmpty {
                if delivered.contains(dev) {
                    out.append((title, "已下发 · 未回传", cOrange))
                }
            } else {
                for r in rs {
                    let amt = num(r["amount"])
                    let msg = str(r["msg"])
                    let tm = str(r["time"])
                    if amt > 0 {
                        out.append((title, money(amt) + " · " + tm, cGreen))
                    } else {
                        out.append((title, (msg.isEmpty ? "未领取" : msg) + " · " + tm, cOrange))
                    }
                }
            }
        }
        return out
    }
}

struct DispatchThumb: View {
    let ts: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let im = image {
                Image(uiImage: im).resizable().scaledToFill()
            } else {
                Rectangle().fill(Color(hex: 0xF2F4F7))
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: ts) {
            if let im = ChatCache.shared.image(key: "dlog_t_" + ts) { image = im; return }
            let u = "http://82.157.149.93/liuzhi/api/kouling_img?ts=" + ts
            if let data = await ChatNet.loadData(URL(string: u)!) {
                if let im = UIImage(data: data) {
                    ChatCache.shared.saveImage(key: "dlog_t_" + ts, image: im, data: data)
                    DispatchQueue.main.async { image = im }
                }
            }
        }
    }
}

struct DispatchDetailView: View {
    let item: [String: Any]
    @State private var fullImageUrl: URL? = nil
    @State private var showFullImage: Bool = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                let analysis = str(item["analysis"])
                let context = str(item["context"])
                let imgTs = str(item["image_ts"])
                if !imgTs.isEmpty, let imgUrl = URL(string: "http://82.157.149.93/liuzhi/api/kouling_img?ts=" + imgTs) {
                    detailCard(title: "口令原图") {
                        AsyncImage(url: imgUrl) { phase in
                            switch phase {
                            case .success(let img):
                                img.resizable().scaledToFit().frame(maxWidth: .infinity)
                            case .failure(_):
                                Text("图片加载失败").font(.app(17.5)).foregroundColor(cFaint)
                            default:
                                ProgressView()
                            }
                        }
                    }
                }
                if !analysis.isEmpty || !context.isEmpty {
                    if !analysis.isEmpty {
                        detailCard(title: "AI 识别与分析") {
                            VStack(alignment: .leading, spacing: 8) {
                                kv("识别口令", str(item["code"]))
                                let conf = num(item["confidence"])
                                if conf > 0 {
                                    kv("置信度", String(format: "%.0f%%", conf), color: cGreen)
                                }
                                Text("分析").font(.app(15.6)).foregroundColor(cMuted)
                                Text(analysis)
                                    .font(.app(17.5)).foregroundColor(Color(hex: 0x303238))
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !context.isEmpty {
                        detailCard(title: "群聊记录（原文 · 发给 DeepSeek 的上下文）") {
                            Text(context)
                                .font(.app(16))
                                .foregroundColor(Color(hex: 0x303238))
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    detailCard(title: "触发信息") {
                        VStack(alignment: .leading, spacing: 8) {
                            kv("口令", str(item["code"]))
                            kv("时间", str(item["time"]))
                            kv("触发规则", triggerText(item))
                            let txt = str(item["text"])
                            if !txt.isEmpty { kv("原文", txt) }
                            let g = str(item["group"])
                            if !g.isEmpty { kv("群", g) }
                            let s = str(item["sender"])
                            if !s.isEmpty { kv("发送人", s) }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 100)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cBg)
    }

    private func triggerText(_ it: [String: Any]) -> String {
        let ch = str(it["channel"])
        let rule = str(it["rule"])
        if !ch.isEmpty { return rule.isEmpty ? ch : (ch + " · " + rule) }
        return str(it["trigger"])
    }

    private func kv(_ k: String, _ v: String, color: Color = cInk) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(k).font(.app(15.6)).foregroundColor(cMuted).frame(width: 90, alignment: .leading)
            Text(v).font(.app(17.5, .semibold)).foregroundColor(color)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func detailCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.app(13, .heavy)).kerning(1.6).foregroundColor(cFaint)
                SectionRowLine()
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 修改口令记录（长按进入）

struct RecordEditView: View {
    @ObservedObject var store: Store
    let item: [String: Any]
    var onClose: () -> Void

    struct EditRow: Identifiable {
        let id: String
        let device: String
        let original: String
        var text: String
        let isNew: Bool
    }

    @State private var rows: [EditRow] = []
    @State private var inited: Bool = false
    @State private var addDevice: String = ""
    @State private var addAmount: String = ""
    @State private var saving: Bool = false
    @State private var errText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button { save() } label: {
                    Text(saving ? "保存中…" : "保存").font(.app(19.2, .semibold)).foregroundColor(cInk)
                }.buttonStyle(.plain).disabled(saving)
            }
            .padding(.bottom, 8)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(str(item["code"])).font(.app(24.5, .bold)).foregroundColor(cInk)
                    Text("时间 " + str(item["time"])).font(.app(17.5)).foregroundColor(cFaint)
                        .padding(.top, 4).padding(.bottom, 12)
                    ForEach($rows) { $row in
                        HStack(spacing: 12) {
                            Text(row.device).font(.app(19.2, .semibold)).foregroundColor(cInk)
                            Spacer(minLength: 8)
                            TextField("金额", text: $row.text)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.app(19.2, .bold))
                                .foregroundColor(cBlue)
                                .frame(width: 130)
                                .padding(.horizontal, 10)
                                .frame(height: 38)
                                .background(RoundedRectangle(cornerRadius: 9).fill(cSurface2))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(cLine, lineWidth: 1))
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { SectionRowLine() }
                    }
                    Text("添加设备领取金额").font(.app(17.5, .semibold)).foregroundColor(cMuted)
                        .padding(.top, 18).padding(.bottom, 8)
                    if availDevices.isEmpty {
                        Text("没有可添加的柳枝设备").font(.app(17.5)).foregroundColor(cFaint)
                    } else {
                        HStack(spacing: 10) {
                            Menu {
                                ForEach(availDevices, id: \.self) { d in
                                    Button(d) { addDevice = d }
                                }
                            } label: {
                                Text(addDevice.isEmpty ? "选择设备" : addDevice)
                                    .font(.app(19.2, .semibold))
                                    .foregroundColor(cInk)
                                    .padding(.horizontal, 12)
                                    .frame(height: 38)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(cSurface2))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(cLine, lineWidth: 1))
                            }
                            TextField("金额", text: $addAmount)
                                .keyboardType(.decimalPad)
                                .font(.app(19.2))
                                .padding(.horizontal, 10)
                                .frame(width: 120, height: 38)
                                .background(RoundedRectangle(cornerRadius: 9).fill(cSurface2))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(cLine, lineWidth: 1))
                            Button {
                                addRow()
                            } label: {
                                Text("添加")
                                    .font(.app(17.5, .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .frame(height: 38)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(cInk))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !errText.isEmpty {
                        Text(errText).font(.app(17.5)).foregroundColor(cRed).padding(.top, 10)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cBg)
        .onAppear { initRows() }
    }

    private var prioDevices: [String] {
        let devs = (store.kouling?["devices"] as? [[String: Any]]) ?? []
        return devs.map { str($0["name"]) }.filter { !$0.isEmpty }
    }

    private var availDevices: [String] {
        let used = Set(rows.map { $0.device })
        return prioDevices.filter { !used.contains($0) }
    }

    private func initRows() {
        guard !inited else { return }
        inited = true
        let devs = (item["devices"] as? [[String: Any]]) ?? []
        rows = devs.map { dv in
            let d = str(dv["device"])
            let a = num(dv["amount"])
            let t = a > 0 ? String(format: "%.2f", a) : ""
            return EditRow(id: d, device: d, original: t, text: t, isNew: false)
        }
    }

    private func addRow() {
        errText = ""
        let d = addDevice
        if d.isEmpty { errText = "请选择设备"; return }
        let t = addAmount.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(t), v >= 0 else { errText = "金额格式不对"; return }
        if rows.contains(where: { $0.device == d }) { errText = "该设备已在列表里"; return }
        rows.append(EditRow(id: d, device: d, original: "", text: String(format: "%.2f", v), isNew: true))
        addAmount = ""
        addDevice = ""
    }

    private func save() {
        errText = ""
        let code = str(item["code"])
        var changes: [(String, Double)] = []
        for r in rows {
            let t = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            guard let v = Double(t), v >= 0 else {
                errText = "金额格式不对：" + r.device
                return
            }
            if !r.isNew && t == r.original { continue }
            changes.append((r.device, v))
        }
        if changes.isEmpty { onClose(); return }
        saving = true
        Task {
            do {
                for (d, v) in changes {
                    try await store.editRecord(code: code, device: d, amount: v)
                }
                await store.loadKouling()
                await MainActor.run {
                    saving = false
                    onClose()
                }
            } catch {
                await MainActor.run {
                    saving = false
                    errText = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 全屏图片查看（点击详情页原图放大，双指缩放，点一下关闭）

struct FullScreenImageView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFit()
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { v in scale = min(max(lastScale * v, 1), 5) }
                                .onEnded { _ in lastScale = scale }
                        )
                case .failure(_):
                    Text("图片加载失败").font(.app(17.5)).foregroundColor(.white)
                default:
                    ProgressView().tint(.white)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .statusBarHidden(true)
    }
}
