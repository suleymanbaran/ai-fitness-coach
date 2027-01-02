import Foundation

public enum RestParser {
    private static let minRangeRegex = try! NSRegularExpression(
        pattern: #"(\d+(?:[.,]\d+)?)\s*(?:[-–—]|to)\s*(\d+(?:[.,]\d+)?)\s*(?:m(?:in(?:ute)?s?)?|dk|dakika)\b"#,
        options: [.caseInsensitive]
    )
    private static let secRangeRegex = try! NSRegularExpression(
        pattern: #"(\d+)\s*(?:[-–—]|to)\s*(\d+)\s*(?:s(?:ec(?:ond)?s?)?|sn|saniye)\b"#,
        options: [.caseInsensitive]
    )
    private static let clockRegex = try! NSRegularExpression(
        pattern: #"\b(\d{1,2}):([0-5]\d)\b"#,
        options: []
    )
    private static let secRegex = try! NSRegularExpression(
        pattern: #"(\d+)\s*(?:s(?:ec(?:ond)?s?)?|sn|saniye)\b"#,
        options: [.caseInsensitive]
    )
    private static let minRegex = try! NSRegularExpression(
        pattern: #"(\d+(?:[.,]\d+)?)\s*(?:m(?:in(?:ute)?s?)?|dk|dakika)\b"#,
        options: [.caseInsensitive]
    )

    public static func clampRestSec(_ value: Double) -> Int {
        max(15, min(600, Int(value.rounded())))
    }

    private static func roundTo15(_ value: Double) -> Int {
        clampRestSec((value / 15.0).rounded() * 15.0)
    }

    private static func groups(_ regex: NSRegularExpression, in text: String) -> [String]? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        return (1..<match.numberOfRanges).compactMap { idx in
            guard let r = Range(match.range(at: idx), in: text) else { return nil }
            return String(text[r])
        }
    }

    public static func parseRestSecFromText(_ text: String?) -> Int? {
        guard let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else {
            return nil
        }
        if let g = groups(minRangeRegex, in: clean), g.count == 2,
           let lo = Double(g[0].replacingOccurrences(of: ",", with: ".")),
           let hi = Double(g[1].replacingOccurrences(of: ",", with: ".")) {
            return roundTo15(((lo + hi) / 2.0) * 60.0)
        }
        if let g = groups(secRangeRegex, in: clean), g.count == 2,
           let lo = Double(g[0]),
           let hi = Double(g[1]) {
            return roundTo15((lo + hi) / 2.0)
        }
        if let g = groups(clockRegex, in: clean), g.count == 2,
           let m = Int(g[0]), let s = Int(g[1]) {
            return clampRestSec(Double(m * 60 + s))
        }
        if let g = groups(secRegex, in: clean), let s = Double(g[0]) {
            return clampRestSec(s)
        }
        if let g = groups(minRegex, in: clean),
           let m = Double(g[0].replacingOccurrences(of: ",", with: ".")) {
            return clampRestSec(m * 60.0)
        }
        return nil
    }

    public static func inferRestSec(name: String, explicit: Int? = nil, weightGuidance: String? = nil) -> Int {
        if let explicit, (15...600).contains(explicit) {
            return explicit
        }
        if let fromText = parseRestSecFromText(weightGuidance) {
            return fromText
        }
        let lower = name.lowercased()
        let compounds = ["squat", "deadlift", "bench", "overhead", "ohp", "hip thrust", "leg press", "rdl", "barbell row"]
        if compounds.contains(where: { lower.contains($0) }) {
            return 120
        }
        let isolations = ["curl", "raise", "fly", "pushdown", "extension", "face pull", "calf"]
        if isolations.contains(where: { lower.contains($0) }) {
            return 60
        }
        return 90
    }

    public static func formatClock(_ totalSeconds: Int) -> String {
        let absSec = abs(totalSeconds)
        let h = absSec / 3600
        let m = (absSec % 3600) / 60
        let s = absSec % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    public static func formatRestBrief(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        if clamped < 60 { return "\(clamped)s" }
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }

    public static func parseDefaultReps(_ repSpec: String) -> String {
        let regex = try! NSRegularExpression(pattern: #"(\d+)\s*[-–]\s*(\d+)"#)
        let range = NSRange(repSpec.startIndex..<repSpec.endIndex, in: repSpec)
        if let match = regex.firstMatch(in: repSpec, range: range),
           let hi = Range(match.range(at: 2), in: repSpec) {
            return String(repSpec[hi])
        }
        let single = try! NSRegularExpression(pattern: #"\d+"#)
        if let match = single.firstMatch(in: repSpec, range: range),
           let r = Range(match.range, in: repSpec) {
            return String(repSpec[r])
        }
        return "8"
    }

    public static func parseDefaultRir(_ rpeTarget: String?) -> String {
        guard let clean = rpeTarget?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else {
            return ""
        }
        let regex = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*$"#)
        let range = NSRange(clean.startIndex..<clean.endIndex, in: clean)
        guard let match = regex.firstMatch(in: clean, range: range),
              let r = Range(match.range(at: 1), in: clean),
              let val = Double(clean[r]) else {
            return ""
        }
        return String(max(0, min(10, Int((10.0 - val).rounded()))))
    }

    public static func sanitizeDecimalInput(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        var result = ""
        var sawDot = false
        for ch in normalized {
            if ch.isNumber && ch.isASCII {
                result.append(ch)
            } else if ch == "." && !sawDot {
                sawDot = true
                result.append(ch)
            }
        }
        return result
    }

    public static func sanitizeIntInput(_ raw: String) -> String {
        raw.filter { $0.isNumber && $0.isASCII }
    }

    public static func parseDecimalValue(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, trimmed != "." else { return nil }
        guard let num = Double(trimmed), num.isFinite, num >= 0 else { return nil }
        return num
    }

    public static func formatWeight(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    public static func todayISO(from date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
