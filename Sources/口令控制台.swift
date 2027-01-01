import SwiftUI

struct Force2Schedule: Identifiable, Codable, Equatable {
    let id: String
    let code: String
    let intervalMin: Double
    let devices: [String]
    let startAt: Double
    let endAt: Double
    let enabled: Bool
    let nextAt: Double
    let createdAt: Double

    enum CodingKeys: String, CodingKey {
        case id, code, devices, enabled
        case intervalMin = "interval_min"
        case startAt = "start_at"
        case endAt = "end_at"
        case nextAt = "next_at"
        case createdAt = "created_at"
    }
}

struct KoulingConsoleView: View {
    @ObservedObject var store: Store
    var active: Bool = true

    @AppStorage("console_last_send_code") private var sendCode: String = ""
    @State private var sendMessage = ""
    @State private var sendBusy = false

    @State private var intervalText = "11"
    @State private var startDate: Date = KoulingConsoleView.defaultStartDate()
    @State private var endDate: Date = KoulingConsoleView.defaultEndDate()
    @State private var startsImmediately = false
    @State private var scheduleMessage = ""
    @State private var scheduleBusy = false
    @State private var schedules: [Force2Schedule] = []
    @State private var loadingSchedules = false

    private let defaultDevices = ["林乐琛", "林乐琛2", "林乐琛3", "林乐琛4", "林乐琛5", "清欢", "qing2", "qing5", "PCNM00", "PCNM00-2", "V2136A-2", "V2055A-2"]
    private let inputBg = Color(hex: 0xF7F8FA)
    private let inputLine = Color(hex: 0xECEEF1)
    private let rowLine = Color(hex: 0xF2F3F5)

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                header
                immediateCard
                scheduleCard
                jobsCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 130)
        }
        .background(cBg.ignoresSafeArea())
        .refreshable { await refreshSchedules() }
        .task(id: active) {
            guard active else { return }
            await refreshSchedules()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { await refreshSchedules() }
            }
        }
    }

    // 默认开始时间：当天 05:58（已过则次日 05:58）
    private static func defaultStartDate() -> Date {
        let cal = Calendar.current
        let now = Date()
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = 5
        comps.minute = 58
        comps.second = 0
        var d = cal.date(from: comps) ?? now.addingTimeInterval(3600)
        if d <= now {
            d = cal.date(byAdding: .day, value: 1, to: d) ?? d
        }
        return d
    }

    // 默认结束时间：开始当天 23:50
    private static func defaultEndDate() -> Date {
        let cal = Calendar.current
        let start = defaultStartDate()
        var comps = cal.dateComponents([.year, .month, .day], from: start)
        comps.hour = 23
        comps.minute = 50
        comps.second = 0
        return cal.date(from: comps) ?? start.addingTimeInterval(3600)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("口令控制台")
                    .font(.app(26, .bold))
                    .foregroundColor(cInk)
                Text("立即下发 · 定时任务")
                    .font(.app(15))
                    .foregroundColor(cFaint)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var rowDivider: some View {
        Rectangle().fill(rowLine).frame(height: 1)
    }

    private var immediateCard: some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("立即下发")
                    .font(.app(18, .semibold))
                    .foregroundColor(cInk)
                HStack(spacing: 10) {
                    TextField("输入口令", text: $sendCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .font(.app(18))
                        .foregroundColor(cInk)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 12).fill(inputBg))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(inputLine, lineWidth: 1))
                        .accessibilityLabel("口令")
                    Button { sendNow() } label: {
                        Text(sendBusy ? "下发中…" : "下发")
                            .font(.app(17, .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 22)
                            .frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 12).fill(cInk))
                    }
                    .buttonStyle(.plain)
                    .disabled(sendBusy)
                    .accessibilityLabel("立即下发口令")
                }
                if !sendMessage.isEmpty {
                    Text(sendMessage)
                        .font(.app(15))
                        .foregroundColor(sendMessage.hasPrefix("已") ? cGreen : cRed)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var scheduleCard: some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("定时下发")
                        .font(.app(18, .semibold))
                        .foregroundColor(cInk)
                    Spacer(minLength: 8)
                    Text("至少 1 分钟")
                        .font(.app(14))
                        .foregroundColor(cFaint)
                }
                .padding(.bottom, 12)
                HStack(spacing: 10) {
                    TextField("输入口令", text: $sendCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .font(.app(17))
                        .foregroundColor(cInk)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12).fill(inputBg))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(inputLine, lineWidth: 1))
                    TextField("间隔分钟", text: $intervalText)
                        .keyboardType(.numberPad)
                        .font(.app(17, .semibold))
                        .foregroundColor(cInk)
                        .multilineTextAlignment(.center)
                        .frame(width: 118, height: 44)
                        .background(RoundedRectangle(cornerRadius: 12).fill(inputBg))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(inputLine, lineWidth: 1))
                }
                .padding(.bottom, 6)
                rowDivider
                HStack {
                    Text("立即开始")
                        .font(.app(16.5))
                        .foregroundColor(Color(hex: 0x303238))
                    Spacer()
                    Toggle("", isOn: $startsImmediately)
                        .labelsHidden()
                        .tint(cInk)
                }
                .frame(minHeight: 46)
                if !startsImmediately {
                    rowDivider
                    DatePicker("开始时间", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                        .font(.app(16.5))
                        .frame(minHeight: 46)
                }
                rowDivider
                DatePicker("结束时间", selection: $endDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    .font(.app(16.5))
                    .frame(minHeight: 46)
                rowDivider
                HStack {
                    Spacer()
                    Button { createSchedule() } label: {
                        Text(scheduleBusy ? "创建中…" : "创建任务")
                            .font(.app(16, .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 20)
                            .frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 12).fill(cInk))
                    }
                    .buttonStyle(.plain)
                    .disabled(scheduleBusy)
                    .accessibilityLabel("创建定时任务")
                }
                .padding(.top, 12)
                if !scheduleMessage.isEmpty {
                    Text(scheduleMessage)
                        .font(.app(15))
                        .foregroundColor(scheduleMessage.hasPrefix("已") ? cGreen : cRed)
                        .padding(.top, 8)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var jobsCard: some View {
        PanelBox {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("定时任务")
                        .font(.app(18, .semibold))
                        .foregroundColor(cInk)
                    Spacer(minLength: 8)
                    if !schedules.isEmpty {
                        Text("\(schedules.count) 个")
                            .font(.app(14))
                            .foregroundColor(cFaint)
                    }
                }
                .padding(.bottom, 10)
                if schedules.isEmpty {
                    Text(loadingSchedules ? "正在加载…" : "暂无定时任务")
                        .font(.app(15))
                        .foregroundColor(cFaint)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(schedules) { job in
                            jobRow(job)
                            if job.id != schedules.last?.id { rowDivider.padding(.vertical, 12) }
                        }
                    }
                }
            }
        }
    }

    private func jobRow(_ job: Force2Schedule) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(job.code)
                    .font(.app(19, .semibold))
                    .foregroundColor(cInk)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(job.enabled ? "运行中" : "已停止")
                    .font(.app(14, .semibold))
                    .foregroundColor(job.enabled ? cGreen : cMuted)
            }
            Text("每 \(formatInterval(job.intervalMin)) 分钟")
                .font(.app(15))
                .foregroundColor(cMuted)
                .padding(.top, 6)
            HStack {
                Text("下次 " + dateText(job.nextAt))
                    .font(.app(14))
                    .foregroundColor(cFaint)
                Spacer()
                Button {
                    stopSchedule(job)
                } label: {
                    Text("停止任务")
                        .font(.app(15, .semibold))
                        .foregroundColor(cRed)
                        .padding(.vertical, 6)
                        .padding(.leading, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("停止口令 \(job.code) 的定时任务")
            }
            .padding(.top, 6)
        }
        .padding(.vertical, 6)
    }

    private func sendNow() {
        let code = koulingNormalize(sendCode)
        if let error = koulingValidate(code) {
            sendMessage = error
            return
        }
        sendBusy = true
        sendMessage = ""
        Task {
            do {
                let result = try await store.sendForce2(code)
                let seq = result["seq"].map { str($0) } ?? ""
                sendMessage = seq.isEmpty ? "已下发" : "已下发 · 序号 \(seq)"
                sendCode = code
            } catch {
                sendMessage = error.localizedDescription
            }
            sendBusy = false
        }
    }

    private func createSchedule() {
        let code = koulingNormalize(sendCode)
        if let error = koulingValidate(code) {
            scheduleMessage = error
            return
        }
        guard let interval = Double(intervalText.trimmingCharacters(in: .whitespacesAndNewlines)), interval >= 1, interval <= 1440 else {
            scheduleMessage = "间隔必须是 1 到 1440 分钟"
            return
        }
        let start = startsImmediately ? 0 : startDate.timeIntervalSince1970
        let end = endDate.timeIntervalSince1970
        guard end > (startsImmediately ? Date().timeIntervalSince1970 : start) else {
            scheduleMessage = "结束时间必须晚于开始时间"
            return
        }
        scheduleBusy = true
        scheduleMessage = ""
        Task {
            do {
                _ = try await store.createForce2Schedule(
                    code: code,
                    intervalMin: interval,
                    devices: defaultDevices,
                    startAt: start,
                    endAt: end
                )
                scheduleMessage = "已创建定时任务"
                await refreshSchedules()
            } catch {
                scheduleMessage = error.localizedDescription
            }
            scheduleBusy = false
        }
    }

    private func stopSchedule(_ job: Force2Schedule) {
        Task {
            do {
                try await store.deleteForce2Schedule(id: job.id)
                await refreshSchedules()
            } catch {
                scheduleMessage = error.localizedDescription
            }
        }
    }

    private func refreshSchedules() async {
        loadingSchedules = true
        defer { loadingSchedules = false }
        do {
            schedules = try await store.loadForce2Schedules()
        } catch {
            if schedules.isEmpty { scheduleMessage = error.localizedDescription }
        }
    }

    private func dateText(_ timestamp: Double) -> String {
        guard timestamp > 0 else { return "待定" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: timestamp))
    }

    private func formatInterval(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}
