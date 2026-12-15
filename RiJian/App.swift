import AppKit
import SwiftUI

@main
@MainActor final class AppController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var status: NSStatusItem!
    private let popover = NSPopover()
    private var session: Session!
    private var keys: Any?
    private var dayTimer: Timer?
    private var lastClose: TimeInterval = -1
    private var closingFromButton = false
    private var showPending = false
    private var positionCheck: Task<Void, Never>?
    private var lastRecovery: TimeInterval = -60
    private weak var lastResponder: NSResponder?
    private var previousSelection: NSRange?
    #if DEBUG
        private let checkingAppearance = CommandLine.arguments.contains("--verify-appearance")
        private var checkingPopover: Bool { checkingAppearance || CommandLine.arguments.contains("--verify-popover") }
    #endif

    static func main() {
        let app = NSApplication.shared
        let controller = AppController()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
            if CommandLine.arguments.contains("--verify-ui") {
                verifyUI()
                return
            }
        #endif
        setup()
    }
    private func setup() {
        do {
            #if DEBUG
                if checkingPopover {
                    let defaults = UserDefaults(suiteName: "RiJianPopoverChecks")!
                    defaults.removePersistentDomain(forName: "RiJianPopoverChecks")
                    if checkingAppearance { defaults.set(Theme.dark.rawValue, forKey: "theme") }
                    session = try Session(RecordStore(memory: true), prefs: defaults)
                } else {
                    session = try Session(RecordStore())
                }
            #else
                session = try Session(RecordStore())
            #endif
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "无法打开日笺数据库"
            alert.informativeText = error.localizedDescription + "\n原有数据已保留。"
            alert.addButton(withTitle: "重试")
            alert.addButton(withTitle: "退出")
            if alert.runModal() == .alertFirstButtonReturn {
                DispatchQueue.main.async { self.setup() }
            } else {
                NSApp.terminate(nil)
            }
            return
        }
        configureMenu()
        // The registration domain supplies a first-run hint only. AppKit's
        // saved position from a user's Command-drag takes precedence.
        UserDefaults.standard.register(defaults: [
            StatusPlacement.key: StatusPlacement.startingDistance
        ])
        installStatusItem()
        NotificationCenter.default.addObserver(
            self, selector: #selector(checkPlacementLater),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        popover.delegate = self
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let host = NSHostingController(rootView: PanelRoot().environment(session))
        host.sizingOptions = []
        popover.contentViewController = host
        session.hidePanel = { [weak self] in self?.close() }
        session.pinAction = { [weak self] pin in self?.popover.behavior = pin ? .applicationDefined : .transient }
        session.colorAction = { [weak self] theme in
            let appearance = theme == .system ? nil : NSAppearance(named: theme == .light ? .aqua : .darkAqua)
            NSApp.appearance = appearance
            // A status item popover can keep its own vibrant appearance even
            // when the application appearance changes while it is open.
            self?.popover.appearance = appearance
        }
        session.pinAction(session.pinned)
        session.colorAction(session.theme)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown, !self.session.fileDialog,
                event.window === self.popover.contentViewController?.view.window
            else { return event }
            if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
            if event.keyCode == 53 {
                self.session.goBack()
                return nil
            }
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                self.session.question == nil, self.session.error == nil
            else { return event }
            switch event.charactersIgnoringModifiers {
            case "n": self.session.newRecord()
            case "f" where self.session.page == .home: self.session.beginSearch()
            case "s" where [.note, .plan].contains(self.session.page): self.session.saveEditor()
            case "s" where self.session.page == .report:
                self.session.exportFile(
                    self.session.reportText,
                    name: self.session.recoveredReportName ?? self.session.options.filename)
            case "," where self.session.page == .home: self.session.push(.settings)
            case "1", "2", "3":
                if self.session.page == .home, let index = Int(event.charactersIgnoringModifiers ?? "") {
                    self.session.select(MainTab.allCases[index - 1])
                }
            case "w": self.close()
            default: return event
            }
            return nil
        }
        dayTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.session.refreshDay() }
        }
        DispatchQueue.main.async { self.show() }
        #if DEBUG
            if checkingPopover { verifyPopover() }
        #endif
    }
    private func installStatusItem() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.autosaveName = StatusPlacement.name
        if let button = status.button {
            let icon =
                NSImage(named: "Menu")
                ?? NSImage(systemSymbolName: "checkmark.square", accessibilityDescription: "日笺")
            icon?.isTemplate = true
            icon?.size = NSSize(width: 19, height: 19)
            button.image = icon
            button.toolTip = "日笺"
            button.setAccessibilityLabel("日笺")
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        if let window = status.button?.window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(checkPlacementLater),
                name: NSWindow.didMoveNotification, object: window)
        }
    }

    private var visibleMenuScreen: NSScreen? {
        guard let button = status?.button, let window = button.window,
            button.bounds.height > 0, status.isVisible
        else { return nil }
        return NSScreen.screens.first {
            StatusPlacement.fits(window.frame, screen: $0.frame, rightArea: $0.auxiliaryTopRightArea)
        }
    }

    @objc private func checkPlacementLater() {
        positionCheck?.cancel()
        positionCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, let self, !self.showPending, self.visibleMenuScreen == nil else { return }
            let reopen = self.popover.isShown
            if self.recoverPosition(), reopen { self.show() }
        }
    }

    // Never change the global status bar preferences. Reset only our own
    // unusable position, once per layout change, after the system has settled.
    @discardableResult private func recoverPosition() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRecovery > 6, !session.fileDialog, status.isVisible,
            let window = status.button?.window, window.frame.height > 0,
            NSScreen.screens.contains(where: { screen in
                guard let right = screen.auxiliaryTopRightArea, !right.isEmpty else { return false }
                return screen.frame.intersects(window.frame) && window.frame.minX < right.minX
                    && abs(window.frame.maxY - screen.frame.maxY) < 5
            })
        else { return false }
        lastRecovery = now
        if popover.isShown { popover.close() }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: window)
        NSStatusBar.system.removeStatusItem(status)
        UserDefaults.standard.set(StatusPlacement.recoveryDistance, forKey: StatusPlacement.key)
        installStatusItem()
        return true
    }

    private func configureMenu() {
        let bar = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出日笺", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let root = NSMenuItem()
        root.submenu = appMenu
        bar.addItem(root)
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        for (name, action, key) in [
            ("剪切", #selector(NSText.cut(_:)), "x"), ("复制", #selector(NSText.copy(_:)), "c"),
            ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a"),
        ] {
            edit.addItem(withTitle: name, action: action, keyEquivalent: key)
        }
        let editRoot = NSMenuItem()
        editRoot.submenu = edit
        bar.addItem(editRoot)
        NSApp.mainMenu = bar
    }
    @objc private func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp, let button = status.button {
            let menu = NSMenu()
            let item = menu.addItem(
                withTitle: popover.isShown ? "收起日笺" : "展开日笺", action: #selector(toggleFromMenu), keyEquivalent: "")
            item.target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出日笺", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            status.menu = menu
            button.performClick(nil)
            status.menu = nil
            return
        }
        if popover.isShown {
            closingFromButton = true
            close()
        } else if ProcessInfo.processInfo.systemUptime - lastClose > 0.18 {
            show()
        }
    }
    @objc private func toggleFromMenu() { if popover.isShown { close() } else { show() } }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if session != nil { show() }
        return true
    }
    private func show(attempt: Int = 0) {
        guard let button = status?.button, !popover.isShown else { return }
        // NSStatusItem.isVisible can still be true for an icon hidden behind
        // the camera. Never anchor the popover until the entire button fits.
        guard let screen = visibleMenuScreen else {
            if attempt == 7 { recoverPosition() }
            if attempt < 25 && !showPending {
                showPending = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    self.showPending = false
                    self.show(attempt: attempt + 1)
                }
            }
            return
        }
        session.refreshDay()
        let height = screen.visibleFrame.height
        popover.contentSize = NSSize(width: 420, height: min(632, max(360, height - 32)))
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        let window = popover.contentViewController?.view.window
        window?.makeKey()
        if let responder = lastResponder, let v = responder as? NSView, v.window === window {
            window?.makeFirstResponder(responder)
            if let t = v as? NSTextView, let r = previousSelection, NSMaxRange(r) <= t.string.utf16.count {
                t.setSelectedRange(r)
            }
        }
        if session.status != nil { session.toast(session.status!) }
    }
    private func close() { if !session.fileDialog { popover.performClose(nil) } }
    func popoverShouldClose(_ popover: NSPopover) -> Bool { !session.suspendClose }
    func popoverWillClose(_ notification: Notification) {
        lastResponder = popover.contentViewController?.view.window?.firstResponder
        previousSelection = (lastResponder as? NSTextView)?.selectedRange()
        session.flush()
    }
    func popoverDidClose(_ notification: Notification) {
        lastClose = closingFromButton ? -1 : ProcessInfo.processInfo.systemUptime
        closingFromButton = false
        if session.error != nil && session.draft != nil { DispatchQueue.main.async { self.show() } }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let session else { return .terminateNow }
        guard !session.fileDialog, session.flush() else {
            show()
            return .terminateCancel
        }
        return .terminateNow
    }
}

