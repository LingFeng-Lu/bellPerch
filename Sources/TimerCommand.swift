import Foundation

enum TimerCommand {
    case start(deadline: Date, force: Bool)
    case stop

    enum InputError: String, LocalizedError {
        case usage = """
        bellPerch --start [--f] 00:25:00 | 1h30m | 90s
        bellPerch --start [--f] "YYYY-MM-DD HH:mm:ss"
        bellPerch --stop
        """
        case duration = "倒计时时长应为 1 秒至 9999:59:59，冒号格式的分和秒应为 00–59。"
        case date = "请输入有效的本地日期和时间，例如 2030-06-01 15:30:00。"
        case expired = "指定时间已过。"
        case tooSoon = "指定时间距离现在至少需要 30 秒。"

        var errorDescription: String? { rawValue }
    }

    static func parse(_ arguments: [String], now: Date = Date()) throws -> TimerCommand {
        if arguments == ["--stop"] { return .stop }
        guard arguments.first == "--start" else { throw InputError.usage }
        let force = arguments.dropFirst().first == "--f"
        let values = arguments.dropFirst(force ? 2 : 1)
        guard (1...2).contains(values.count), values.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 32 }) else {
            throw InputError.usage
        }
        let input = values.joined(separator: " ")
        if input.first?.isNumber == true && input.contains("-") {
            let date = try localDate(input)
            guard date > now else { throw InputError.expired }
            guard date.timeIntervalSince(now) >= 30 else { throw InputError.tooSoon }
            return .start(deadline: date, force: force)
        }
        return .start(deadline: now.addingTimeInterval(try duration(input)), force: force)
    }

    private static func duration(_ input: String) throws -> TimeInterval {
        if let match = input.wholeMatch(of: #/([0-9]{1,4}):([0-9]{2}):([0-9]{2})/#) {
            guard let duration = TimerInput.duration(hours: String(match.1), minutes: String(match.2),
                                                     seconds: String(match.3)) else { throw InputError.duration }
            return duration
        }
        guard let match = input.wholeMatch(of: #/(?:([0-9]{1,4})h)?(?:([0-9]{1,6})m)?(?:([0-9]{1,8})s)?/#) else {
            throw InputError.usage
        }
        let hours = Int(match.1 ?? "0") ?? 0
        let minutes = Int(match.2 ?? "0") ?? 0
        let seconds = Int(match.3 ?? "0") ?? 0
        let total = hours * 3600 + minutes * 60 + seconds
        guard total > 0, total / 3600 <= TimerInput.maximumHours else { throw InputError.duration }
        return TimeInterval(total)
    }

    private static func localDate(_ input: String) throws -> Date {
        guard input.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}(?::[0-9]{2})?/#) != nil else {
            throw InputError.date
        }
        let text = input.replacingOccurrences(of: "T", with: " ")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = text.count == 16 ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd HH:mm:ss"
        guard let date = formatter.date(from: text), formatter.string(from: date) == text else {
            throw InputError.date
        }
        return date
    }
}

struct CommandReply: Codable {
    let code: Int32
    let message: String
}
