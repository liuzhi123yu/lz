import SwiftUI
import AVFoundation
import UIKit
import Combine

// MARK: - 网络 + 缓存

enum ChatNet {
    static let base = "http://82.157.149.93:8081"
    static func loadData(_ url: URL, timeout: TimeInterval = 30) async -> Data? {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        do {
            let (d, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else { return nil }
            return d
        } catch { return nil }
    }
}

final class ChatCache {
    static let shared = ChatCache()
    private let mem = NSCache<NSString, UIImage>()
    let dir: URL

    init() {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("chatmedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        dir = u
    }

    static func tsKey(_ ts: Double) -> String { return String(format: "%.3f", ts) }

    // 时间戳可能在不同群聊中重复，缓存键必须同时包含群聊和消息身份。
    private static func component(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func mediaKey(gid: String, mid: String, ts: Double) -> String {
        let identity = mid.isEmpty ? tsKey(ts) : mid
        return "g_\(component(gid))_m_\(component(identity))"
    }

    private static func groupPrefix(_ gid: String) -> String {
        "g_\(component(gid))_"
    }

    func file(_ name: String) -> URL { return dir.appendingPathComponent(name) }

    func image(key: String) -> UIImage? {
        if let im = mem.object(forKey: key as NSString) { return im }
        if let d = try? Data(contentsOf: dir.appendingPathComponent(key)), let im = UIImage(data: d) {
            mem.setObject(im, forKey: key as NSString)
            return im
        }
        return nil
    }

    func saveImage(key: String, image: UIImage, data: Data) {
        mem.setObject(image, forKey: key as NSString)
        try? data.write(to: dir.appendingPathComponent(key))
    }

    func remove(key: String) {
        for k in ["img_" + key, "thumb_" + key, "voice_" + key + ".wav", "voice_" + key] {
            mem.removeObject(forKey: k as NSString)
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(k))
        }
    }

    func clearGroup(gid: String) {
        let prefix = ChatCache.groupPrefix(gid)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for file in files {
            let name = file.lastPathComponent
            let bare = name.replacingOccurrences(of: "^(img_|thumb_|voice_)", with: "", options: .regularExpression)
            if bare.hasPrefix(prefix) {
                mem.removeObject(forKey: name as NSString)
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    func clearAll() {
        mem.removeAllObjects()
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func trimDisk(maxBytes: Int64 = 256 * 1024 * 1024) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        var entries: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize,
                  let date = values.contentModificationDate else { continue }
            entries.append((file, Int64(size), date))
            total += Int64(size)
        }
        guard total > maxBytes else { return }
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            mem.removeObject(forKey: entry.url.lastPathComponent as NSString)
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
            if total <= maxBytes { break }
        }
    }
}

// MARK: - Model

@MainActor
final class ChatModel: ObservableObject {
    @Published var convs: [[String: Any]] = []
    @Published var msgs: [[String: Any]] = []
    @Published var loadingConvs: Bool = false
    @Published var loadingMsgs: Bool = false
    @Published var errorText: String = ""
    @Published var convError: String = ""

    static let window: Double = 600

    private let base = ChatNet.base
    private var since: Double = 0
    private var msgTask: Task<Void, Never>? = nil
    private var hidden: [String: Double] = [:]
    private var currentGid: String = ""
    private var conversationRequest = 0

    init() {
        if let raw = UserDefaults.standard.dictionary(forKey: "chat_hidden") {
            for (k, v) in raw {
                if let n = v as? NSNumber { hidden[k] = n.doubleValue }
            }
        }
    }

    private func saveHidden() { UserDefaults.standard.set(hidden, forKey: "chat_hidden") }

    func getJSON(_ path: String, timeout: TimeInterval = 30) async throws -> [String: Any] {
        guard let url = URL(string: base + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = timeout
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return obj
    }

    func postJSON(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: base + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return obj
    }

    // 屏蔽群聊（调用网页端同样的 /block_group 接口，经 /liuzhi 代理）
    func blockGroup(name: String, gid: String) async -> Bool {
        guard let url = URL(string: "http://82.157.149.93/liuzhi/api/block_group") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": name, "blocked": true])
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return false }
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any], (obj["ok"] as? Bool) == true else { return false }
            hidden[gid] = Date().timeIntervalSince1970 + 86400.0 * 3650.0
            saveHidden()
            convs.removeAll { str($0["gid"]) == gid }
            return true
        } catch { return false }
    }

