import SwiftUI
import UIKit

@MainActor
final class Store: ObservableObject {
    @Published var overview: [String: Any]?
    @Published var kouling: [String: Any]?
    @Published var prices: [[String: Any]] = []
    @Published var imgCodes: [[String: Any]] = []
    @Published var runMessage: String = ""
    @Published var refreshing: Bool = false
    @Published var toastText: String? = nil
    @Published var dshActive: Bool = false
    @Published var dshBusy: Bool = false
    @Published var dshBusyLabel: String = ""
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid

    private let base = "http://82.157.149.93/liuzhi"
    // 口令控制台使用根路径接口。保持现有 /liuzhi 基地址不变，避免影响其他页面。
    private let forceBase = "http://82.157.149.93"
    private var overviewRequest = 0
    private var koulingRequest = 0
    private var imageCodesRequest = 0
    private var pricesRequest = 0

    func showToast(_ text: String) {
        toastText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if self.toastText == text { self.toastText = nil }
        }
    }
    private func makeError(_ msg: String) -> NSError {
        return NSError(domain: "board", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])
    }

    func get(_ path: String) async throws -> [String: Any] {
        guard let url = URL(string: base + path) else { throw makeError("网址错误") }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw makeError("HTTP \(status)")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw makeError("接口返回异常")
        }
        return obj
    }

    func post(_ path: String, body: [String: Any], headers: [String: String] = [:]) async throws -> [String: Any] {
        guard let url = URL(string: base + path) else { throw makeError("网址错误") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw makeError("HTTP \(status)")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw makeError("接口返回异常")
        }
        if let err = obj["error"] as? String, !err.isEmpty { throw makeError(err) }
        return obj
    }

    // MARK: - 口令控制台（根路径 80 端口接口）

    private func forceRequest(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        guard let url = URL(string: forceBase + path) else { throw makeError("网址错误") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = method == "GET" ? 25 : 30
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw makeError("接口返回异常") }
        guard (200..<300).contains(http.statusCode) else {
            var message = "HTTP \(http.statusCode)"
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = obj["error"] as? String, !error.isEmpty {
                message = error
            }
            throw makeError(message)
        }
        return data
    }

    func sendForce2(_ code: String) async throws -> [String: Any] {
        let data = try await forceRequest("/force2_send", method: "POST", body: ["code": code])
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw makeError("接口返回异常")
        }
        if let ok = obj["ok"] as? Bool, !ok {
            throw makeError((obj["error"] as? String) ?? "下发失败")
        }
        return obj
    }

    func loadForce2Schedules() async throws -> [Force2Schedule] {
        let data = try await forceRequest("/force2_schedules")
        return try JSONDecoder().decode([Force2Schedule].self, from: data)
    }

    func createForce2Schedule(code: String, intervalMin: Double, devices: [String], startAt: Double, endAt: Double) async throws -> Force2Schedule {
        let data = try await forceRequest(
            "/force2_schedules",
            method: "POST",
            body: [
                "code": code,
                "interval_min": intervalMin,
                "devices": devices,
                "start_at": startAt,
                "end_at": endAt
            ]
        )
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let job = obj["job"],
              let jobData = try? JSONSerialization.data(withJSONObject: job) else {
            throw makeError("接口返回异常")
        }
        return try JSONDecoder().decode(Force2Schedule.self, from: jobData)
    }

    func deleteForce2Schedule(id: String) async throws {
        let data = try await forceRequest("/force2_schedules/delete", method: "POST", body: ["id": id])
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = obj["ok"] as? Bool, !ok {
            throw makeError((obj["error"] as? String) ?? "停止失败")
        }
    }

    func loadOverview() async {
        overviewRequest += 1
        let request = overviewRequest
        do {
            let data = try await get("/api/data")
            guard request == overviewRequest else { return }
            overview = data
        } catch {
            if request == overviewRequest { runMessage = error.localizedDescription }
        }
    }

    func loadKouling() async {
        koulingRequest += 1
        let request = koulingRequest
        do {
            let data = try await get("/api/kouling_lin")
            guard request == koulingRequest else { return }
            kouling = data
        } catch {
            if request == koulingRequest { runMessage = error.localizedDescription }
        }
    }

    func loadImgCodes() async {
        imageCodesRequest += 1
        let request = imageCodesRequest
        do {
            let d = try await get("/api/kouling_imgpush?t=" + String(Int(Date().timeIntervalSince1970 * 1000)))
            guard request == imageCodesRequest else { return }
            imgCodes = (d["items"] as? [[String: Any]]) ?? []
        } catch {
            // 图片记录是轮询数据，保留上一次成功结果，避免短暂网络波动清空界面。
        }
    }
    func loadPrices() async {
        pricesRequest += 1
        let request = pricesRequest
        do {
            let d = try await get("/api/price_products")
            guard request == pricesRequest else { return }
            prices = (d["all"] as? [[String: Any]]) ?? []
        } catch {
            if request == pricesRequest { runMessage = error.localizedDescription }
        }
    }

    func sendKouling(_ code: String) async throws {
        let r = try await post("/api/kouling_send", body: ["code": code])
        if let ok = r["ok"] as? Bool, ok == false {
            throw makeError((r["error"] as? String) ?? "发送失败")
        }
    }

    func togglePrice(name: String, kind: String, enabled: Bool) async throws {
        let r = try await post("/api/price_product_toggle", body: ["name": name, "kind": kind, "enabled": enabled])
        if let ok = r["ok"] as? Bool, ok == false {
            throw makeError((r["error"] as? String) ?? "切换失败")
        }
    }

    @discardableResult
    func runRefresh() async -> Bool {
        if refreshing { return false }
        refreshing = true
        runMessage = "正在刷新数据"
        let app = UIApplication.shared
        bgTaskId = app.beginBackgroundTask(withName: "JingYingRefresh") { [weak self] in
            Task { @MainActor in
                guard let self = self, self.bgTaskId != .invalid else { return }
                UIApplication.shared.endBackgroundTask(self.bgTaskId)
                self.bgTaskId = .invalid
            }
        }
        defer {
            refreshing = false
            if bgTaskId != .invalid {
                app.endBackgroundTask(bgTaskId)
                bgTaskId = .invalid
            }
        }
        do {
            let r = try await post("/api/run", body: [:], headers: ["X-Run": "1"])
            if let busy = r["busy"] as? Bool, busy {
                runMessage = (r["reason"] as? String) ?? "已有任务运行中"
                return false
            }
            var finished = false
            for _ in 0..<45 {
                try await Task.sleep(nanoseconds: 1_200_000_000)
                let st = try await get("/api/run_status")
                if let running = st["running"] as? Bool, !running {
                    finished = true
                    break
                }
            }
            guard finished else {
                runMessage = "刷新超时，后台任务仍在运行"
                return false
            }
            try await loadOverviewIfPossible()
            runMessage = "数据已更新"
            return true
        } catch {
            runMessage = error.localizedDescription
            return false
        }
    }

    private func loadOverviewIfPossible() async throws {
        overviewRequest += 1
        let request = overviewRequest
        let data = try await get("/api/data")
        guard request == overviewRequest else { return }
        overview = data
    }

    // MARK: - DSH 控制（吃大米饭 = 运行中，躺着睡觉中 = 已停止）

    func loadDshStatus() async {
        do {
            let d = try await get("/api/dsh_status")
            dshActive = (d["active"] as? Bool) ?? false
        } catch {}
    }

    func toggleDsh() async {
        if dshBusy { return }
        dshBusy = true
        defer { dshBusy = false }
        do {
            let st = try await get("/api/dsh_status")
            let on = (st["active"] as? Bool) ?? false
            if on {
                dshBusyLabel = "关闭中"
                _ = try await post("/api/dsh_stop", body: [:])
                var done = false
                for _ in 0..<24 {
                    try await Task.sleep(nanoseconds: 500_000_000)
                    let s = try await get("/api/dsh_status")
                    if !((s["active"] as? Bool) ?? false) { done = true; break }
                }
                dshActive = !done
                showToast(done ? "关闭成功" : "关闭失败")
            } else {
                dshBusyLabel = "开启中"
                _ = try await post("/api/dsh_start", body: [:])
                var done = false
                for _ in 0..<30 {
                    try await Task.sleep(nanoseconds: 500_000_000)
                    let s = try await get("/api/dsh_status")
                    if (s["active"] as? Bool) ?? false { done = true; break }
                }
                dshActive = done
                showToast(done ? "开启成功" : "开启失败")
            }
        } catch {
            showToast("操作失败")
        }
    }

    // MARK: - 下发记录 / 修改口令记录

    func loadDispatchLog() async -> [[String: Any]] {
        do {
            let d = try await get("/api/kouling_dispatch_log")
            return (d["items"] as? [[String: Any]]) ?? []
        } catch {
            return []
        }
    }

    func editRecord(code: String, device: String, amount: Double) async throws {
        let r = try await post("/api/kouling_record_edit", body: ["code": code, "device": device, "amount": amount])
        if let ok = r["ok"] as? Bool, ok == false {
            throw makeError((r["error"] as? String) ?? "保存失败")
        }
    }
}
