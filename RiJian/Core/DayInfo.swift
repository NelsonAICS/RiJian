import Foundation

enum LakeScene: String, CaseIterable {
    case morning = "晨湖"
    case daytime = "晴湖"
    case sunset = "暮湖"
    case night = "月湖"

    static func at(_ time: Date) -> Self {
        switch Days.calendar.component(.hour, from: time) {
        case 5..<9: return .morning
        case 9..<17: return .daytime
        case 17..<19: return .sunset
        default: return .night
        }
    }
}

// Mainland China holiday schedules. Only dates listed in the annual notices get 休 or 班.
// Sources for the schedules and the solar terms are linked in README.md.
struct HolidaySchedule {
    struct Period {
        let name: String
        let start: String
        let length: Int
        let workdays: [String]

        init(_ name: String, _ start: String, _ length: Int, _ workdays: String...) {
            self.name = name
            self.start = start
            self.length = length
            self.workdays = workdays
        }
    }
    struct Entry {
        let period: Period
        let dayNumber: Int?
        var isWorkday: Bool { dayNumber == nil }
        var mark: String { isWorkday ? "班" : "休" }
        var summary: String {
            guard let dayNumber else { return period.name + "补班" }
            if period.length == 1 { return period.name + "放假" }
            return "\(period.name)假期第 \(dayNumber) 天 · 共 \(period.length) 天"
        }
    }

    static let periods: [Period] = [
        .init("元旦", "2024-01-01", 1),
        .init("春节", "2024-02-10", 8, "2024-02-04", "2024-02-18"),
        .init("清明", "2024-04-04", 3, "2024-04-07"),
        .init("劳动节", "2024-05-01", 5, "2024-04-28", "2024-05-11"),
        .init("端午", "2024-06-08", 3),
        .init("中秋", "2024-09-15", 3, "2024-09-14"),
        .init("国庆", "2024-10-01", 7, "2024-09-29", "2024-10-12"),

        .init("元旦", "2025-01-01", 1),
        .init("春节", "2025-01-28", 8, "2025-01-26", "2025-02-08"),
        .init("清明", "2025-04-04", 3),
        .init("劳动节", "2025-05-01", 5, "2025-04-27"),
        .init("端午", "2025-05-31", 3),
        .init("国庆中秋", "2025-10-01", 8, "2025-09-28", "2025-10-11"),

        .init("元旦", "2026-01-01", 3, "2026-01-04"),
        .init("春节", "2026-02-15", 9, "2026-02-14", "2026-02-28"),
        .init("清明", "2026-04-04", 3),
        .init("劳动节", "2026-05-01", 5, "2026-05-09"),
        .init("端午", "2026-06-19", 3),
        .init("中秋", "2026-09-25", 3),
        .init("国庆", "2026-10-01", 7, "2026-09-20", "2026-10-10"),

        .init("元旦", "2027-01-01", 3),
        .init("春节", "2027-02-05", 9, "2027-01-31", "2027-02-14"),
        .init("清明", "2027-04-03", 3),
        .init("劳动节", "2027-05-01", 5, "2027-05-08"),
        .init("端午", "2027-06-09", 1),
        .init("中秋", "2027-09-15", 1),
        .init("国庆", "2027-10-01", 7, "2027-09-26", "2027-10-09"),
    ]

    static let years = Set(periods.map { String($0.start.prefix(4)) })
    static let byDay: [String: Entry] = {
        var entries: [String: Entry] = [:]
        for period in periods {
            let start = Days.read(period.start)
            for offset in 0..<period.length {
                entries[Days.key(Days.add(offset, to: start))] = Entry(period: period, dayNumber: offset + 1)
            }
            for day in period.workdays { entries[day] = Entry(period: period, dayNumber: nil) }
        }
        return entries
    }()
}

