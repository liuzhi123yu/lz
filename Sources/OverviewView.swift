import SwiftUI

struct OverviewView: View {
    @ObservedObject var store: Store
    var active: Bool = true
    @State private var toastText: String? = nil

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                AppHeader(store: store) { ok in
                    if ok { showToast("刷新完成") }
                }
                if !store.runMessage.isEmpty {
                    Text(store.runMessage)
                        .font(.app(19.2))
                        .foregroundColor(cMuted)
                        .padding(.bottom, 10)
                }
                if let d = store.overview {
                    overviewContent(d)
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
        .refreshable { await store.loadOverview() }
        .onChange(of: active) { on in
            if on { Task { await store.loadOverview() } }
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

    private func showToast(_ text: String) {
        toastText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toastText == text { toastText = nil }
        }
    }

    @ViewBuilder
    private func overviewContent(_ d: [String: Any]) -> some View {
        let today = (d["today"] as? [String: Any]) ?? [:]
        let kami = (d["kami"] as? [String: Any]) ?? [:]
        let month = (d["month"] as? [String: Any]) ?? [:]
        let week = (d["week"] as? [[String: Any]]) ?? []
        let tops = (d["tops"] as? [[String: Any]]) ?? []
        let pay = num(today["pay"])
        let profit = num(kami["profit"])
        let marginText: String = pay > 0 ? String(format: "%.1f%%", profit / pay * 100) : "—"
        let savedAt = str(today["saved_at"])
        let note = savedAt.isEmpty ? "等待数据更新" : "数据更新于 " + savedAt
        let trendTotal = week.filter { !((($0["empty"] as? Bool) ?? false)) }.reduce(0.0) { $0 + num($1["profit"]) }

        VStack(alignment: .leading, spacing: 0) {
            // Hero
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("TODAY'S OVERVIEW")
                        .font(.app(15.6, .heavy)).kerning(2.2)
                        .foregroundColor(Color(hex: 0xAEB4BD))
                    Text("今天的经营表现")
                        .font(.app(33.2, .bold))
                        .foregroundColor(.white)
                    Text(note)
                        .font(.app(19.2))
                        .foregroundColor(Color(hex: 0xB8BDC6))
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 5) {
                    Text("今日成交")
                        .font(.app(17.5))
                        .foregroundColor(Color(hex: 0xB8BDC6))
                    Text(money(pay))
                        .font(.app(59.5, .heavy))
                        .foregroundColor(.white)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 21)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(cInk))
            .padding(.bottom, 12)

            // Metrics
            HStack(alignment: .top, spacing: 10) {
                MetricCard(label: "卡券利润", value: money(profit), sub: "利润率 " + marginText, color: cBlue)
                MetricCard(label: "今日订单", value: commaNumber(num(today["orders"])), sub: "已完成 " + commaNumber(num(today["paid_orders"])), color: cGreen)
                MetricCard(label: "待收货金额", value: money(num(today["total_pending"])), sub: commaNumber(num(today["pending"])) + " 笔待收货", color: cOrange)
                MetricCard(label: "本月净利", value: money(num(month["profit"])), sub: commaNumber(num(month["orders"])) + " 笔订单", color: cPurple)
            }
            .padding(.bottom, 12)

            // Trend
            PanelBox {
                VStack(alignment: .leading, spacing: 0) {
                    PanelHeading(eyebrow: "TREND", title: "本月利润走势", meta: money(trendTotal))
                        .padding(.bottom, 15)
                    HStack(alignment: .center, spacing: 14) {
                        TrendChartView(rows: week)
                            .frame(maxWidth: .infinity)
                            .frame(height: 190)
                        TrendListView(rows: week)
                    }
                }
            }
            .padding(.bottom, 12)

            // Bottom two columns
            HStack(alignment: .top, spacing: 12) {
                PanelBox {
                    VStack(alignment: .leading, spacing: 0) {
                        PanelHeading(eyebrow: "PRODUCTS", title: "利润贡献", meta: "按利润排序")
                            .padding(.bottom, 12)
                        ProductsListView(rows: tops)
                    }
                }
                PanelBox {
                    VStack(alignment: .leading, spacing: 0) {
                        PanelHeading(eyebrow: "MONTH", title: "本月累计")
                            .padding(.bottom, 12)
                        SummaryListView(month: month)
                    }
                }
                .frame(width: 280)
            }
        }
    }
}

