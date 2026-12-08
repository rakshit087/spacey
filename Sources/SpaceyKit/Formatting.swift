import Foundation

/// Display formatting shared by the app and its tests.
public enum Fmt {
    /// "4.20 GB". Decimal units, like Finder; GB always with two decimals.
    public static func bytes(_ value: UInt64) -> String {
        formatter(count: true, unit: true).string(fromByteCount: clamp(value))
    }

    /// "4.2 GB" split into its number and unit, for a large figure with a smaller unit.
    public static func byteParts(_ value: UInt64) -> (number: String, unit: String) {
        let number = formatter(count: true, unit: false).string(fromByteCount: clamp(value))
        let unit = formatter(count: false, unit: true).string(fromByteCount: clamp(value))
        return (number, unit)
    }

    /// `value` split like `byteParts`, but in the unit `reference` would use: a figure that
    /// counts up to `reference` keeps one unit ("0 GB" … "4.2 GB") instead of "0 bytes".
    /// `zeroPads` keeps the usual two decimals ("4.20"), to match sizes shown elsewhere.
    public static func byteParts(_ value: UInt64, unitOf reference: UInt64,
                                 zeroPads: Bool = false) -> (number: String, unit: String) {
        let units: ByteCountFormatter.Units
        switch reference {
        case 1_000_000_000_000...: units = .useTB
        case 1_000_000_000...: units = .useGB
        case 1_000_000...: units = .useMB
        case 1_000...: units = .useKB
        default: units = .useBytes
        }
        let count = formatter(count: true, unit: false), unit = formatter(count: false, unit: true)
        count.allowedUnits = units
        unit.allowedUnits = units
        count.zeroPadsFractionDigits = zeroPads
        return (count.string(fromByteCount: clamp(value)), unit.string(fromByteCount: clamp(value == 0 ? 2 : value)))
    }

    /// Home folder shown as "~", e.g. "~/Library/Caches/Homebrew".
    public static func path(_ path: String, home: String = NSHomeDirectory()) -> String {
        guard !home.isEmpty, path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    /// Last path component, e.g. "Homebrew".
    public static func name(ofPath path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    /// Parses a history date ("YYYY-MM-DD", local time).
    public static func historyDate(_ text: String, calendar: Calendar = .current) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Formats a date as a history date ("YYYY-MM-DD", local time).
    public static func historyString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// "Today", "Yesterday", or a short date such as "3 Dec".
    public static func day(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = historyDate(text, calendar: calendar) else { return text }
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday" }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        return sameYear ? date.formatted(.dateTime.day().month(.abbreviated)) : date.formatted(style)
    }

    /// "1 item" / "12 items".
    public static func items(_ count: Int) -> String {
        count == 1 ? "1 item" : "\(count.formatted()) items"
    }

    private static func clamp(_ value: UInt64) -> Int64 { Int64(min(value, UInt64(Int64.max))) }

    private static func formatter(count: Bool, unit: Bool) -> ByteCountFormatter {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.includesCount = count
        f.includesUnit = unit
        f.allowsNonnumericFormatting = false
        // Same precision in a column: "1.90 GB" beside "1.32 GB", not "1.9 GB".
        f.zeroPadsFractionDigits = true
        return f
    }
}
