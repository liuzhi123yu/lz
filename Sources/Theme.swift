import SwiftUI

let cBg = Color(hex: 0xF4F5F7)
let cSurface = Color.white
let cSurface2 = Color(hex: 0xF8F9FB)
let cInk = Color(hex: 0x17181A)
let cMuted = Color(hex: 0x73777F)
let cFaint = Color(hex: 0xA1A6AD)
let cLine = Color(hex: 0xE6E8EC)
let cBlue = Color(hex: 0x1769E0)
let cGreen = Color(hex: 0x18864B)
let cOrange = Color(hex: 0xBD7000)
let cPurple = Color(hex: 0x7654C8)
let cRed = Color(hex: 0xC93636)

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

extension Font {
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

func money(_ v: Double) -> String {
    return "¥" + String(format: "%.2f", v)
}

func num(_ any: Any?) -> Double {
    if let d = any as? Double { return d }
    if let i = any as? Int { return Double(i) }
    if let n = any as? NSNumber { return n.doubleValue }
    if let s = any as? String { return Double(s) ?? 0 }
    return 0
}

func str(_ any: Any?) -> String {
    if let s = any as? String { return s }
    if let n = any as? NSNumber { return n.stringValue }
    return ""
}

func intVal(_ any: Any?) -> Int {
    return Int(num(any).rounded())
}

func commaNumber(_ v: Double) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.groupingSeparator = ","
    f.maximumFractionDigits = 0
    return f.string(from: NSNumber(value: v.rounded())) ?? String(Int(v.rounded()))
}

func commaNumber(_ any: Any?) -> String {
    return commaNumber(num(any))
}

func todayHeaderText() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "M月d日 EEEE"
    return f.string(from: Date()).replacingOccurrences(of: "星期", with: "周")
}


// 口令规则：只允许汉字+阿拉伯数字；纯数字至少 8 位，含文字至少 6 位，最多 30 位
func koulingNormalize(_ text: String) -> String {
    var s = text
    s = s.replacingOccurrences(of: "红包", with: "")
    s = s.replacingOccurrences(of: "口令", with: "")
    var out = ""
    for ch in s {
        var keep = true
        for sc in ch.unicodeScalars {
            let v = sc.value
            let isHan = (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF)
            let isNum = (v >= 0x30 && v <= 0x39)
            if !(isHan || isNum) { keep = false; break }
        }
        if keep { out.append(ch) }
    }
    return out
}

func koulingValidate(_ raw: String) -> String? {
    let code = koulingNormalize(raw)
    if code.isEmpty { return "口令为空" }
    if code.count > 30 { return "口令太长" }
    let isDigits = code.allSatisfy { $0 >= "0" && $0 <= "9" }
    if isDigits {
        if code.count < 8 { return "纯数字口令至少 8 位" }
    } else {
        if code.count < 6 { return "口令至少 6 位" }
    }
    return nil
}

// 聊天头像 / 时间格式
let chatAvatarPalette: [UInt32] = [0x7B8CFF, 0xFFB057, 0x5EC6A2, 0xE97A9A, 0x75B8FF, 0xB08BFF, 0xFF8F6B, 0x4BB9D0]

func chatAvatarChar(_ name: String) -> String {
    for ch in name {
        for sc in ch.unicodeScalars {
            let v = sc.value
            let ok = (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF) ||
                     (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
            if ok { return String(ch) }
        }
    }
    return "群"
}

func chatAvatarColor(_ name: String) -> Color {
    var h = 0
    for u in name.unicodeScalars { h = (h &* 31 &+ Int(u.value)) & 0x7FFFFFFF }
    return Color(hex: chatAvatarPalette[h % chatAvatarPalette.count])
}

func convTimeText(_ ts: Double) -> String {
    if ts <= 0 { return "" }
    let d = Date(timeIntervalSince1970: ts)
    let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN")
    if Calendar.current.isDateInToday(d) { f.dateFormat = "HH:mm"; return f.string(from: d) }
    if Calendar.current.isDateInYesterday(d) { f.dateFormat = "HH:mm"; return "昨天 " + f.string(from: d) }
    f.dateFormat = "M-d"; return f.string(from: d)
}