struct MetricCard: View {
    let label: String
    let value: String
    let sub: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.app(19.2)).foregroundColor(cMuted)
            Text(value)
                .font(.app(42, .heavy))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .monospacedDigit()
                .padding(.top, 8)
            Text(sub).font(.app(17.5)).foregroundColor(cFaint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 7)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cLine, lineWidth: 1))
    }
}

struct TrendChartView: View {
    let rows: [[String: Any]]
    @State private var sel: Int? = nil

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                guard !rows.isEmpty else { return }
                let W: CGFloat = 600
                let H: CGFloat = 200
                let padL: CGFloat = 66
                let padR: CGFloat = 16
                let padT: CGFloat = 16
                let padB: CGFloat = 30
                let scale = min(size.width / W, size.height / H)
                let ox = (size.width - W * scale) / 2
                let oy = (size.height - H * scale) / 2

                let vals: [Double] = rows.map { num($0["profit"]) }
                let vmin = min(0.0, vals.min() ?? 0)
                let vmax = max(0.0, vals.max() ?? 0)
                let span = (vmax - vmin) > 0 ? (vmax - vmin) : 1.0

                func px(_ i: Int) -> CGFloat {
                    if rows.count <= 1 { return (padL + W - padR) / 2 }
                    return padL + CGFloat(i) * (W - padL - padR) / CGFloat(rows.count - 1)
                }
                func py(_ v: Double) -> CGFloat {
                    return padT + CGFloat((vmax - v) / span) * (H - padT - padB)
                }

                ctx.translateBy(x: ox, y: oy)
                ctx.scaleBy(x: scale, y: scale)

                // grid + y labels
                for k in 0...3 {
                    let v = vmin + (vmax - vmin) * Double(k) / 3.0
                    let y = py(v)
                    var p = Path()
                    p.move(to: CGPoint(x: padL, y: y))
                    p.addLine(to: CGPoint(x: W - padR, y: y))
                    ctx.stroke(p, with: .color(cLine), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                    ctx.draw(Text(money(v)).font(.system(size: 13)).foregroundColor(cMuted),
                             at: CGPoint(x: padL - 8, y: y), anchor: .trailing)
                }

                // average line
                if !vals.isEmpty {
                    let avg = vals.reduce(0, +) / Double(vals.count)
                    let ay = py(avg)
                    var ap = Path()
                    ap.move(to: CGPoint(x: padL, y: ay))
                    ap.addLine(to: CGPoint(x: W - padR, y: ay))
                    ctx.stroke(ap, with: .color(cOrange), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    ctx.draw(Text("平均 " + money(avg)).font(.system(size: 13, weight: .semibold)).foregroundColor(cOrange),
                             at: CGPoint(x: W - padR, y: ay - 5), anchor: .bottomTrailing)
                }

                // curve
                if vals.count > 1 {
                    var line = Path()
                    for i in vals.indices {
                        let pt = CGPoint(x: px(i), y: py(vals[i]))
                        if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
                    }
                    ctx.stroke(line, with: .color(cBlue),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }

                // dots
                for i in vals.indices {
                    let c = CGPoint(x: px(i), y: py(vals[i]))
                    let r: CGFloat = 3.4
                    let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                    ctx.fill(circle, with: .color(.white))
                    ctx.stroke(circle, with: .color(cBlue), lineWidth: 2.5)
                }

                // selection mark
                if let s = sel, s >= 0, s < rows.count {
                    let x = px(s)
                    let y = py(vals[s])
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: padT))
                    line.addLine(to: CGPoint(x: x, y: H - padB))
                    ctx.stroke(line, with: .color(cBlue.opacity(0.45)),
                               style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    let r: CGFloat = 6.5
                    let ring = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    ctx.fill(ring, with: .color(cBlue))
                    ctx.stroke(ring, with: .color(.white), lineWidth: 2)
                    let row = rows[s]
                    let d = str(row["date"])
                    let ds = d.count >= 10 ? String(d.suffix(5)) : d
                    let lx = min(max(x, padL + 60), W - padR - 60)
                    let ly = max(y - 14, padT + 14)
                    ctx.draw(Text(ds + "  " + money(num(row["profit"])))
                                .font(.system(size: 14, weight: .semibold)).foregroundColor(cInk),
                             at: CGPoint(x: lx, y: ly), anchor: .center)
                }

                // x labels
                for i in rows.indices {
                    if i == 0 || i == rows.count - 1 || i % 5 == 0 {
                        let d = str(rows[i]["date"])
                        let label = d.count >= 10 ? String(d.suffix(2)) + "日" : d
                        ctx.draw(Text(label).font(.system(size: 13)).foregroundColor(cMuted),
                                 at: CGPoint(x: px(i), y: H - 8), anchor: .center)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        guard !rows.isEmpty else { return }
                        let size = geo.size
                        let W: CGFloat = 600
                        let H: CGFloat = 200
                        let padL: CGFloat = 66
                        let padR: CGFloat = 16
                        let scale = min(size.width / W, size.height / H)
                        let ox = (size.width - W * scale) / 2
                        let bx = (value.location.x - ox) / max(scale, 0.001)
                        let n = rows.count
                        let step: CGFloat = n > 1 ? (W - padL - padR) / CGFloat(n - 1) : 1
                        var idx = n > 1 ? Int(round((bx - padL) / step)) : 0
                        idx = max(0, min(n - 1, idx))
                        sel = idx
                    }
            )
        }
    }
}

