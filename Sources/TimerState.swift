import Foundation

enum CountdownDisplayMode: String, Codable {
    case nearDeadline, fromStart, off
}

enum CountdownCorner: String, Codable, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "左上角"
        case .topRight: return "右上角"
        case .bottomLeft: return "左下角"
        case .bottomRight: return "右下角"
        }
    }
}

enum ReminderTone: String, Codable, CaseIterable {
    case softBell = "soft-bell"
    case glassTap = "glass-tap"
    case pluck
    case confirmation
    case custom

    var title: String {
        switch self {
        case .softBell: return "轻铃"
        case .glassTap: return "玻璃轻叩"
        case .pluck: return "拨弦"
        case .confirmation: return "电子提示"
        case .custom: return "自定义文件"
        }
    }
}

struct ReminderPreferences: Codable, Equatable {
    static let centerDurations = [2, 3, 5, 8, 10, 15]
    static let leadOptions = [1, 2, 3, 5]
    static let shortcutLimit = 5
    static let shortcutMinutesRange = 1...599_999
    var shortcutMinutes = [5, 15, 25, 45]
    var showInMenuBar = false
    var countdownDisplay = CountdownDisplayMode.nearDeadline
    var leadMinutes = 1
    var countdownCorner = CountdownCorner.bottomRight
    var scriptEnabled = false
    var scriptPath = ""
    var centerSeconds = 5
    var notifications = true
    var sound = false
    var tone = ReminderTone.softBell
    var customSoundPath = ""
    var keepInCorner = true

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let shortcuts = try values.decodeIfPresent([Int].self, forKey: .shortcutMinutes) {
            shortcutMinutes = Array(shortcuts.lazy.filter(Self.shortcutMinutesRange.contains).prefix(Self.shortcutLimit))
        }
        showInMenuBar = try values.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? showInMenuBar
        let minutes = try values.decodeIfPresent(Int.self, forKey: .leadMinutes)
        if let minutes, Self.leadOptions.contains(minutes) {
            leadMinutes = minutes
        }
        if let mode = try values.decodeIfPresent(String.self, forKey: .countdownDisplay) {
            countdownDisplay = CountdownDisplayMode(rawValue: mode) ?? countdownDisplay
        } else if minutes == 0 {
            // Earlier versions stored the off setting as a zero-minute lead.
            countdownDisplay = .off
        }
        countdownCorner = try values.decodeIfPresent(CountdownCorner.self, forKey: .countdownCorner) ?? countdownCorner
        scriptEnabled = try values.decodeIfPresent(Bool.self, forKey: .scriptEnabled) ?? scriptEnabled
        scriptPath = try values.decodeIfPresent(String.self, forKey: .scriptPath) ?? scriptPath
        notifications = try values.decodeIfPresent(Bool.self, forKey: .notifications) ?? notifications
        sound = try values.decodeIfPresent(Bool.self, forKey: .sound) ?? sound
        if let name = try values.decodeIfPresent(String.self, forKey: .tone) {
            tone = ReminderTone(rawValue: name) ?? tone
        }
        customSoundPath = try values.decodeIfPresent(String.self, forKey: .customSoundPath) ?? customSoundPath
        keepInCorner = try values.decodeIfPresent(Bool.self, forKey: .keepInCorner) ?? keepInCorner
        if let seconds = try values.decodeIfPresent(Int.self, forKey: .centerSeconds),
           Self.centerDurations.contains(seconds) {
            centerSeconds = seconds
        }
    }
}

struct Session: Codable, Equatable {
    enum Stage: String, Codable { case counting, center, corner }

    let id: UUID
    let deadline: Date
    var stage: Stage = .counting

    init(deadline: Date) {
        self.id = UUID()
        self.deadline = deadline
    }
}

enum TimerInput {
    static let maximumHours = 9999

    static func duration(hours: String, minutes: String, seconds: String) -> TimeInterval? {
        func number(_ text: String, limit: Int) -> Int? {
            if text.isEmpty { return 0 }
            guard text.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(text), value <= limit else { return nil }
            return value
        }
        guard let h = number(hours, limit: maximumHours), let m = number(minutes, limit: 59),
              let s = number(seconds, limit: 59) else { return nil }
        let total = h * 3600 + m * 60 + s
        return total > 0 ? TimeInterval(total) : nil
    }

    static func today(_ selection: Date, now: Date, calendar: Calendar = .current) -> Date? {
        let hour = calendar.component(.hour, from: selection)
        let minute = calendar.component(.minute, from: selection)
        guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0,
                                       of: now, matchingPolicy: .strict, repeatedTimePolicy: .first),
              calendar.isDate(date, inSameDayAs: now), date > now else { return nil }
        return date
    }
}

enum Expiry {
    case live, silent

    // A late callback (e.g. a stalled run loop) should not ring unexpectedly.
    static func classify(deadline: Date, now: Date, visibleSince: Date) -> Expiry? {
        guard deadline <= now else { return nil }
        return deadline > visibleSince && now.timeIntervalSince(deadline) < 3 ? .live : .silent
    }
}

enum TimeLabel {
    static func clock(_ date: Date) -> String {
        let calendar = Calendar.current
        return String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
    }

    static func elapsed(since date: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date)) / 60)
        if minutes == 0 { return "刚刚到点" }
        if minutes < 60 { return "已过去 \(minutes) 分钟" }
        return "已过去 \(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    // Anchor all countdown displays to the same second, even when opened mid-countdown.
    static func tickStart(until date: Date, now: Date = Date()) -> Date {
        date.addingTimeInterval(-ceil(date.timeIntervalSince(now)))
    }

    static func remaining(until date: Date, now: Date, compact: Bool = false) -> String {
        let secs = max(0, Int(ceil(date.timeIntervalSince(now))))
        if compact {
            let minutesAndSeconds = String(format: "%02d:%02d", secs / 60 % 60, secs % 60)
            return secs < 3600 ? minutesAndSeconds : "\(secs / 3600):\(minutesAndSeconds)"
        }
        return String(format: "%02d:%02d:%02d", secs / 3600, secs / 60 % 60, secs % 60)
    }
}
