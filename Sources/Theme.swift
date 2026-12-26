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