struct DayInfo {
    let key: String
    let lunarDate: String
    let lunarLabel: String
    let festivals: [String]
    let term: String?
    var schedule: HolidaySchedule.Entry? { HolidaySchedule.byDay[key] }
    var hasSchedule: Bool { HolidaySchedule.years.contains(String(key.prefix(4))) }
    var nextHoliday: HolidaySchedule.Period? {
        guard hasSchedule else { return nil }
        return HolidaySchedule.periods.first { $0.start > key }
    }
    var label: String { festivals.first ?? term ?? lunarLabel }
    var bannerLabel: String? {
        if let schedule {
            if schedule.isWorkday { return schedule.period.name + "补班" }
            return (festivals.first ?? schedule.period.name) + " · 休"
        }
        return festivals.first ?? term
    }
    var names: String { (festivals + [term].compactMap { $0 }).joined(separator: " · ") }
    var details: String {
        [lunarDate, names, schedule?.summary ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static let solarFestivals = [
        101: "元旦", 214: "情人节", 308: "妇女节", 312: "植树节", 501: "劳动节", 504: "青年节",
        601: "儿童节", 701: "建党节", 801: "建军节", 910: "教师节", 1001: "国庆节", 1224: "平安夜", 1225: "圣诞节",
    ]
    private static let lunarFestivals = [
        101: "春节", 115: "元宵节", 202: "龙抬头", 505: "端午节", 707: "七夕", 715: "中元节",
        815: "中秋节", 909: "重阳节", 1208: "腊八节",
    ]
    private static let months = ["正", "二", "三", "四", "五", "六", "七", "八", "九", "十", "冬", "腊"]
    private static let digits = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
    private static let terms = [
        "小寒", "大寒", "立春", "雨水", "惊蛰", "春分", "清明", "谷雨", "立夏", "小满", "芒种", "夏至",
        "小暑", "大暑", "立秋", "处暑", "白露", "秋分", "寒露", "霜降", "立冬", "小雪", "大雪", "冬至",
    ]
    // Two dates per Gregorian month, in UTC+8 (Hong Kong Observatory).
    private static let termDays = [
        2024: [6, 20, 4, 19, 5, 20, 4, 19, 5, 20, 5, 21, 6, 22, 7, 22, 7, 22, 8, 23, 7, 22, 6, 21],
        2025: [5, 20, 3, 18, 5, 20, 4, 20, 5, 21, 5, 21, 7, 22, 7, 23, 7, 23, 8, 23, 7, 22, 7, 21],
        2026: [5, 20, 4, 18, 5, 20, 5, 20, 5, 21, 5, 21, 7, 23, 7, 23, 7, 23, 8, 23, 7, 22, 7, 22],
        2027: [5, 20, 4, 19, 6, 21, 5, 20, 6, 21, 6, 21, 7, 23, 8, 23, 8, 23, 8, 23, 7, 22, 7, 22],
    ]

    private static func chinaCalendar(_ id: Calendar.Identifier) -> Calendar {
        var calendar = Calendar(identifier: id)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }
    private static let gregorian = chinaCalendar(.gregorian)
    private static let chinese = chinaCalendar(.chinese)

    init(_ date: Date) {
        // Interpret the day printed in the local grid as the same civil date in China.
        // Converting local midnight as an absolute instant can shift a festival to the next cell.
        let parts = Days.calendar.dateComponents([.year, .month, .day], from: date)
        key = Days.key(date)
        let month = parts.month!
        let day = parts.day!
        let index = (month - 1) * 2 + (day > 15 ? 1 : 0)
        term = Self.termDays[parts.year!]?[index] == day ? Self.terms[index] : nil
        var names = [Self.solarFestivals[month * 100 + day]].compactMap { $0 }
        let civil = Self.gregorian.date(from: parts)!
        let lunar = Self.chinese.dateComponents([.month, .day, .isLeapMonth], from: civil)
        let m = lunar.month!
        let d = lunar.day!
        let leap = lunar.isLeapMonth == true
        let monthName = (leap ? "闰" : "") + Self.months[m - 1] + "月"
        let dayName: String
        switch d {
        case 20: dayName = "二十"
        case 30: dayName = "三十"
        default: dayName = ["初", "十", "廿"][(d - 1) / 10] + Self.digits[(d - 1) % 10]
        }
        lunarDate = monthName + dayName
        lunarLabel = d == 1 ? monthName : dayName
        if !leap, let name = Self.lunarFestivals[m * 100 + d] { names.insert(name, at: 0) }
        if m == 12 && d >= 29, let next = Self.gregorian.date(byAdding: .day, value: 1, to: civil),
            Self.chinese.component(.month, from: next) == 1
        {
            names.insert("除夕", at: 0)
        }
        festivals = names
    }
}