    // MARK: 群列表

    func fetchConvs() async {
        conversationRequest += 1
        let request = conversationRequest
        if convs.isEmpty { loadingConvs = true }
        defer { loadingConvs = false }
        do {
            let d = try await getJSON("/all_conversations")
            guard request == conversationRequest else { return }
            let items = (d["items"] as? [[String: Any]]) ?? []
            var list: [[String: Any]] = []
            for c in items {
                let gid = str(c["gid"])
                if let del = hidden[gid] {
                    if num(c["lastTs"]) > del {
                        hidden.removeValue(forKey: gid)
                        saveHidden()
                    } else {
                        continue
                    }
                }
                list.append(c)
            }
            let nowTs = Date().timeIntervalSince1970
            var activeList: [[String: Any]] = []
            var idleList: [[String: Any]] = []
            for c in list {
                if (nowTs - num(c["lastTs"])) <= 600 { activeList.append(c) } else { idleList.append(c) }
            }
            convs = activeList + idleList
            convError = ""
        } catch {
            if request == conversationRequest, convs.isEmpty { convError = "群列表加载失败，下拉重试" }
        }
    }

    func togglePin(gid: String, pinned: Bool) async {
        if let i = convs.firstIndex(where: { str($0["gid"]) == gid }) {
            convs[i]["pinned"] = !pinned
        }
        _ = try? await postJSON("/allchat_pin", ["gid": gid, "pinned": !pinned])
        await fetchConvs()
    }

    func deleteConv(gid: String) {
        hidden[gid] = Date().timeIntervalSince1970
        saveHidden()
        convs.removeAll { str($0["gid"]) == gid }
        ChatCache.shared.clearGroup(gid: gid)
    }

    // MARK: 群消息