struct TrendListView: View {
    let rows: [[String: Any]]

    private var list: [[String: Any]] {
        return Array(rows.filter { !((($0["empty"] as? Bool) ?? false)) }.reversed())
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(String(str(row["date"]).suffix(5)))
                            .font(.app(15))
                            .foregroundColor(cMuted)
                        Spacer(minLength: 8)
                        Text(money(num(row["profit"])))
                            .font(.app(15, .semibold))
                            .foregroundColor(cInk)
                            .monospacedDigit()
                    }
                }
            }
        }
        .frame(width: 150)
        .frame(maxHeight: 200)
        .overlay(alignment: .bottom) {
            if list.isEmpty {
                Text("暂无趋势数据").font(.app(17.5)).foregroundColor(cFaint)
            }
        }
    }
}

struct ProductsListView: View {
    let rows: [[String: Any]]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        Text(str(row["name"]))
                            .font(.app(21, .semibold))
                            .foregroundColor(Color(hex: 0x303238))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(money(num(row["profit"])))
                            .font(.app(21, .bold))
                            .foregroundColor(cBlue)
                            .monospacedDigit()
                        Text(commaNumber(num(row["total"])) + " 笔")
                            .font(.app(17.5))
                            .foregroundColor(cFaint)
                            .frame(width: 54, alignment: .trailing)
                    }
                    .padding(.vertical, 11)
                    .overlay(alignment: .bottom) { SectionRowLine() }
                }
            }
        }
        .frame(maxHeight: 230)
        .overlay {
            if rows.isEmpty {
                Text("暂无商品数据").font(.app(17.5)).foregroundColor(cFaint)
            }
        }
    }
}

struct SummaryListView: View {
    let month: [String: Any]

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.app(21)).foregroundColor(cMuted)
            Spacer()
            Text(value)
                .font(.app(26.2, .bold))
                .foregroundColor(cInk)
                .monospacedDigit()
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { SectionRowLine() }
    }

    var body: some View {
        VStack(spacing: 0) {
            row("成交额", money(num(month["pay"])))
            row("成本", money(num(month["cost"])))
            row("净利", money(num(month["profit"])))
            row("订单", commaNumber(num(month["orders"])) + " 笔")
        }
    }
}
