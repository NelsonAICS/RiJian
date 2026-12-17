#if DEBUG
    import SwiftUI
    import AppKit

    extension AppController {
        // A standalone preview window cannot catch a stale menu bar popover.
        func verifyAppearance(in view: NSView, session: Session, button: NSStatusBarButton) async {
            func check(_ theme: Theme) async {
                try? await Task.sleep(for: .milliseconds(450))
                guard session.theme == theme, view.window?.isVisible == true,
                    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else {
                    print("Missing panel or incorrect setting", theme)
                    exit(11)
                }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                // The left gutter shows the canvas on every page. Check both
                // the native appearance and what SwiftUI actually painted.
                guard let pixel = bitmap.colorAt(x: 8, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)
                else { exit(12) }
                let names: [NSAppearance.Name] = [.aqua, .darkAqua]
                let match = view.effectiveAppearance.bestMatch(from: names)
                let systemDark = NSApp.effectiveAppearance.bestMatch(from: names) == .darkAqua
                let dark = theme == .dark || (theme == .system && systemDark)
                print("Appearance", theme.rawValue, view.effectiveAppearance.name.rawValue, "canvas", pixel)
                guard theme != .system || NSApp.appearance == nil, (match == .darkAqua) == dark,
                    dark ? pixel.greenComponent < 0.3 : pixel.greenComponent > 0.8
                else {
                    print("Popover did not adopt the selected theme")
                    exit(13)
                }
            }
            await check(.dark)  // Restored from test preferences at launch.
            session.push(.settings)
            try? await Task.sleep(for: .milliseconds(350))
            session.theme = .light
            await check(.light)
            session.theme = .dark
            await check(.dark)
            button.performClick(nil)
            try? await Task.sleep(for: .milliseconds(600))
            guard view.window?.isVisible != true else { exit(14) }
            button.performClick(nil)
            await check(.dark)
            session.theme = .system
            await check(.system)
            print("OK: launch / light / dark / reopen / system")
        }

        // Only used by the offline visual smoke test. Never opens the user's store.
        func verifyUI() {
            Task { @MainActor in
                do {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                        "RiJianChecks-\(UUID().uuidString)")
                    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    let defaults = UserDefaults(suiteName: "RiJianPreview")!
                    defaults.removePersistentDomain(forName: "RiJianPreview")
                    let session = try Session(RecordStore(memory: true), prefs: defaults)
                    for scene in LakeScene.allCases {
                        guard let image = NSImage(named: scene.rawValue), image.size.width >= 760 else {
                            print("Missing scene", scene.rawValue)
                            exit(2)
                        }
                    }
                    let host = NSHostingController(rootView: PanelRoot().environment(session))
                    host.sizingOptions = []
                    let window = NSWindow(
                        contentRect: NSRect(x: 0, y: 0, width: 420, height: 632), styleMask: [.borderless],
                        backing: .buffered, defer: false)
                    window.contentViewController = host
                    window.setContentSize(NSSize(width: 420, height: 632))
                    window.setFrameOrigin(NSPoint(x: -12000, y: 0))
                    window.appearance = NSAppearance(named: .aqua)
                    window.orderBack(nil)
                    @MainActor func snap(_ name: String) async throws {
                        try await Task.sleep(for: .milliseconds(420))
                        let v = host.view
                        v.layoutSubtreeIfNeeded()
                        v.displayIfNeeded()
                        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try rep.representation(using: .png, properties: [:])!.write(
                            to: url.appendingPathComponent(name + ".png"))
                    }
                    try await snap("empty")
                    for (hour, name) in [(7, "dawn"), (12, "day"), (18, "sunset"), (22, "night")] {
                        let moment = Days.calendar.date(
                            bySettingHour: hour, minute: 0, second: 0, of: session.today)!
                        session.refreshDay(at: moment)
                        try await snap("lake-" + name)
                    }
                    session.refreshDay()
                    let now = Date()
                    let tags = session.data.tags.map(\.id)
                    let p = Plan(
                        title: "完成产品改版方案", memo: "周四评审前，先和研发确认交互细节。", tags: [tags[0]], mode: .milestones,
                        steps: [
                            Step(title: "梳理用户反馈", completed: now), Step(title: "确定核心流程", completed: now),
                            Step(title: "绘制高保真界面"), Step(title: "组织设计评审"),
                        ])
                    let note = Note(
                        title: "产品改版 · 评审要点",
                        body:
                            "优先验证新用户第一次创建计划的流程。\n\n## 评审前准备\n- 对比两版首页的信息层级\n- 确认键盘操作和空白状态\n- 补充深色外观下的界面截图\n\n周四下午与研发一起过一遍交互细节。",
                        tags: [tags[0]], pinned: true)
                    let examples = [
                        p, Plan(title: "阅读《设计心理学》", tags: [tags[1]], mode: .manual, manual: 65),
                        Plan(title: "湖边慢跑 5 公里", minute: 1110, tags: [tags[4]]),
                        Plan(title: "整理本周会议纪要", tags: [tags[0]], completed: now),
                        Plan(title: "给阳台的薄荷浇水", tags: [tags[2]], completed: now),
                    ]
                    session.mutate { data in
                        for (i, plan) in examples.enumerated() {
                            try data.upsert(plan, at: now.addingTimeInterval(-Double(i)))
                        }
                        try data.upsert(note)
                        try data.upsert(
                            Note(title: "周末去看水杉", body: "沿着湖边走到北岸，傍晚的光线最适合拍照。", tags: [tags[2], tags[5]]))
                        try data.upsert(
                            Note(title: "关于「反馈」的读书笔记", body: "一个动作完成后，人需要及时知道发生了什么。", tags: [tags[1]]),
                            at: Days.add(-1, to: now))
                        try data.upsert(
                            Plan(title: "和研发确认交互细节", day: Days.key(Days.add(1, to: now)), tags: [tags[0]]))
                    }
                    try await snap("home")
                    window.appearance = NSAppearance(named: .darkAqua)
                    try await snap("dark")
                    window.appearance = NSAppearance(named: .aqua)
                    session.edit(p)
                    try await snap("steps")
                    session.goBack()
                    session.edit(examples[1])
                    try await snap("manual")
                    session.goBack()
                    session.edit()
                    try await snap("new")
                    session.goBack()
                    session.select(.notes)
                    try await snap("notes")
                    session.editNote(note)
                    try await snap("note")
                    session.goBack()
                    session.select(.reports)
                    try await snap("reports")
                    session.generate(.init())
                    try await snap("daily")
                    session.goBack()
                    session.generate(.init(style: .project))
                    try await snap("project")
                    session.goBack()
                    for (name, page) in [
                        ("export", Page.export), ("calendar", .calendar), ("settings", .settings), ("tags", .tags),
                    ] {
                        session.push(page)
                        try await snap(name)
                        session.goBack()
                    }
                    session.beginSearch()
                    session.query = "改版"
                    try await snap("search")
                    session.goBack()
                    session.select(.plans)
                    session.day = Days.read("2027-02-06")
                    session.push(.calendar)
                    try await snap("spring-festival")
                    session.goBack()
                    try await snap("holiday-banner")
                    session.day = Days.read("2026-02-14")
                    window.appearance = NSAppearance(named: .darkAqua)
                    session.push(.calendar)
                    try await snap("workday-dark")
                    session.goBack()
                    window.appearance = NSAppearance(named: .aqua)
                    session.day = session.today
                    session.push(.persistent)
                    try await snap("persistent-empty")
                    session.goBack()
                    let yesterday = Days.add(-1, to: session.today)
                    let start = Days.key(Days.add(-8, to: session.today))
                    let habit = Plan(
                        title: "睡前阅读 30 分钟", day: start, tags: [tags[1]],
                        checkIns: Set([-7, -5, -3, -2, -1, 0].map { Days.key(Days.add($0, to: now)) }))
                    let deadline = Plan(
                        title: "完成产品改版方案", day: start, minute: 1020, tags: [tags[0]],
                        mode: .milestones, steps: p.steps, endDay: Days.key(Days.add(4, to: now)))
                    session.mutate { data in
                        for old in examples { data.delete(old.id) }
                        try data.upsert(
                            Plan(
                                title: "整理访谈记录", day: Days.key(yesterday), minute: 900,
                                tags: [tags[0]], mode: .manual, manual: 60), at: yesterday)
                        try data.upsert(Plan(title: "归还图书馆的书", day: Days.key(yesterday)), at: yesterday)
                        try data.upsert(deadline)
                        try data.upsert(habit)
                        try data.upsert(Plan(title: "湖边慢跑 5 公里", day: start, tags: [tags[4]], checkIns: []))
                        try data.upsert(Plan(title: "和研发确认评审时间", minute: 630, tags: [tags[0]]))
                    }
                    try await snap("persistent-home")
                    session.beginMove(session.data.unfinishedDaily(on: yesterday))
                    try await snap("move")
                    session.goBack()
                    session.push(.persistent)
                    try await snap("persistent")
                    window.appearance = NSAppearance(named: .darkAqua)
                    try await snap("persistent-dark")
                    window.appearance = NSAppearance(named: .aqua)
                    session.edit(session.data.plans.first { $0.id == habit.id })
                    try await snap("habit")
                    session.goBack()
                    session.edit(session.data.plans.first { $0.id == deadline.id })
                    try await snap("deadline")
                    session.goBack()
                    session.editPersistent(.habit)
                    try await snap("habit-new")
                    print(url.path)
                    exit(0)
                } catch {
                    print("UI check failed \(error)")
                    exit(1)
                }
            }
        }
    }
#endif