    private func enc(_ s: String) -> String {
        return s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    func startGroup(_ gid: String) {
        stopGroup()
        currentGid = gid
        msgs = []
        since = 0
        loadingMsgs = true
        errorText = ""
        msgTask = Task { [weak self] in
            guard let self = self else { return }
            await self.reloadGroup(gid)
            self.loadingMsgs = false
            while !Task.isCancelled {
                await self.pollOnce(gid)
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }

    }

    func stopGroup() {
        msgTask?.cancel(); msgTask = nil
    }

    func reloadGroup(_ gid: String) async {
        do {
            let d = try await getJSON("/all_messages?gid=" + enc(gid))
            guard !Task.isCancelled, currentGid == gid else { return }
            let its = (d["items"] as? [[String: Any]]) ?? []
            msgs = []
            since = 0
            merge(its)
            if its.isEmpty { since = Date().timeIntervalSince1970 }
            errorText = ""
        } catch {
            if msgs.isEmpty { errorText = "消息加载失败，下拉重试" }
        }
    }

    private func pollOnce(_ gid: String) async {
        do {
            let d = try await getJSON("/all_messages?gid=" + enc(gid) + "&wait=20&since=" + String(format: "%.3f", since), timeout: 35)
            guard !Task.isCancelled, currentGid == gid else { return }
            let its = (d["items"] as? [[String: Any]]) ?? []
            if !its.isEmpty { merge(its) }
        } catch { }
    }

    private func merge(_ its: [[String: Any]]) {
        guard !its.isEmpty else { return }
        var map: [String: [String: Any]] = [:]
        for m in msgs { map[keyOf(m)] = m }
        for m in its {
            map[keyOf(m)] = m
            let r = num(m["recv"])
            if r > since { since = r } else {
                let t = num(m["ts"])
                if t > since { since = t }
            }
        }
        var arr = Array(map.values)
        arr.sort { num($0["ts"]) < num($1["ts"]) }
        msgs = arr
    }

    private func keyOf(_ m: [String: Any]) -> String {
        let mid = str(m["mid"])
        if !mid.isEmpty { return mid }
        return ChatCache.tsKey(num(m["ts"]))
    }

    func prune() {
        let cut = Date().timeIntervalSince1970 - ChatModel.window
        var removed: [[String: Any]] = []
        var kept: [[String: Any]] = []
        for m in msgs {
            if num(m["ts"]) >= cut { kept.append(m) } else { removed.append(m) }
        }
        if !removed.isEmpty {
            msgs = kept
            for m in removed {
                ChatCache.shared.remove(key: ChatCache.mediaKey(
                    gid: currentGid,
                    mid: str(m["mid"]),
                    ts: num(m["ts"])
                ))
            }
        }
    }
}

// MARK: - 聊天入口（群列表 + 详情）

struct ChatHomeView: View {
    let active: Bool
    let refreshToken: Int
    var resetToken: Int = 0
    @StateObject private var model = ChatModel()
    @StateObject private var audio = ChatAudioPlayer()
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            ChatListView(model: model, onOpen: { gid in path.append(gid) })
                .navigationDestination(for: String.self) { gid in
                    ChatDetailView(model: model, gid: gid, refreshToken: refreshToken,
                                   name: nameFor(gid), active: active, audio: audio)
                }
        }
        .task(id: active) {
            guard active else { return }
            DispatchQueue.global(qos: .utility).async { ChatCache.shared.trimDisk() }
            while !Task.isCancelled {
                await model.fetchConvs()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .onChange(of: refreshToken) { _ in
            Task { await model.fetchConvs() }
        }
        .onChange(of: resetToken) { _ in
            path = []
        }
    }

    private func nameFor(_ gid: String) -> String {
        if let c = model.convs.first(where: { str($0["gid"]) == gid }) {
            let n = str(c["name"])
            if !n.isEmpty { return n }
        }
        return gid
    }
}

struct ChatListView: View {
    @ObservedObject var model: ChatModel
    let onOpen: (String) -> Void

    private var rows: [ChatConversationRow] {
        var seen = Set<String>()
        return model.convs.compactMap { conversation in
            let gid = str(conversation["gid"])
            guard !gid.isEmpty, seen.insert(gid).inserted else { return nil }
            return ChatConversationRow(id: gid, data: conversation)
        }
    }

    private var pinnedRows: [ChatConversationRow] {
        rows.filter { (($0.data["pinned"] as? Bool) ?? false) }
    }
    private var normalRows: [ChatConversationRow] {
        rows.filter { !(($0.data["pinned"] as? Bool) ?? false) }
    }

    var body: some View {
        GeometryReader { geo in
            let visibleHeight = ChatLayout.visibleHeight(for: geo.size.height)
            ZStack {
                List {
                    if !pinnedRows.isEmpty {
                        Section {
                            ForEach(pinnedRows) { row in rowItem(row) }
                        }
                    }
                    if !normalRows.isEmpty {
                        Section {
                            ForEach(normalRows) { row in rowItem(row) }
                        }
                    }
                }
                .frame(height: visibleHeight)
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(cLine).frame(height: 1).allowsHitTesting(false)
                }
                .refreshable { await model.fetchConvs() }

                if model.convs.isEmpty {
                    if model.loadingConvs {
                        ProgressView()
                    } else if !model.convError.isEmpty {
                        Text(model.convError).font(.app(17.5)).foregroundColor(cFaint)
                    } else {
                        Text("暂无群聊").font(.app(17.5)).foregroundColor(cFaint)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .background(cBg.ignoresSafeArea())
        }
        .navigationTitle("聊天")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func rowItem(_ row: ChatConversationRow) -> some View {
        rowView(row.data)
            .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
            .listRowSeparator(.hidden)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    model.deleteConv(gid: row.id)
                } label: {
                    Text("删除")
                }
            }
    }

    private func rowView(_ c: [String: Any]) -> some View {
        let gid = str(c["gid"])
        let name = str(c["name"])
        let ts = num(c["lastTs"])
        let isOld = (Date().timeIntervalSince1970 - ts) > 600
        let sub = isOld ? "十分钟内无消息" : str(c["lastText"])
        let pinned = (c["pinned"] as? Bool) ?? false
        let display = name.isEmpty ? gid : name
        return HStack(spacing: 18) {
            ChatAvatar(name: display, size: 60)
                .contentShape(Rectangle())
                .onTapGesture { onOpen(gid) }
            VStack(alignment: .leading, spacing: 5) {
                Text(display)
                    .font(.app(19.2, .semibold))
                    .foregroundColor(cInk)
                    .lineLimit(1)
                Text(sub)
                    .font(.app(17.5))
                    .foregroundColor(Color(hex: 0x888888))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onOpen(gid) }
            VStack(alignment: .trailing, spacing: 8) {
                Text(convTimeText(ts))
                    .font(.app(15.6))
                    .foregroundColor(Color(hex: 0xB3B6BC))
                Button {
                    Task { await model.togglePin(gid: gid, pinned: pinned) }
                } label: {
                    Text(pinned ? "★" : "☆")
                        .font(.app(19.2))
                        .foregroundColor(pinned ? Color(hex: 0xF59E0B) : Color(hex: 0x9AA5B1))
                        .frame(width: 56, height: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 22)
    }
}

private enum ChatLayout {
    // 群聊列表和聊天详情共用同一条底部基线，底部导航区域保持白色。
    // 预留一行给底部导航，实际视口比原来的 18 行少一行高度。
    static let visibleRows: CGFloat = 17
    static let navReserve: CGFloat = 108
    static let minimumRowHeight: CGFloat = 64
    static func visibleHeight(for totalHeight: CGFloat) -> CGFloat {
        let originalHeight = totalHeight - navReserve
        return max(minimumRowHeight * visibleRows, originalHeight * (17.0 / 18.0))
    }
}

private struct ChatConversationRow: Identifiable {
    let id: String
    let data: [String: Any]
}

// MARK: - 语音播放器（全局一个实例，播新的自动停旧的）

final class ChatAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var currentTs: Double? = nil
    @Published var currentKey: String? = nil
    @Published var playing: Bool = false
    @Published var loadingTs: Double? = nil
    @Published var durations: [String: Double] = [:]
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>? = nil
    private var gen: Int = 0

    func toggle(ts: Double, cacheKey: String) {
        if currentKey == cacheKey, let p = player {
            if p.isPlaying { p.pause(); playing = false } else { p.play(); playing = true }
            return
        }
        stop()
        gen += 1
        let myGen = gen
        loadingTs = ts
        task = Task { [weak self] in
            guard let self = self else { return }
            let key = cacheKey
            let file = ChatCache.shared.file("voice_" + key + ".wav")
            if !FileManager.default.fileExists(atPath: file.path),
               let data = await ChatNet.loadData(URL(string: ChatNet.base + "/voice_audio?ts=\(ts)")!, timeout: 40) {
                try? data.write(to: file)
            }
            if Task.isCancelled { return }
            DispatchQueue.main.async {
                guard self.gen == myGen else { return }
                self.loadingTs = nil
                if !FileManager.default.fileExists(atPath: file.path) { return }
                do {
                    try AVAudioSession.sharedInstance().setCategory(.playback)
                    try AVAudioSession.sharedInstance().setActive(true)
                    let p = try AVAudioPlayer(contentsOf: file)
                    p.delegate = self
                    p.prepareToPlay()
                    self.player = p
                    self.durations[cacheKey] = p.duration
                    self.currentTs = ts
                    self.currentKey = cacheKey
                    self.playing = true
                    p.play()
                } catch { }
            }
        }
    }

    func stop() {
        gen += 1
        task?.cancel(); task = nil
        player?.stop(); player = nil
        currentTs = nil
        currentKey = nil
        playing = false
        loadingTs = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            if self.player === player {
                self.player = nil
                self.currentTs = nil
                self.currentKey = nil
                self.playing = false
            }
        }
    }
}

// MARK: - 口令清洗

func chatCleanCode(_ text: String) -> String {
    return koulingNormalize(text)
}



func chatVoiceText(_ raw: String) -> String {
    let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty || t == "[语音]" || t == "语音" { return "" }
    return t
}
func chatTimeText(_ raw: String) -> String {
    if raw.count >= 14 {
        let datePart = String(raw.prefix(5))
        let hms = String(raw.suffix(8))
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        let today = f.string(from: Date())
        return datePart == today ? hms : datePart + " " + hms
    }
    return raw
}
// MARK: - 图片

struct ChatImageView: View {
    let cacheKey: String
    let ts: Double
    let onTap: (UIImage?, Double) -> Void
    @State private var thumb: UIImage?
    @State private var full: UIImage?

    var body: some View {
        Group {
            if let im = full ?? thumb {
                Image(uiImage: im)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 414, maxHeight: 230, alignment: .leading)
            } else {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(hex: 0xE5E6EA))
                    .frame(width: 220, height: 160)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .onTapGesture { onTap(full ?? thumb, ts) }
        .contextMenu {
            Button {
                if let im = full ?? thumb { UIImageWriteToSavedPhotosAlbum(im, nil, nil, nil) }
            } label: {
                Label("保存到相册", systemImage: "square.and.arrow.down")
            }
        }
        .task(id: ts) { await load() }
    }

    private func load() async {
        if let t = ChatCache.shared.image(key: "thumb_" + cacheKey) { thumb = t }
        if let f = ChatCache.shared.image(key: "img_" + cacheKey) { full = f; return }
        if thumb == nil {
            if let data = await ChatNet.loadData(URL(string: ChatNet.base + "/chat_img?ts=\(ts)&thumb=1")!),
               let im = UIImage(data: data) {
                ChatCache.shared.saveImage(key: "thumb_" + cacheKey, image: im, data: data)
                thumb = im
            }
        }
    }
}

// MARK: - 语音条

struct ChatAvatar: View {
    let name: String
    let size: CGFloat
    var body: some View {
        Text(chatAvatarChar(name))
            .font(.app(size * 0.30, .bold))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(chatAvatarColor(name)))
    }
}

struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX, y: 0))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
struct ChatVoiceBar: View {
    let cacheKey: String
    let ts: Double
    @ObservedObject var audio: ChatAudioPlayer