#if DEBUG
    extension AppController {
        func verifyPopover() {
            Task { @MainActor in
                func pause() async { try? await Task.sleep(for: .milliseconds(800)) }
                for _ in 0..<30 {
                    if popover.isShown && visibleMenuScreen != nil { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                await pause()
                print(
                    "Test status", status.isVisible, status.button?.window?.frame as Any, popover.isShown,
                    popover.contentViewController?.view.window as Any)

                guard let button = status.button, let v = popover.contentViewController?.view,
                    popover.isShown, v.window != nil
                else {
                    print("Could not present popover")
                    exit(2)
                }
                guard let screen = visibleMenuScreen, let item = button.window, item.isVisible,
                    item.occlusionState.contains(.visible), button.image != nil
                else {
                    print("Menu icon obscured or missing")
                    exit(10)
                }
                print(
                    "Safe area", screen.auxiliaryTopRightArea as Any, "visible item", item.frame,
                    "popover", v.window!.frame)
                print("Opened:", v.bounds, "key:", v.window?.isKeyWindow as Any)
                guard abs(v.bounds.size.width - 420) < 1, v.bounds.size.height > 350, let frame = v.window?.frame,
                    abs(frame.maxY - item.frame.minY) < 40,
                    frame.minX < item.frame.midX, frame.maxX > item.frame.midX
                else { exit(3) }
                if checkingAppearance {
                    await verifyAppearance(in: v, session: session, button: button)
                    exit(0)
                }
                if let t = v.window?.firstResponder as? NSTextView {
                    t.insertText("测试中文快速输入", replacementRange: t.selectedRange())
                    await pause()
                    guard session.quick == "测试中文快速输入" else {
                        print("Input failed")
                        exit(4)
                    }
                    t.insertNewline(nil)
                    await pause()
                    print("Keyboard commit:", session.data.plans.count)
                    guard session.data.plans.count == 1 else { exit(9) }
                } else {
                    print("Quick field was not first responder")
                }
                session.editNote()
                session.note.body = "测试收起后的草稿"
                await pause()
                button.performClick(nil)
                await pause()
                guard !popover.isShown, session.data.draft != nil else {
                    print("Close or draft save failed")
                    exit(5)
                }
                button.performClick(nil)
                await pause()
                guard popover.isShown, session.note.body == "测试收起后的草稿" else {
                    print("Reopen failed")
                    exit(6)
                }
                session.pinned = true
                guard popover.behavior == .applicationDefined else { exit(7) }
                button.performClick(nil)
                await pause()
                guard !popover.isShown else { exit(8) }
                print("OK: open / close / recovery / pin / close")
                exit(0)
            }
        }
    }
#endif
