import XCTest

final class DayInfoTests: XCTestCase {
    private func info(_ key: String) -> DayInfo { DayInfo(Days.read(key)) }

    func testLocalSceneBoundaries() throws {
        let date = Days.read("2026-12-17")
        let cases: [(Int, Int, LakeScene)] = [
            (0, 0, .night), (4, 59, .night), (5, 0, .morning), (8, 59, .morning),
            (9, 0, .daytime), (16, 59, .daytime), (17, 0, .sunset), (18, 59, .sunset),
            (19, 0, .night), (23, 59, .night),
        ]
        for (h, m, expected) in cases {
            let moment = try XCTUnwrap(Days.calendar.date(bySettingHour: h, minute: m, second: 0, of: date))
            XCTAssertEqual(LakeScene.at(moment), expected)
        }
    }

    @MainActor func testRefreshUsesClockWithoutMovingSelectedDateOrChangingTheme() async throws {
        let prefs = UserDefaults(suiteName: "tests.rijian.scenes")!
        defer { prefs.removePersistentDomain(forName: "tests.rijian.scenes") }
        let session = try Session(RecordStore(memory: true), prefs: prefs)
        session.theme = .light
        let day = Days.read("2026-12-17")
        session.today = day
        session.day = Days.add(5, to: day)
        session.refreshDay(at: day.addingTimeInterval(12 * 3600))
        XCTAssertEqual(session.scene, .daytime)
        session.refreshDay(at: day.addingTimeInterval(22 * 3600))
        XCTAssertEqual(session.scene, .night)
        XCTAssertEqual(session.theme, .light)
        XCTAssertEqual(session.day, Days.add(5, to: day))
        session.day = day
        session.refreshDay(at: Days.add(1, to: day))
        XCTAssertEqual(session.day, Days.add(1, to: day))
        XCTAssertEqual(session.scene, .night)
    }

    func testNewYearJumpAndSpringFestival() {
        let december = info("2026-12-17")
        XCTAssertEqual(december.nextHoliday?.start, "2027-01-01")
        XCTAssertEqual(december.lunarDate, "冬月初九")
        XCTAssertEqual(info("2027-01-03").schedule?.dayNumber, 3)
        XCTAssertNil(info("2027-01-04").schedule)
        XCTAssertEqual(info("2027-01-31").schedule?.mark, "班")
        XCTAssertEqual(info("2027-02-05").label, "除夕")
        let festival = info("2027-02-06")
        XCTAssertEqual(festival.label, "春节")
        XCTAssertEqual(festival.lunarDate, "正月初一")
        XCTAssertEqual(festival.schedule?.dayNumber, 2)
        XCTAssertEqual(info("2027-02-13").schedule?.dayNumber, 9)
        XCTAssertEqual(info("2027-02-14").schedule?.mark, "班")
        XCTAssertEqual(info("2027-02-14").label, "情人节")
        XCTAssertEqual(info("2027-02-14").bannerLabel, "春节补班")
        XCTAssertEqual(info("2027-02-20").label, "元宵节")
        XCTAssertNil(info("2027-02-20").schedule)
    }

    func testCrossMonthHolidayAndCombinedBreak() {
        XCTAssertEqual(info("2025-02-04").schedule?.dayNumber, 8)
        XCTAssertEqual(info("2025-05-31").label, "端午节")
        XCTAssertEqual(info("2025-06-02").schedule?.dayNumber, 3)
        XCTAssertNil(info("2025-06-03").schedule)
        XCTAssertEqual(info("2025-10-06").label, "中秋节")
        XCTAssertEqual(info("2025-10-06").schedule?.dayNumber, 6)
        XCTAssertEqual(info("2025-10-06").schedule?.period.length, 8)
        XCTAssertEqual(info("2026-09-20").schedule?.summary, "国庆补班")
        XCTAssertEqual(info("2026-09-25").label, "中秋节")
        XCTAssertEqual(info("2026-10-10").schedule?.mark, "班")
        XCTAssertEqual(info("2027-06-09").schedule?.period.length, 1)
        XCTAssertEqual(info("2027-09-15").label, "中秋节")
        XCTAssertNil(info("2027-09-16").schedule)
    }

    func testLeapMonthAndHolidayNamesWithoutAssumingTimeOff() {
        XCTAssertEqual(info("2025-07-25").lunarLabel, "闰六月")
        XCTAssertEqual(info("2026-02-16").label, "除夕")
        XCTAssertEqual(info("2026-02-17").label, "春节")
        XCTAssertEqual(info("2026-06-19").label, "端午节")
        XCTAssertEqual(info("2026-12-22").term, "冬至")
        XCTAssertNil(info("2026-12-25").schedule)
        XCTAssertEqual(info("2026-12-25").label, "圣诞节")
        XCTAssertEqual(info("2028-01-01").label, "元旦")
        XCTAssertFalse(info("2028-01-01").hasSchedule)
        XCTAssertNil(info("2028-01-01").schedule)
        XCTAssertNil(info("2028-01-01").nextHoliday)
        XCTAssertNil(info("2028-04-04").term)
    }

    func testAnnualScheduleAndSolarTermCounts() {
        for (year, rest, work, qingming) in [
            ("2024", 30, 8, "04"), ("2025", 28, 5, "04"), ("2026", 33, 6, "05"), ("2027", 29, 5, "05"),
        ] {
            let entries = HolidaySchedule.byDay.filter { $0.key.hasPrefix(year) }
            XCTAssertEqual(entries.values.filter { !$0.isWorkday }.count, rest, year)
            XCTAssertEqual(entries.values.filter(\.isWorkday).count, work, year)
            for (key, entry) in entries where entry.isWorkday {
                XCTAssertTrue([1, 7].contains(Days.calendar.component(.weekday, from: Days.read(key))), key)
            }
            XCTAssertEqual(info(year + "-04-" + qingming).term, "清明")
            let first = Days.read(year + "-01-01")
            let count = Days.calendar.range(of: .day, in: .year, for: first)!.count
            let terms = (0..<count).compactMap { DayInfo(Days.add($0, to: first)).term }
            XCTAssertEqual(Set(terms).count, 24)
            XCTAssertEqual(terms.count, 24)
        }
    }
}