    private var isCurrent: Bool {
        audio.currentKey == cacheKey
    }
    private var isLoading: Bool {
        if let c = audio.loadingTs { return abs(c - ts) < 0.001 }
        return false
    }
    private var label: String {
        if let d = audio.durations[cacheKey] {
            return "语音 " + String(format: "%.0f″", max(1.0, d))
        }
        return "语音"
    }

    var body: some View {
        Button {
            audio.toggle(ts: ts, cacheKey: cacheKey)
        } label: {
            HStack(spacing: 12) {
                if isLoading {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Image(systemName: isCurrent && audio.playing ? "pause.fill" : "speaker.wave.2.fill")
                        .font(.app(19.2))
                        .foregroundColor(Color(hex: 0x39705B))
                }
                Text(label)
                    .font(.app(19.2, .semibold))
                    .foregroundColor(Color(hex: 0x39705B))
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 聊天详情

struct ChatDetailView: View {
    @ObservedObject var model: ChatModel
    let gid: String
    let refreshToken: Int
    let name: String
    let active: Bool

    @ObservedObject var audio: ChatAudioPlayer
    @State private var atBottom: Bool = true
    @State private var banner: String? = nil
    @State private var viewerTs: Double? = nil
    @State private var viewerCacheKey: String? = nil
    @State private var viewerImage: UIImage? = nil
    @State private var editTarget: [String: Any]? = nil
    @State private var editText: String = ""
    @State private var lastCount: Int = -1
    @State private var zoom: CGFloat = 1.0
    @State private var baseZoom: CGFloat = 1.0
    @State private var showBlockConfirm: Bool = false
    @State private var showBlockWords: Bool = false
    @State private var blockWords: [String] = []
    @Environment(\.dismiss) private var dismiss

    private var titleName: String {
        if !name.isEmpty && name != gid { return name }
        if let first = model.msgs.first {
            let cn = str(first["convName"])
            if !cn.isEmpty { return cn }
        }
        return name.isEmpty ? gid : name
    }
    private var rowItems: [MsgRow] {
        var out: [MsgRow] = []
        for (i, m) in model.msgs.enumerated() {
            let _txt = str(m["text"])
            if !blockWords.isEmpty && blockWords.contains(where: { !$0.isEmpty && _txt.localizedCaseInsensitiveContains($0) }) { continue }
            let mid = str(m["mid"])
            let key = mid.isEmpty ? ("ts" + ChatCache.tsKey(num(m["ts"]))) : mid
            out.append(MsgRow(id: key, idx: i, m: m))
        }
        return out
    }

    var body: some View {
        GeometryReader { outer in
            let visibleHeight = ChatLayout.visibleHeight(for: outer.size.height) - 84
            VStack(spacing: 0) {
                chatHeader
                ZStack(alignment: .bottom) {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if model.msgs.isEmpty {
                                if model.loadingMsgs {
                                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                                } else if !model.errorText.isEmpty {
                                    Text(model.errorText).font(.app(17.5)).foregroundColor(cFaint)
                                        .frame(maxWidth: .infinity).padding(.top, 40)
                                } else {
                                    Text("十分钟内无消息").font(.app(17.5)).foregroundColor(cFaint)
                                        .frame(maxWidth: .infinity).padding(.top, 40)
                                }
                            }
                            if !model.msgs.isEmpty && rowItems.isEmpty {
                                Text("消息已被屏蔽词过滤").font(.app(17.5)).foregroundColor(cFaint)
                                    .frame(maxWidth: .infinity).padding(.top, 40)
                            }
                            ForEach(rowItems) { row in
                                messageRow(idx: row.idx, m: row.m)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("bottomAnchor")
                                .background(GeometryReader { g in
                                    Color.clear.preference(key: BottomYKey.self,
                                                           value: g.frame(in: .named("chatScroll")).minY)
                                })
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 8)
                        .padding(.bottom, 0)
                    }
                    .coordinateSpace(name: "chatScroll")
                    .frame(height: visibleHeight)
                    .background(cBg)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(cLine).frame(height: 1).allowsHitTesting(false)
                    }
                    .onPreferenceChange(BottomYKey.self) { y in
                        atBottom = y >= visibleHeight - 70
                    }
                    .refreshable { await model.reloadGroup(gid) }
                    .onChange(of: model.msgs.count) { n in
                        if n == 0 { lastCount = 0; return }
                        let first = lastCount <= 0
                        lastCount = n
                        // 只在刚进入群时定位到最新；之后来新消息不自动滚动，保持当前阅读位置
                        if first {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                proxy.scrollTo("bottomAnchor", anchor: .bottom)
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                proxy.scrollTo("bottomAnchor", anchor: .bottom)
                            }
                        }
                    }
                }

                if let b = banner {
                    Text(b)
                        .font(.app(22, .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.8)))
                        .padding(.bottom, 150)
                }

                if let ts = viewerTs {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        if let im = viewerImage {
                            Image(uiImage: im).resizable().scaledToFit().padding(8)
                                .scaleEffect(zoom)
                                .gesture(MagnificationGesture()
                                    .onChanged { v in
                                        zoom = min(4.0, max(1.0, baseZoom * v))
                                    }
                                    .onEnded { _ in
                                        baseZoom = zoom
                                    })
                        } else {
                            ProgressView().tint(.white)
                        }
                    }
                    .onTapGesture {
                        viewerTs = nil
                        viewerCacheKey = nil
                        viewerImage = nil
                        zoom = 1.0
                        baseZoom = 1.0
                    }
                    .contextMenu {
                        Button {
                            if let im = viewerImage { UIImageWriteToSavedPhotosAlbum(im, nil, nil, nil) }
                        } label: {
                            Label("保存到相册", systemImage: "square.and.arrow.down")
                        }
                    }
                    .task(id: viewerCacheKey) {
                        if let key = viewerCacheKey { await loadViewer(ts, cacheKey: key) }
                    }
                }
            }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(cBg.ignoresSafeArea())
        .navigationTitle(titleName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showBlockWords = true
                    } label: {
                        Label("添加屏蔽词", systemImage: "text.badge.xmark")
                    }
                    Button(role: .destructive) {
                        showBlockConfirm = true
                    } label: {
                        Label("屏蔽群聊", systemImage: "nosign")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(cInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .confirmationDialog("屏蔽群聊", isPresented: $showBlockConfirm, titleVisibility: .visible) {
            Button("屏蔽该群聊", role: .destructive) {
                Task {
                    let ok = await model.blockGroup(name: titleName, gid: gid)
                    if ok {
                        showBanner("已屏蔽该群聊")
                        dismiss()
                    } else {
                        showBanner("屏蔽失败，请重试")
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("屏蔽后该群将不再显示在群列表中")
        }
        .sheet(isPresented: $showBlockWords) {
            BlockWordsSheet(gid: gid, words: $blockWords)
        }
        .onAppear {
            blockWords = UserDefaults.standard.stringArray(forKey: "chat_block_words_" + gid) ?? []
            if active { model.startGroup(gid) }
        }
        .onDisappear {
            audio.stop()
            model.stopGroup()
        }
        .onChange(of: active) { on in
            if on {
                model.startGroup(gid)
            } else {
                audio.stop()
                model.stopGroup()
            }
        }
        .onChange(of: refreshToken) { _ in
            Task { await model.reloadGroup(gid) }
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            if active && atBottom { model.prune() }
        }
        .onChange(of: atBottom) { on in
            if on && active { model.prune() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            audio.stop()
        }
        .alert("提交口令", isPresented: Binding(get: { editTarget != nil }, set: { if !$0 { editTarget = nil } })) {
            TextField("口令", text: $editText)
            Button("取消", role: .cancel) { editTarget = nil }
            Button("确定") {
                if let m = editTarget {
                    let c = chatCleanCode(editText)
                    editTarget = nil
                    if let err = koulingValidate(c) {
                        showBanner(err)
                    } else {
                        Task { await submitCode(c, m: m) }
                    }
                }
            }
        } message: {
            Text("可修改后提交（手动提交不推送）")
        }
    }

    // 自定义顶部栏（微信样式：返回 + 群名称 + ···）
    private var chatHeader: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 21, weight: .semibold))
                    Text("聊天")
                        .font(.app(19.2, .semibold))
                }
                .foregroundColor(Color(hex: 0x0A84FF))
                .frame(width: 92, height: 84, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 2)
            Text(titleName)
                .font(.app(19.2, .semibold))
                .foregroundColor(cInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 2)
            Menu {
                Button {
                    showBlockWords = true
                } label: {
                    Label("添加屏蔽词", systemImage: "text.badge.xmark")
                }
                Button(role: .destructive) {
                    showBlockConfirm = true
                } label: {
                    Label("屏蔽群聊", systemImage: "nosign")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(cInk)
                    .frame(width: 84, height: 84)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 84)
        .background(cBg)
        .overlay(alignment: .bottom) {
            Rectangle().fill(cLine).frame(height: 1)
        }
    }

    // MARK: 消息行

    @ViewBuilder
    private func messageRow(idx: Int, m: [String: Any]) -> some View {
        let text = str(m["text"])
        let audioURL = str(m["audio"])
        let imageURL = str(m["image"])
        let ts = num(m["ts"])
        let mediaKey = ChatCache.mediaKey(gid: gid, mid: str(m["mid"]), ts: ts)
        let sender = str(m["sender"])
        let prevSender: String = idx > 0 ? str(model.msgs[idx - 1]["sender"]) : ""
        let showWho = prevSender != sender
        VStack(alignment: .leading, spacing: 8) {
            if showWho {
                Text(sender + "  " + chatTimeText(str(m["time"])))
                    .font(.app(17.5))
                    .foregroundColor(Color(hex: 0x8A8F98))
                    .padding(.leading, 70)
            }
            HStack(alignment: .top, spacing: 13) {
                ChatAvatar(name: sender, size: 56)
                if !audioURL.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ChatVoiceBar(cacheKey: mediaKey, ts: ts, audio: audio)
                        let vt = chatVoiceText(text)
                        if !vt.isEmpty {
                            Text(vt)
                                .font(.app(19.2))
                                .foregroundColor(cInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 12)
                                .padding(.horizontal, 16)
                                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                                .frame(maxWidth: 520, alignment: .leading)
                                .contextMenu {
                                    let code = chatCleanCode(vt)
                                    Button {
                                        editText = code
                                        editTarget = m
                                    } label: {
                                        Label("提交口令", systemImage: "checkmark.circle")
                                    }
                                    Button {
                                        UIPasteboard.general.string = vt
                                        showBanner("已复制")
                                    } label: {
                                        Label("复制", systemImage: "doc.on.doc")
                                    }
                                }
                        }
                    }
                } else if !imageURL.isEmpty {
                    ChatImageView(cacheKey: mediaKey, ts: ts) { img, t in
                        zoom = 1.0
                        baseZoom = 1.0
                        viewerImage = img
                        viewerTs = t
                        viewerCacheKey = mediaKey
                    }
                } else {
                    Text(text)
                        .font(.app(19.2))
                        .foregroundColor(cInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                        .overlay(alignment: .leading) {
                            BubbleTail()
                                .fill(Color.white)
                                .frame(width: 7, height: 13)
                                .offset(x: -6, y: 15)
                        }
                        .frame(maxWidth: 520, alignment: .leading)
                        .contextMenu {
                            let code = chatCleanCode(text)
                            Button {
                                editText = code
                                editTarget = m
                            } label: {
                                Label("提交口令", systemImage: "checkmark.circle")
                            }
                            if !text.isEmpty {
                                Button {
                                    UIPasteboard.general.string = text
                                    showBanner("已复制")
                                } label: {
                                    Label("复制", systemImage: "doc.on.doc")
                                }
                            }
                        }
                }
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func submitCode(_ code: String, m: [String: Any]) async {
        do {
            let r = try await model.postJSON("/auto_send", [
                "code": code,
                "from": str(m["convName"]),
                "device": "经营看板手动",
                "kind": "manual"
            ])
            if let dup = r["dup"] as? Bool, dup {
                showBanner("已存在")
            } else if let ok = r["ok"] as? Bool, ok {
                showBanner("已提交")
            } else {
                let e = str(r["error"])
                showBanner(e.isEmpty ? "提交失败" : e)
            }
        } catch {
            showBanner("提交失败")
        }
    }

    private func showBanner(_ text: String) {
        NotificationCenter.default.post(name: Notification.Name("globalToast"), object: text)
    }

    private func loadViewer(_ ts: Double, cacheKey: String) async {
        let k = cacheKey
        if let f = ChatCache.shared.image(key: "img_" + k) {
            DispatchQueue.main.async { viewerImage = f }
            return
        }
        if let data = await ChatNet.loadData(URL(string: ChatNet.base + "/chat_img?ts=\(ts)")!, timeout: 60),
           let im = UIImage(data: data) {
            ChatCache.shared.saveImage(key: "img_" + k, image: im, data: data)
            DispatchQueue.main.async {
                if viewerTs == ts { viewerImage = im }
            }
        }
    }
}

struct MsgRow: Identifiable {
    let id: String
    let idx: Int
    let m: [String: Any]
}

struct BottomYKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct BlockWordsSheet: View {
    let gid: String
    @Binding var words: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var input: String = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField("输入屏蔽词", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Button("添加") { addWord() }
                        .buttonStyle(.borderedProminent)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                Text("含屏蔽词的消息在群聊里不显示（仅本群生效，其他功能不受影响）")
                    .font(.footnote).foregroundColor(.secondary).padding(.horizontal, 16)
                if words.isEmpty {
                    Spacer()
                    Text("暂无屏蔽词").foregroundColor(.secondary).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    List {
                        ForEach(words, id: \.self) { w in
                            HStack {
                                Text(w)
                                Spacer()
                                Button(role: .destructive) { removeWord(w) } label: { Image(systemName: "trash") }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("屏蔽词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }
    }

    private func addWord() {
        let w = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.isEmpty { return }
        if !words.contains(w) { words.append(w) }
        save()
        input = ""
    }

    private func removeWord(_ w: String) {
        words.removeAll { $0 == w }
        save()
    }

    private func save() {
        UserDefaults.standard.set(words, forKey: "chat_block_words_" + gid)
    }
}
