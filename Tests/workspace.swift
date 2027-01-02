import Carbon
import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import SwiftTerm
import SwiftUI
import TerminalKit

@testable import CaronteApp

@MainActor func run() throws {
    setbuf(stdout, nil)
    let home = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path
    let directory = Shell().recordDirectory.resolvingSymlinksInPath().path
    precondition(directory.hasPrefix(home + "/"), "\(directory) outside \(home)")
    let app = NSApplication.shared
    UserDefaults.standard.set(SessionCloseChoice.keep.rawValue, forKey:SessionCloseChoice.key)
    let focusOnly = CommandLine.arguments.contains("--focus-only")
    if !app.isRunning {
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
    }
    if CommandLine.arguments.contains("--quit-preview") {
        try quitWithIdlePreview(home: home)
        return
    }
    if let expected = ProcessInfo.processInfo.environment["CARONTE_EXPECT_SETTINGS_FRAME"] {
        let workspace = Workspace(file: URL(fileURLWithPath: home).appendingPathComponent("relaunch/workspace.json"))
        workspace.showSettings(Providers())
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let panel = workspace.settingsWindow!
        precondition(panel.frame == NSRectFromString(expected), "Relaunch expected \(expected), got \(panel.frame)")
        panel.performClose(nil)
        return
    }
    let primary = DrawerShortcut {}
    let competing = DrawerShortcut {}
    precondition(primary.current == nil && competing.current == nil)
    let binding = NHShortcutBinding(
        keyCode: UInt16(kVK_F12), modifiers: UInt32(cmdKey | controlKey | optionKey | shiftKey))!
    primary.assign(binding)
    precondition(primary.current == binding)
    competing.assign(binding)
    precondition(competing.current == nil && !competing.problem.isEmpty && primary.current == binding)
    primary.assign(nil)
    competing.assign(binding)
    precondition(competing.current == binding && competing.problem.isEmpty)
    competing.assign(nil)
    print("PASS unassigned shortcut, registration conflict and recovery")
    let broken = URL(fileURLWithPath: home).appendingPathComponent("broken.json")
    let damaged = Data("invalid".utf8)
    try damaged.write(to: broken)
    let recovered = Workspace(file: broken)
    recovered.split(beside: recovered.saved.layout.focus, right: true)
    let unchanged = try Data(contentsOf: broken)
    precondition(recovered.loadFailed && recovered.runtimes.isEmpty && unchanged == damaged)
    try libraryTests(root: URL(fileURLWithPath: home).appendingPathComponent("migration"))
    let workspace = Workspace(createInitialShell: true)
    precondition(!workspace.loadFailed && workspace.issue == nil)
    let providers = Providers()
    let first = workspace.saved.layout.focus
    workspace.saved.shells[first]?.executable = "/bin/bash"
    workspace.saved.shells[first]?.folder = home
    let window = NSWindow(
        contentRect: NSRect(x: 80, y: 80, width: 1000, height: 660),
        styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
        rootView: Drawer(workspace: workspace, service: workspace.drawer!).environmentObject(providers))
    window.makeKeyAndOrderFront(nil)
    func wait(_ label: String, _ condition: () -> Bool) {
        let timeout: TimeInterval = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" ? 40 : 15
        let deadline = Date().addingTimeInterval(label.hasPrefix("live") ? 100 : timeout)
        while !condition() {
            precondition(
                Date() < deadline,
                label + " "
                    + workspace.runtimes.values.map {
                        $0.link.status + " " + $0.link.issue + " " + $0.link.agent.status
                    }.joined(separator: " / "))
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }
    func marker(_ view: NSView, _ identifier: String) -> NSView? {
        if view.identifier?.rawValue == identifier { return view }
        return view.subviews.lazy.compactMap { marker($0, identifier) }.first
    }
    func click(_ symbol: String, in panel: NSWindow) {
        clickMarker("drawer-toolbar-" + symbol, in: panel)
    }
    func clickMarker(_ identifier: String, in panel: NSWindow) {
        wait(identifier) { marker(panel.contentView!, identifier) != nil }
        // Allow the hosting view to attach to the panel and commit the current hit regions.
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        panel.contentView?.layoutSubtreeIfNeeded()
        let button = marker(panel.contentView!, identifier)!
        let point = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
    }
    let a = workspace.active!
    wait("provider-free shell") { a.hasControl && a.promptReady }
    func sendCloseKey(to target: NSWindow, shift: Bool = false) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: shift ? [.command, .shift] : .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber, context: nil,
            characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: UInt16(kVK_ANSI_W))!
        precondition(event.window === target && target.performKeyEquivalent(with: event), "Close key not handled")
    }
    func checkFocus(_ detached: NSWindow) {
        wait("detached keyboard focus") { detached.isKeyWindow }
        precondition(detached.level.rawValue > window.level.rawValue)
        precondition(detached.firstResponder === a.view)
        print("PASS pinned foreground and keyboard focus")
    }
    if focusOnly {
        UserDefaults.standard.set(true, forKey: "drawerAboveApps")
        window.makeKeyAndOrderFront(nil)
        app.activate()
        wait("active desktop and key drawer") { app.isActive && window.isKeyWindow && window.level == .floating }
        wait("initial drawer without a focused control") { window.firstResponder === window }
        func checkNavigation(_ target: NSWindow, _ name: String, reverse: Bool = false) {
            wait(name + " key") { target.isKeyWindow }
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            let focus = NHWindowFocusController.forWindow(target)
            precondition(!focus.navigating && target.firstResponder === target, name + " opened with focus")
            app.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: reverse ? .shift : [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber, context: nil,
                characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            precondition(focus.navigating && target.firstResponder !== target, name + " Tab navigation")
            let point = NSPoint(x: 8, y: target.contentView!.bounds.midY)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                app.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: target.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            }
            precondition(!focus.navigating, name + " mouse reset")
            print("PASS neutral, Tab and mouse reset", name)
        }
        let shell = a.view!
        precondition(window.makeFirstResponder(shell))
        workspace.controller.hide()
        workspace.controller.show()
        wait("reopened drawer without a focused control") { window.isKeyWindow && window.firstResponder === window }
        precondition(a.hasControl && a.view === shell)
        let point = shell.convert(NSPoint(x: shell.bounds.midX, y: shell.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            app.sendEvent(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(window.firstResponder === shell)
        workspace.controller.show()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(window.firstResponder === shell)
        workspace.saved.shelf = true
        for style in NHDragBarStyle.allCases {
            UserDefaults.standard.set(style.rawValue, forKey: "dragBarStyle")
            for presentation in NHDrawerPresentation.allCases {
                UserDefaults.standard.set(presentation.rawValue, forKey: "drawerPresentation")
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                workspace.controller.toggle()
                precondition(!window.isVisible)
                workspace.controller.toggle()
                wait("key shelf") { window.isKeyWindow }
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                precondition(window.firstResponder === window, "Focused shelf control in \(style) \(presentation)")
            }
        }
        checkNavigation(window, "drawer")
        workspace.controller.hide()
        workspace.controller.show()
        checkNavigation(window, "drawer reopened", reverse: true)
        for editing in [false, true] {
            workspace.editTerminal(editing ? workspace.saved.shells[first]! : Shell())
            let editor = workspace.editorWindow!
            checkNavigation(editor, editing ? "Edit Terminal" : "New Terminal")
            editor.performClose(nil)
            wait("editor dismissed") { workspace.editorWindow == nil }
        }
        workspace.showSettings(providers)
        checkNavigation(workspace.settingsWindow!, "Settings")
        workspace.settingsWindow?.performClose(nil)
        wait("settings dismissed") { workspace.settingsWindow == nil }
        workspace.controller.show()
        try workspace.open(.init("terminal", first))
        wait("explicit terminal focus") { window.firstResponder === shell }
        print("PASS neutral shelf in both toolbar styles and all four layouts")
        print("PASS neutral opening and reopening, visible drawer retains shell focus")
        workspace.detach(providers)
        wait("detached owner") { a.view?.window === workspace.terminalWindow && workspace.detached }
        checkFocus(workspace.terminalWindow!)
        workspace.execute(workspace.confirmation(.close, for: first)!)
        wait("focus fixture stopped") { workspace.saved.shells[first]?.terminalRecord == nil }
        return
    }
    let firstSecret = workspace.saved.shells[first]!.terminalRecord!.secret
    // The cross-app test keeps Virgy's approval panel open. Exercise editor
    // key-window and resize gestures in the standalone desktop run only.
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        try exerciseThemes(workspace, first, wait: wait)
        workspace.editTerminal(workspace.saved.shells[first]!)
        let editor = workspace.editorWindow!
        wait("visible editor") { editor.isVisible && editor.contentView?.window === editor }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let editorMinimum = NSSize(width: 560, height: 420)
        precondition(editor.minSize == editorMinimum)
        let start = editor.frame
        editor.setFrameOrigin(NSPoint(x: start.minX + 8, y: start.minY))
        func findGrip(_ view: NSView) -> NHResizeHandle.Grip? {
            if let handle = view as? NHResizeHandle.Grip { return handle }
            for child in view.subviews {
                if let grip = findGrip(child) { return grip }
            }
            return nil
        }
        let grip = findGrip(editor.contentView!)!
        let origin = grip.convert(NSPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: nil)
        func resizeEvent(_ type: NSEvent.EventType, _ point: NSPoint, in panel: NSWindow = editor) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let target = NSPoint(x: origin.x + 760 - start.width, y: origin.y + start.height - 480)
        grip.mouseDown(with: resizeEvent(.leftMouseDown, origin))
        grip.mouseDragged(with: resizeEvent(.leftMouseDragged, target))
        grip.mouseUp(with: resizeEvent(.leftMouseUp, target))
        let resized = editor.frame
        precondition(resized.size == NSSize(width: 760, height: 480) && resized.maxY == start.maxY)
        func dragHeight(_ view: NSView) -> CGFloat? {
            if view is NHWindowDragRegion.DragView { return view.bounds.height }
            for child in view.subviews {
                if let height = dragHeight(child) { return height }
            }
            return nil
        }
        let previousSize = UserDefaults.standard.string(forKey: "dragBarStyle")
        for size in [NHDragBarStyle.standard, .mini, .standard] {
            UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
            wait("live header " + size.rawValue) {
                guard let height = dragHeight(editor.contentView!) else { return false }
                return abs(height - size.height) < 1
            }
            precondition(editor.frame == resized && a.hasControl)
        }
        UserDefaults.standard.set(previousSize, forKey: "dragBarStyle")
        workspace.editTerminal()
        precondition(workspace.editorWindow === editor && editor.frame == resized)
        func closeUnchanged(_ window: NSWindow) {
            // Never hang unattended if a focus change spuriously dirties the form.
            let watchdog = Timer(timeInterval: 1, repeats: false) { _ in
                MainActor.assumeIsolated {
                    if NSApp.modalWindow != nil { NSApp.abortModal() }
                }
            }
            RunLoop.main.add(watchdog, forMode: .common)
            defer { watchdog.invalidate() }
            window.performClose(nil)
        }
        closeUnchanged(editor)
        wait("clean editor close") { workspace.editorWindow == nil }
        precondition(workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
        workspace.editTerminal(workspace.saved.shells[first]!)
        let reopened = workspace.editorWindow!
        wait("reopened editor") { reopened.isVisible && reopened.contentView?.window === reopened }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(reopened !== editor && reopened.frame == resized, "Expected \(resized), restored \(reopened.frame)")
        closeUnchanged(reopened)
        wait("reopened editor closed") { workspace.editorWindow == nil }
        let editorArea = editor.screen?.visibleFrame ?? window.screen!.visibleFrame
        let tall = NSRect(x: editorArea.minX + 10, y: editorArea.minY + 10, width: min(1090, editorArea.width - 40), height: min(888, editorArea.height - 40))
        for editing in [true, false] {
            let shell = editing ? workspace.saved.shells[first]! : Shell()
            workspace.editTerminal(shell)
            let panel = workspace.editorWindow!
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            let frame = editing ? tall : NSRect(origin: tall.origin, size: editorMinimum)
            panel.setFrame(frame, display: true)
            NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: panel)
            closeUnchanged(panel)
            workspace.editTerminal(shell)
            let restored = workspace.editorWindow!
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            precondition(restored.minSize == editorMinimum && restored.frame == frame, "Expected \(frame), got \(restored.frame)")
            precondition(restored.contentView?.subviews.first?.frame.size == frame.size)
            closeUnchanged(restored)
        }
        print("PASS independent new and edit window heights and 560 × 420 minimum")
        print("PASS live Standard and Mini bars, editor move, resize, refocus, close and frame restoration")
        let defaults = UserDefaults.standard
        let sizeKey = "detached.size.Caronte.settings"
        let keys = [sizeKey, "window.position.Caronte.settings", "NSWindow Frame Caronte.settings"]
        let previous = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, previous) { defaults.set(value, forKey: key) } }
        for key in keys { defaults.removeObject(forKey: key) }
        workspace.showSettings(providers)
        let settings = workspace.settingsWindow!
        wait("settings header") { settings.isVisible && dragHeight(settings.contentView!) != nil }
        let area = settings.screen!.visibleFrame
        let minimum = NSSize(width: min(660, area.width), height: min(470, area.height))
        let initial = settings.frame
        precondition(settings.minSize == minimum && initial.size == minimum, "First open \(initial), min \(settings.minSize)")
        precondition(abs(initial.midX - area.midX) <= 1 && abs(initial.midY - area.midY) <= 1)
        precondition(workspace.settingsPage == .appearance)
        click("arrow.down.left.and.arrow.up.right", in: settings)
        wait("expanded Settings") { settings.isZoomed }
        click("arrow.up.right.and.arrow.down.left", in: settings)
        wait("restored Settings geometry") { !settings.isZoomed && settings.frame == initial }
        click("minus", in: settings)
        wait("minimized Settings") { settings.isMiniaturized }
        workspace.showSettings(providers)
        wait("reopened minimized Settings") { settings.isVisible && !settings.isMiniaturized }
        precondition(settings.frame == initial && workspace.settingsWindow === settings)
        print("PASS Settings expand, restore, minimize and refocus")
        let pages = SettingsTab.allCases.flatMap(\.pages)
        SoftwareUpdates.shared.start(in: workspace)
        let updates = SoftwareUpdates.shared
        precondition(!updates.enabled, "Debug builds must wait for a manual check")
        precondition(updates.responds(to: NSSelectorFromString("allowedChannelsForUpdater:")))
        precondition(updates.responds(to: NSSelectorFromString("feedURLStringForUpdater:")))
        let originalFeed = updates.localFeed
        for address in ["https://localhost/appcast.xml", "http://example.com/appcast.xml",
                        "http://localhost@example.com/appcast.xml", "http://127.0.0.1:65536/appcast.xml",
                        "http://127.0.0.1:8000/", "http://localhost:8000/appcast.xml#fragment"] {
            updates.localFeed = address
            updates.check()
            precondition(updates.feedOverride == nil && !updates.enabled)
        }
        updates.localFeed = "http://localhost:8123/dev/appcast.xml"
        precondition(updates.channels.isEmpty && updates.feedOverride == updates.localFeed)
        updates.localFeed = originalFeed
        precondition(updates.feedOverride == originalFeed && !updates.enabled)
        print("PASS manual Debug Sparkle feed and loopback validation")
        precondition(pages == [.appearance, .drawer, .sessions, .shortcuts, .updates, .agent, .defaults, .profiles, .themes, .hosts])
        for tab in SettingsTab.allCases {
            for page in tab.pages {
                workspace.showSettings(providers, page: page)
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                precondition(workspace.settingsWindow === settings && workspace.settingsPage == page && page.tab == tab)
                precondition(settings.frame == initial && settings.minSize == minimum)
            }
        }
        workspace.showSettings(providers, page: .profiles, profile: workspace.saved.profiles[1].id)
        wait("profile deep link") { workspace.profileToEdit == nil && workspace.settingsPage == .profiles }
        workspace.showSettings(providers, page: .drawer)
        workspace.showSettings(providers)
        precondition(workspace.settingsPage == .drawer && a.hasControl)
        print("PASS all Settings destinations, profile and drawer routes, and refocus")
        precondition(!settings.styleMask.contains(.titled) && settings.styleMask.contains(.resizable))
        let handle = findGrip(settings.contentView!)!
        let corner = handle.convert(NSPoint(x: handle.bounds.midX, y: handle.bounds.midY), to: nil)
        let smaller = NSPoint(x: corner.x - 150, y: corner.y + 120)
        handle.mouseDown(with: resizeEvent(.leftMouseDown, corner, in: settings))
        handle.mouseDragged(with: resizeEvent(.leftMouseDragged, smaller, in: settings))
        handle.mouseUp(with: resizeEvent(.leftMouseUp, smaller, in: settings))
        precondition(settings.frame == initial, "Corner handle allowed shrinking below the minimum")
        print("PASS Settings first open centered at minimum size, native minimum and resize handle")
        let frame = CGRect(x: area.minX + 50, y: area.maxY - 580, width: 740, height: 540)
        settings.setFrame(frame, display: true)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: settings)
        precondition(defaults.array(forKey: sizeKey) as? [Double] == [740, 540])
        for style in NHDragBarStyle.allCases {
            UserDefaults.standard.set(style.rawValue, forKey: "dragBarStyle")
            wait("settings " + style.rawValue) { dragHeight(settings.contentView!) == style.height }
        }
        UserDefaults.standard.set(previousSize, forKey: "dragBarStyle")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let drawerFrame = window.frame
        func dragRegion(_ view: NSView) -> NHWindowDragRegion.DragView? {
            if let drag = view as? NHWindowDragRegion.DragView { return drag }
            return view.subviews.lazy.compactMap(dragRegion).first
        }
        let bar = dragRegion(settings.contentView!)!
        let point = bar.convert(NSPoint(x: bar.bounds.midX, y: bar.bounds.midY), to: nil)
        func dragEvent(_ type: NSEvent.EventType, _ location: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: settings.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        bar.mouseDown(with: dragEvent(.leftMouseDown, point))
        bar.mouseDragged(with: dragEvent(.leftMouseDragged, CGPoint(x: point.x + 18, y: point.y - 20)))
        bar.mouseUp(with: dragEvent(.leftMouseUp, point))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let moved = settings.frame
        precondition(moved == frame.offsetBy(dx: 18, dy: -20), "Settings moved to \(moved)")
        workspace.showSettings(providers)
        precondition(workspace.settingsWindow === settings && settings.frame == moved)
        click("xmark", in: settings)
        wait("close Settings") { workspace.settingsWindow == nil }
        workspace.showSettings(providers)
        let restored = workspace.settingsWindow!
        wait("restored Settings") { restored.isVisible && restored.frame == moved }
        precondition(restored !== settings && a.hasControl && workspace.settingsPage == .appearance)
        precondition(window.frame == drawerFrame, "Drawer changed from \(drawerFrame) to \(window.frame)")
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: restored.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        if !restored.performKeyEquivalent(with: escape) { restored.sendEvent(escape) }
        wait("Escape closes Settings") { workspace.settingsWindow == nil }
        // The child reads this temporary home immediately, before an asynchronous defaults write may finish.
        precondition(defaults.synchronize(), "Could not persist Settings placement for relaunch")
        let child = Process()
        child.executableURL = Bundle.main.executableURL
        child.arguments = [home, "-mode", "System"]
        var environment = ProcessInfo.processInfo.environment
        environment["CARONTE_EXPECT_SETTINGS_FRAME"] = NSStringFromRect(moved)
        child.environment = environment
        try child.run()
        child.waitUntilExit()
        precondition(child.terminationStatus == 0)
        defaults.set([848, 406], forKey: sizeKey)
        workspace.showSettings(providers)
        let repaired = workspace.settingsWindow!
        let width = min(848, area.width)
        let expected = NSRect(x: min(moved.minX, area.maxX - width), y: moved.maxY - 470, width: width, height: 470)
        precondition(repaired.frame == expected, "Old size expected \(expected), got \(repaired.frame)")
        let movedOnly = expected.offsetBy(dx: 0, dy: 12)
        repaired.setFrameOrigin(movedOnly.origin)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        repaired.performClose(nil)
        workspace.showSettings(providers)
        let movedPanel = workspace.settingsWindow!
        precondition(movedPanel.frame == movedOnly)
        let resizedOnly = NSRect(x: movedOnly.minX, y: movedOnly.maxY - 500, width: 720, height: 500)
        movedPanel.setFrame(resizedOnly, display: true)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: movedPanel)
        movedPanel.performClose(nil)
        workspace.showSettings(providers)
        precondition(workspace.settingsWindow?.frame == resizedOnly)
        workspace.settingsWindow?.performClose(nil)
        print("PASS Settings move-only and resize-only restoration")
        print("PASS Settings persisted across processes and restored an undersized save at the minimum height")
        print("PASS independent Settings header, resize, move, refocus and reopen")
    }
    func capture(_ content: NSView, name: String, background: CGColor? = nil) throws {
        if let path = ProcessInfo.processInfo.environment["CARONTE_TOOLBAR_CAPTURE_DIR"] {
            let directory = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSDebugDescriptionErrorKey: "Capture \(name) \(content.bounds)"])
            }
            content.cacheDisplay(in: content.bounds, to: image)
            // SwiftTerm clears its drawing surface to reveal the backing layer.
            if let background, let context = NSGraphicsContext(bitmapImageRep: image)?.cgContext {
                context.setBlendMode(.destinationOver)
                context.setFillColor(background)
                context.fill(content.bounds)
            }
            guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: directory.appendingPathComponent(name + ".png"))
        }
    }
    func checkToolbar(_ host: NSWindow, detached: Bool, name: String) throws {
        let content = host.contentView!
        func button(_ symbol: String) -> NSView? { marker(content, "drawer-toolbar-" + symbol) }
        let action = detached ? "arrow.down.left.square" : "arrow.up.right.square"
        let size: CGFloat = UserDefaults.standard.string(forKey: "dragBarStyle") == "Mini" ? 32 : 46
        wait(name) { button(action) != nil && marker(content, "terminal-toolbar")?.bounds.height == size }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        content.layoutSubtreeIfNeeded()
        precondition(host.toolbar == nil)
        func rect(_ symbol: String) -> CGRect {
            let item = button(symbol)!
            return item.convert(item.bounds, to: nil)
        }
        precondition(button("rectangle.grid.2x2") == nil, "Unexpected Pane Previews button")
        let toolbar = marker(content, "terminal-toolbar")!
        precondition(button("rectangle.badge.xmark") == nil)
        let captions = workspace.saved.layout.tree.terminals.compactMap { marker(content, "pane-caption-" + $0.uuidString) }
        let count = workspace.maximized[workspace.saved.layout.id] == nil ? workspace.saved.layout.tree.terminals.count : 1
        precondition(captions.count == (count > 1 ? count : 0) && captions.allSatisfy { $0.bounds.height == 26 })
        var symbols = ["rectangle.split.2x1", "rectangle.split.1x2", "magnifyingglass", "sparkles", action]
        if !detached || count > 1 { symbols.append("network") }
        if detached { symbols += ["minus", "xmark"] }
        let buttons = symbols.map(rect)
        for (index, frame) in buttons.enumerated() {
            precondition(frame.width > 0 && abs(frame.midY - buttons[0].midY) < 1)
            precondition(toolbar.convert(toolbar.bounds, to: nil).contains(frame), "Clipped button: \(symbols[index])")
            precondition(!buttons.prefix(index).contains { $0.intersects(frame) })
        }
        if detached {
            let expand = "arrow.down.left.and.arrow.up.right"
            let restore = "arrow.up.right.and.arrow.down.left"
            precondition(button(host.isZoomed ? restore : expand) != nil)
            precondition(button(host.isZoomed ? expand : restore) == nil)
        } else {
            precondition(rect("chevron.left").minY > buttons[0].maxY)
        }
        try capture(content, name: name)
    }
    func previewTerminal(_ view: NSView) -> TerminalView? {
        if let terminal = view as? TerminalView { return terminal }
        return view.subviews.lazy.compactMap(previewTerminal).first
    }
    let runtime = workspace.runtimes[first]
    for size in NHDragBarStyle.allCases {
        UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
        try checkToolbar(window, detached: false, name: "docked-" + size.rawValue)
    }
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        for mode in NHDrawerPresentation.allCases {
            UserDefaults.standard.set(mode.rawValue, forKey: "drawerPresentation")
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            window.setContentSize(NSSize(width: 620, height: 420))
            try checkToolbar(window, detached: false, name: "minimum-" + mode.rawValue)
        }
        UserDefaults.standard.set("Center", forKey: "drawerPresentation")
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        window.setContentSize(NSSize(width: 1000, height: 660))
    }
    UserDefaults.standard.set(true, forKey: "drawerAboveApps")
    wait("pinned drawer") { window.level == .floating }
    workspace.detach(providers)
    wait("detached owner") { runtime?.view?.window === workspace.terminalWindow && workspace.detached }
    let firstWindow = workspace.terminalWindow!
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        // Only the foreground fixture can require a key window above the pinned drawer.
        wait("detached terminal responder") { firstWindow.firstResponder === a.view }
        print("PASS detached terminal responder")
    }
    for size in NHDragBarStyle.allCases {
        UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
        try checkToolbar(firstWindow, detached: true, name: "detached-" + size.rawValue)
    }
    let originalProfile = workspace.saved.layout.state(first).profile
    for profile in [workspace.saved.profiles[2].id, originalProfile] {
        workspace.updatePane(first) { $0.profile = profile }
        let style = workspace.saved.style(first)
        wait("detached drawer matches " + style.profile.name) {
            let color = ShellPalette.color(style.palette.background)
            return previewTerminal(window.contentView!)?.nativeBackgroundColor == color
                && runtime?.view?.nativeBackgroundColor == color
        }
        try capture(window.contentView!, name: "drawer-" + style.profile.name)
        precondition(a.hasControl)
    }
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        let original = firstWindow.frame
        precondition(firstWindow.minSize == NSSize(width: 580, height: 420), "min \(firstWindow.minSize), content \(firstWindow.contentMinSize)")
        firstWindow.setFrame(NSRect(origin: original.origin, size: firstWindow.minSize), display: true)
        try checkToolbar(firstWindow, detached: true, name: "minimum-detached")
        firstWindow.performZoom(nil)
        wait("zoom detached terminal") { firstWindow.isZoomed }
        try checkToolbar(firstWindow, detached: true, name: "zoomed-detached")
        firstWindow.setFrame(original, display: true)
        wait("manual resize clears Zoom") { !firstWindow.isZoomed }
        try checkToolbar(firstWindow, detached: true, name: "resized-detached")
        precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
        print("PASS minimum toolbar sizes")
    }
    UserDefaults.standard.set(false, forKey: "drawerAboveApps")
    wait("unpinned drawer") { window.level == .normal }
    let separate = Shell(name: "Independent", folder: home, executable: "/bin/bash")
    try workspace.saveShell(separate, original: nil)
    let extra = workspace.runtimes[separate.id]!
    wait("second independent shell") { extra.link.hasControl && extra.view?.window === window }
    workspace.detach(providers)
    wait("two detached windows") { workspace.windows.count == 2 && extra.view?.window === workspace.terminalWindow }
    try workspace.open(.init("terminal", first))
    precondition(runtime?.view?.window === firstWindow && workspace.runtimes[first] === runtime)
    workspace.updatePane(first) { $0.zoom = 1 }
    precondition(workspace.saved.owner(of: first)?.state(first).zoom == 1)
    precondition(workspace.saved.owner(of: separate.id)?.state(separate.id).zoom == 0)
    workspace.updatePane(first) { $0.zoom = 0 }
    workspace.execute(workspace.confirmation(.close, for: separate.id)!)
    wait("independent shell exit") { separate.terminalRecord == nil }
    workspace.terminalWindow?.performClose(nil)
    try finishTerminal(workspace, workspace.terminalRequest(.delete, for: separate))
    try workspace.dock(.init("terminal", first))
    wait("docked owner") { !workspace.detached && runtime?.view?.window === window }
    precondition(workspace.runtimes[first] === runtime && a.hasControl)
    precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
    workspace.saved.shelf = true
    let history = workspace.drawer?.state.current
    let area = firstWindow.screen?.visibleFrame ?? window.screen!.visibleFrame
    var expected = CGRect(x: area.minX + 90, y: area.maxY - 530, width: 690, height: 480)
    func checkRestored(_ floating: NSWindow) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        precondition(floating.frame == expected, "Expected \(expected), got \(floating.frame)")
        precondition(floating.contentView!.bounds.size == expected.size)
    }
    for cycle in 0..<3 {
        try workspace.detach(.init("terminal", first), providers: providers)
        let floating = workspace.terminalWindow!
        wait("row detach") { runtime?.view?.window === floating }
        if cycle == 0 {
            floating.setFrame(expected, display: true)
            NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: floating)
        }
        checkRestored(floating)
        if cycle == 1 {
            expected = expected.offsetBy(dx: 20, dy: -30)
            floating.setFrameOrigin(expected.origin)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        try workspace.detach(.init("terminal", first), providers: providers)
        precondition(workspace.windows.count == 1 && workspace.terminalWindow === floating)
        precondition(workspace.saved.shelf == true && workspace.drawer?.state.current == history)
        if cycle == 0 {
            UserDefaults.standard.removeObject(forKey:SessionCloseChoice.key)
            floating.performClose(nil)
            wait("first close explains background sessions") { floating.attachedSheet != nil }
            floating.endSheet(floating.attachedSheet!, returnCode:.alertSecondButtonReturn)
            wait("cancel close") { floating.attachedSheet == nil }
            precondition(a.hasControl && SessionCloseChoice.preferred() == .ask)
            UserDefaults.standard.set(SessionCloseChoice.stop.rawValue, forKey:SessionCloseChoice.key)
            floating.performClose(nil)
            wait("remembered stop still requires confirmation") { floating.attachedSheet != nil }
            floating.endSheet(floating.attachedSheet!, returnCode:.alertFirstButtonReturn)
            wait("cancel stop") { floating.attachedSheet == nil }
            precondition(a.hasControl && workspace.terminalWindow === floating)
            UserDefaults.standard.removeObject(forKey:SessionCloseChoice.key)
        }
        if cycle == 2 {
            precondition(floating.makeFirstResponder(a.view))
            sendCloseKey(to: floating)
        } else {
            click("xmark", in: floating)
        }
        if cycle == 0 {
            wait("remember running shells") { floating.attachedSheet != nil }
            let sheet = floating.attachedSheet!
            clickMarker("session-remember",in:sheet)
            floating.endSheet(sheet, returnCode:.alertFirstButtonReturn)
        }
        wait("window close preserves shell") { workspace.terminalWindow == nil }
        precondition(workspace.saved.shelf == true && a.hasControl)
        precondition(SessionCloseChoice.preferred() == .keep)
        wait("closed shell appears in menu count") { workspace.sessions.background.contains(first) }
    }
    print("PASS close, cancel, remember and count background sessions")
    try workspace.open(.init("terminal", first))
    wait("reopen after detach") { runtime?.view?.window === window }
    precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
    let route = workspace.drawer?.state.current
    for _ in 0..<3 {
        workspace.detach(providers)
        wait("detach layout") { workspace.detached && runtime?.view?.window === workspace.terminalWindow }
        let floating = workspace.terminalWindow!
        checkRestored(floating)
        // Temporary vertical expansion during docking must not become the saved height.
        floating.setFrame(CGRect(x: expected.minX, y: area.minY, width: expected.width, height: area.height), display: true)
        try workspace.dock(.init("layout", workspace.saved.layout.id))
        wait("dock layout") { runtime?.view?.window === window }
        precondition(workspace.drawer?.state.current == route && a.hasControl)
    }
    print("PASS inline terminal controls, repeated row detach, dock and session continuity")
    func checkBlocks() throws {
        let shell = a.view!
        let original = workspace.saved.profiles[0].blocks
        let lease = a.lease
        let explicit = workspace.saved.profiles[1]
        workspace.updatePane(first) { $0.profile = explicit.id }
        let before = workspace.saved.shells[first]!
        func editBlocks(_ enabled: Bool?) {
            let saved = workspace.saved.shells[first]!
            workspace.editOwner(of: first)
            let panel = workspace.editorWindow!
            panel.setContentSize(NSSize(width: 1080, height: 760))
            let content = panel.contentView!
            let control = enabled == nil ? "reset-terminal-blocks" : "toggle-terminal-blocks"
            wait("command blocks control") { marker(content, control) != nil }
            let target = marker(content, control)!
            target.scrollToVisible(target.bounds)
            clickMarker(control, in: panel)
            wait("sample follows draft") { (marker(content, "command-history") != nil) == (enabled ?? false) }
            if enabled == true {
                let sample = marker(content, "command-history") as! NSScrollView
                wait("sample fits its clip view") {
                    guard let document = sample.documentView, !document.subviews.isEmpty else { return false }
                    return document.frame.width == sample.contentSize.width
                        && document.subviews.allSatisfy { $0.frame.maxX <= sample.contentSize.width }
                }
            }
            precondition(workspace.saved.shells[first] == saved && a.commandHistoryEnabled == (saved.blocksOverride ?? false))
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            if !panel.performKeyEquivalent(with: event) { panel.sendEvent(event) }
            wait("edit saved on running shell") {
                workspace.editorWindow == nil && workspace.saved.shells[first]?.blocksOverride == enabled
                    && a.commandHistoryEnabled == (enabled ?? false)
            }
            precondition(workspace.saved.style(first).profile.id == explicit.id && workspace.saved.profiles[1] == explicit)
            precondition(a.view === shell && a.lease == lease && before.terminalRecord?.secret == firstSecret)
        }
        if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
            editBlocks(true)
            editBlocks(false)
            editBlocks(true)
            editBlocks(nil)
            print("PASS live terminal editor, override, reset and preview with explicit profile")
        }
        workspace.updatePane(first) { $0.profile = originalProfile }
        workspace.saved.profiles[0].blocks = true
        wait("enable command blocks") { a.commandHistoryEnabled }
        func submit(_ command: String) -> String {
            let last = a.recent.last?.id
            shell.send(txt: command + "\r")
            wait("block result") { a.promptReady && a.recent.last?.id != last }
            return a.recent.last!.id!.uuidString
        }
        func output(_ id: String) -> NSTextView? {
            marker(window.contentView!, "block-output-" + id) as? NSTextView
        }
        let short = submit("printf '\\033[32mgreen\\033[0m\\n'")
        wait("colored short block") { output(short)?.string == "green" }
        let attributes = output(short)!.attributedString().attributes(at: 0, effectiveRange: nil)
        let palette = workspace.saved.style(first).palette
        precondition(attributes[.foregroundColor] as? NSColor == ShellPalette.color(palette.ansi[2]))
        precondition(attributes[.backgroundColor] as? NSColor == ShellPalette.color(palette.background))
        let long = submit("seq 1 1500")
        func history() -> NSScrollView? {
            marker(window.contentView!, "command-history") as? NSScrollView
        }
        func atEnd() -> Bool {
            guard let scroll = history(), let doc = scroll.documentView else { return false }
            return scroll.documentVisibleRect.maxY >= doc.frame.height - 1
        }
        wait("latest block fills the pane and shows the last line") {
            guard let text = output(long), let scroll = history() else { return false }
            return text.enclosingScrollView === scroll && text.visibleRect.height > shell.bounds.height * 0.7
                && atEnd() && text.string.hasPrefix("1\n2\n") && text.string.hasSuffix("\n1500") && output(short) == nil
        }
        let scroll = history()!
        let height = scroll.documentView!.frame.height
        let header = marker(window.contentView!, "block-toggle-" + long)!
        let position = header.convert(header.bounds, to: nil)
        let caret = shell.convert(shell.caretFrame, to: nil)
        precondition(caret.minY >= 0 && caret.maxY < position.minY)
        precondition(shell.subviews.compactMap { $0 as? NSScroller }.allSatisfy { $0.alphaValue == 0 })
        clickMarker("block-toggle-" + long, in: window)
        wait("collapse newest and shrink scrollbar range") {
            output(long) == nil && scroll.documentView!.frame.height < height
        }
        clickMarker("block-toggle-" + long, in: window)
        wait("reopen newest at last line") { output(long) != nil && atEnd() }
        scroll.contentView.scroll(to: CGPoint(x: 0, y: height / 2))
        wait("history scroll pauses following") { !atEnd() && !marker(window.contentView!, "history-latest")!.isHidden }
        precondition(header.convert(header.bounds, to: nil) == position)
        clickMarker("history-latest", in: window)
        wait("jump to last line") { atEnd() }
        let initialFrame = window.frame
        let initialHeight = scroll.contentSize.height
        var resized = initialFrame
        resized.size.height -= 48
        window.setFrame(resized, display: true)
        wait("keep last line visible on resize") { atEnd() && scroll.contentSize.height < initialHeight - 20 }
        window.setFrame(initialFrame, display: true)
        wait("restore height and keep following") { atEnd() && scroll.contentSize.height == initialHeight }
        let failed = submit("printf 'failed\\n'; false")
        wait("previous visible output stays open on failure") { output(long) != nil && output(failed)?.string == "failed" }
        precondition(a.recent.last?.code == 1)
        let next = submit("printf 'ready\\n'")
        wait("three visible results above the prompt") {
            output(next) != nil && output(failed) != nil && output(long) != nil && atEnd()
        }
        let newest = submit("seq 1 1600")
        wait("new result takes the whole viewport") { output(newest) != nil && atEnd() }
        let current = history()!
        let foldedHeight = current.documentView!.frame.height
        current.contentView.scroll(to: .zero)
        wait("return to folded headers above the newest command") {
            marker(window.contentView!, "block-toggle-" + long) != nil &&
                output(long) == nil && output(failed) == nil && output(next) == nil
        }
        clickMarker("block-toggle-" + long, in: window)
        wait("historical result shares the single scrollbar") {
            guard let text = output(long) else { return false }
            return text.enclosingScrollView === history() && text.visibleRect.maxY >= text.bounds.maxY - 1
        }
        let edge = current.documentVisibleRect.maxY
        current.contentView.scroll(to: CGPoint(x: 0, y: edge - 12))
        wait("next heading pushes the previous one away before folding") {
            guard let old = marker(window.contentView!, "block-toggle-" + long),
                let incoming = marker(window.contentView!, "block-toggle-" + failed) else { return false }
            return old.frame.maxY == incoming.frame.minY && old.frame.intersection(current.documentVisibleRect).height == 12
                && current.documentView!.frame.height > foldedHeight
        }
        current.contentView.scroll(to: CGPoint(x: 0, y: edge + 3))
        wait("folding a reopened block preserves the next header position") {
            guard let incoming = marker(window.contentView!, "block-toggle-" + failed) else { return false }
            return current.documentView!.frame.height == foldedHeight &&
                incoming.frame.minY - current.documentVisibleRect.minY == -3
        }
        current.contentView.scroll(to: .zero)
        wait("manually reopened output returns folded") { output(long) == nil && !atEnd() }
        clickMarker("history-latest", in: window)
        wait("newer block below the viewport stayed open") { output(newest) != nil && atEnd() }
        a.finder.open()
        wait("native Find scrollback") { output(newest) == nil }
        a.finder.close()
        wait("restore inline history") { output(newest) != nil }
        _ = submit("saved_prompt=$PS1; PS1='checks\\n> '")
        let stamp = submit("date")
        func checkPrompt(_ panel: NSWindow, _ label: String) {
            wait("two-line prompt anchored after " + label) {
                guard shell.window === panel,
                    let surface = marker(panel.contentView!, "command-history") as? NSScrollView,
                    let output = marker(panel.contentView!, "block-output-" + stamp),
                    let header = marker(panel.contentView!, "block-toggle-" + stamp) else { return false }
                let caret = shell.convert(shell.caretFrame, to: nil)
                let gap = surface.convert(surface.bounds, to: nil).minY - caret.maxY
                return caret.minY >= 0 && abs(gap - caret.height) <= 1 &&
                    abs(surface.documentVisibleRect.maxY - output.frame.maxY - 6) <= 1 &&
                    abs(output.frame.minY - header.frame.maxY - 5) <= 1
            }
        }
        func resizeHistory(_ panel: NSWindow) {
            let original = panel.frame
            for size in [NSSize(width: 680, height: 450), NSSize(width: 970, height: 710), original.size] {
                panel.setFrame(NSRect(origin: original.origin, size: size), display: true)
                RunLoop.main.run(until: Date().addingTimeInterval(0.18))
                checkPrompt(panel, "resize to \(size)")
            }
        }
        checkPrompt(window, "command completion")
        resizeHistory(window)
        workspace.detach(providers)
        wait("detach with history") { workspace.detached && shell.window === workspace.terminalWindow }
        let detached = workspace.terminalWindow!
        checkPrompt(detached, "detach")
        resizeHistory(detached)
        try workspace.dock(.init("layout", workspace.saved.layout.id))
        checkPrompt(window, "dock")
        _ = submit("PS1=$saved_prompt; unset saved_prompt")
        print("PASS compact block spacing and multiline prompt through embedded resize, detach, resize and dock")
        workspace.saved.profiles[0].blocks = original
        wait("disable blocks") { !a.commandHistoryEnabled }
        precondition(a.hasControl && a.view === shell)
        print("PASS unified command history, ANSI, sticky header handoff, viewport folding, follow, prompt and Find")
    }
    try checkBlocks()
    a.view!.send(txt: "printf 'αβγ-%d\\n' 123\r")
    wait("unicode") { a.screenText.contains("αβγ-123") && a.promptReady }
    let preview = NSHostingView(
        rootView: LivePanePreview(
            record: workspace.saved.shells[first]!.terminalRecord!, style: workspace.saved.style(first)))
    preview.frame = NSRect(x: 0, y: 0, width: 210, height: 115)
    window.contentView!.addSubview(preview)
    func previewContains(_ text: String, in view: NSView) -> Bool {
        guard let terminal = previewTerminal(view) else { return false }
        return String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self).contains(text)
    }
    wait("initial pane preview") { previewContains("αβγ-123", in: preview) }
    let previewRecord = workspace.saved.shells[first]!.terminalRecord!
    var previewStyle = workspace.saved.style(first)
    func checkIdlePreview(_ name: String) throws {
        preview.rootView = LivePanePreview(record: previewRecord, style: previewStyle)
        wait(name) {
            guard let pane = previewTerminal(preview) else { return false }
            return pane.nativeBackgroundColor == ShellPalette.color(previewStyle.palette.background)
                && pane.font == previewStyle.profile.font && previewContains("αβγ-123", in: preview)
        }
        let background = previewTerminal(preview)!.layer!.backgroundColor!
        precondition(background == ShellPalette.color(previewStyle.palette.background).cgColor)
        try capture(preview, name: name, background: background)
        precondition(a.hasControl)
    }
    previewStyle.palette = .paper
    previewStyle.profile.theme = previewStyle.palette.id
    try checkIdlePreview("caronte-paper")
    // An installed theme may change without changing its identifier.
    previewStyle.palette.background = ShellPalette.midnight.background
    previewStyle.palette.foreground = ShellPalette.midnight.foreground
    try checkIdlePreview("caronte-dark")
    previewStyle.profile.points += 3
    try checkIdlePreview("caronte-zoom")
    a.view!.send(txt: "printf 'preview-%d\\n' 456\r")
    wait("live pane preview") { previewContains("preview-456", in: preview) && a.promptReady }
    preview.removeFromSuperview()
    precondition(a.hasControl)
    print("PASS live preview updated without taking control")
    a.finder.open()
    a.finder.update("αβγ-123")
    precondition(!a.finder.missing)
    a.finder.close()
    func menu(_ id: UUID, throughWindow: Bool = false) -> NSMenu {
        let shell = workspace.runtimes[id]!.view!
        let window = shell.window!
        let event = NSEvent.mouseEvent(with: .rightMouseDown, location: shell.convert(NSPoint(x: 30, y: 30), to: nil),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        if !throughWindow { return shell.menu(for: event)! }
        @MainActor final class Tracking { var menu: NSMenu? }
        let tracking = Tracking()
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification,
            object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let menu = note.object as? NSMenu else { return }
                tracking.menu = menu
                let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
                    MainActor.assumeIsolated { menu.cancelTracking() }
                }
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        window.sendEvent(event)
        guard let menu = tracking.menu else { preconditionFailure("Missing right-click menu") }
        return menu
    }
    func chooseMenu(_ menu: NSMenu, _ title: String) {
        let index = menu.indexOfItem(withTitle: title)
        precondition(index >= 0 && menu.items[index].isEnabled, title)
        menu.performActionForItem(at: index)
    }

    precondition(menu(first).item(withTitle: "Maximize Pane")?.isEnabled == false)
    let split = menu(first).item(withTitle: "Split Pane")!.submenu!
    chooseMenu(split.item(withTitle: "Split Right with Profile")!.submenu!, "Monitoring")

    let second = workspace.saved.layout.focus
    let b = workspace.active!
    wait("split") { b.hasControl && b.promptReady && a.view?.window === window }
    precondition(workspace.saved.layout.state(second).profile == workspace.saved.profiles[1].id)
    var usage = workspace.saved
    let development = usage.profiles[0].id
    let monitoring = usage.profiles[1].id
    usage.shells[first]?.defaultProfile = nil
    precondition(usage.terminalCount(using: development) == 1)
    precondition(usage.terminalCount(using: monitoring) == 1)
    usage.shells[first]?.defaultProfile = monitoring
    precondition(usage.terminalCount(using: monitoring) == 1, "Count a split terminal only once")
    precondition(usage.terminalCount(using: development) == 0)
    try checkToolbar(window, detached: false, name: "split")
    click("magnifyingglass", in: window)
    wait("focused pane search") { b.finder.visible && !a.finder.visible }
    b.finder.close()
    wait("profile") { (b.view as? ShellView)?.paneStyle?.profile.name == "Monitoring" }
    precondition(Workspace().saved.layout == workspace.saved.layout)
    print("PASS provider-free shell, Unicode, search, split and saved pane profile")
    precondition(workspace.saved.shells.count == 1 && workspace.resources == [.init("terminal", first)])
    precondition(workspace.saved.paneShell(second)?.startupCommand == nil)
    precondition(window.makeFirstResponder(b.view))
    workspace.focusPane(second)
    let actions = menu(first, throughWindow: true)
    precondition(actions.items.map { $0.isSeparatorItem ? "-" : $0.title } == [
        "Copy", "Paste", "Select All", "Find…", "-", "Explain Screen", "Terminal Agent", "-",
        "Split Pane", "Maximize Pane", "-", "Profile", "Terminal Settings…", "-", "Close Pane"])
    precondition(actions.item(withTitle: "Close Pane")?.keyEquivalent == "w")
    precondition(actions.item(withTitle: "Close Pane")?.keyEquivalentModifierMask == [.command, .shift])
    precondition(actions.item(withTitle: "Copy")?.isEnabled == false)
    chooseMenu(actions, "Terminal Agent")
    precondition(a.showAgent && !b.showAgent)
    wait("agent choices") { marker(window.contentView!, "terminal-agent-choose-NHAgent") != nil }
    precondition(a.agent.provider.isEmpty && b.agent.provider.isEmpty)
    try capture(window.contentView!, name: "first-agent-choice")
    func agentOptionsWindow() -> NSWindow? {
        app.windows.first { panel in
            panel.isVisible && panel.contentView.flatMap { marker($0, "terminal-agent-options-done") } != nil
        }
    }
    precondition(agentOptionsWindow() == nil)
    a.agent.request = "Explain my selection"
    clickMarker("terminal-agent-choose-NHAgent", in: window)
    wait("NHAgent opens model options") { a.agent.provider == "NHAgent" && agentOptionsWindow() != nil }
    let setup = agentOptionsWindow()!
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    try capture(setup.contentView!, name: "first-agent-options")
    clickMarker("terminal-agent-options-done", in: setup)
    wait("dismiss model options") { agentOptionsWindow() == nil }
    precondition(a.agent.request == "Explain my selection" && !a.agent.running)
    a.agent.request = ""
    a.toggleAgent()
    chooseMenu(menu(first), "Terminal Agent")
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    precondition(agentOptionsWindow() == nil)
    precondition(a.showAgent && a.agent.provider == "NHAgent" && b.agent.provider.isEmpty)
    a.toggleAgent()
    print("PASS explicit pane-local agent choice opens model options once and preserves the draft")
    chooseMenu(menu(first), "Find…")
    precondition(a.finder.visible && !b.finder.visible)
    a.finder.close()
    let options = menu(second).item(withTitle: "Profile")!.submenu!
    precondition(options.items.filter { $0.state == .on }.map(\.title) == ["Monitoring"])
    chooseMenu(options, "Paper")
    precondition(workspace.saved.style(second).profile.name == "Paper" && workspace.saved.style(first).profile.name != "Paper")
    chooseMenu(menu(second).item(withTitle: "Profile")!.submenu!, "Use Terminal Default")
    precondition(workspace.saved.layout.state(second).profile == nil)
    chooseMenu(options, "Monitoring")
    chooseMenu(menu(first), "Maximize Pane")
    wait("maximize") { b.view?.window == nil && a.view?.window === window }
    precondition(b.hasControl && a.hasControl && workspace.saved.layout.tree.terminals == [first, second])
    try checkToolbar(window, detached: false, name: "maximized")
    chooseMenu(menu(first), "Restore Pane")
    wait("restore") { a.view?.window === window && b.view?.window === window }
    precondition(a.screenText.contains("preview-456") && workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        chooseMenu(menu(second), "Terminal Settings…")
        wait("terminal settings from child") { workspace.editorWindow?.title == "Edit Terminal" }
        workspace.editorWindow?.close()
        chooseMenu(menu(second).item(withTitle: "Profile")!.submenu!, "Edit Current Profile…")
        // SwiftUI clears profileToEdit as soon as it consumes the request. Check the resulting editor.
        wait("Monitoring profile editor from child pane") {
            guard workspace.settingsPage == .profiles, let content = workspace.settingsWindow?.contentView else {
                return false
            }
            return marker(content, "profile-editor-" + monitoring.uuidString) != nil
        }
        workspace.settingsWindow?.close()
    }
    print("PASS right-click on sibling, pane-specific agent, Find, profile, settings, maximize and restore")

    func closePaneKey(_ id: UUID) {
        workspace.focusPane(id)
        let view = workspace.runtimes[id]!.view!
        precondition(window.makeFirstResponder(view))
        sendCloseKey(to: window, shift: true)
        precondition(workspace.issue == nil, workspace.issue ?? "")
        if let request = workspace.confirm {
            precondition(request.shell.id == id)
            workspace.confirm = nil
            workspace.execute(request)
        }
        wait("Close Pane key") { workspace.runtimes[id] == nil }
    }
    chooseMenu(menu(second).item(withTitle: "Split Pane")!.submenu!, "Split Down")
    let third = workspace.saved.layout.focus
    wait("third") { workspace.runtimes[third]?.link.hasControl == true && workspace.runtimes[third]?.link.promptReady == true }
    chooseMenu(menu(first).item(withTitle: "Split Pane")!.submenu!, "Split Down")
    let fourth = workspace.saved.layout.focus
    wait("fourth") { workspace.runtimes[fourth]?.link.hasControl == true && workspace.runtimes[fourth]?.link.promptReady == true }
    precondition(workspace.saved.layout.state(third).profile == workspace.saved.profiles[1].id)
    precondition(Drawer(workspace: workspace, service: workspace.drawer!).results == [.init("terminal", first)])
    precondition(workspace.quitTargets.count == 4 && Workspace().saved.layout == workspace.saved.layout)
    try workspace.open(.init("terminal", first))
    precondition(workspace.saved.layout.focus == fourth)
    let arrangement = workspace.saved.layout
    let records = workspace.quitTargets.map(\.terminalRecord)
    precondition(window.makeFirstResponder(workspace.runtimes[fourth]!.view))
    sendCloseKey(to: window)
    wait("Command-W closes the drawer window") { !window.isVisible }
    precondition(workspace.confirm == nil && workspace.saved.layout == arrangement)
    workspace.controller.show()
    wait("reopened drawer with all shells") {
        window.isVisible && arrangement.tree.terminals.allSatisfy { workspace.runtimes[$0]?.link.hasControl == true }
    }
    precondition(workspace.quitTargets.map(\.terminalRecord) == records)
    print("PASS Command-W closes drawer and detached windows without ending shells")
    closePaneKey(fourth)
    precondition(workspace.saved.layout.focus == first && a.hasControl)
    closePaneKey(third)
    precondition(workspace.saved.layout.focus == second && b.hasControl)
    print("PASS four panes in one row, Shift-Command-W and nearest surviving sibling")

    func captureAgent(_ links: [ShellConnection], to url: URL) throws {
        for link in links { try link.view?.setUseMetal(false) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let content = window.contentView!
        let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
        content.cacheDisplay(in: content.bounds, to: rep)
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        for link in links {
            guard let terminal = link.view else { throw CocoaError(.fileReadUnknown) }
            let rect = terminal.convert(terminal.bounds, to: content)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.cgContext.saveGState()
            context.cgContext.translateBy(x: rect.minX, y: content.isFlipped ? content.bounds.height - rect.maxY : rect.minY)
            context.cgContext.clip(to: terminal.bounds)
            terminal.nativeBackgroundColor.setFill()
            terminal.bounds.fill()
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            terminal.draw(terminal.bounds)
            context.cgContext.endTransparencyLayer()
            context.cgContext.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
        }
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }

    for name in ["Claude", "Codex"] {
        let agent = a.agent
        a.showAgent = true
        agent.provider = name
        agent.request = "Verify the disposable shell."
        agent.run(a, path: URL(fileURLWithPath: "Tests/provider.py").path)
        wait(name + " approval") { agent.proposal != nil || !agent.running }
        guard let proposal = agent.proposal, proposal.operation.value == "echo isolated" else {
            fatalError(agent.status)
        }
        let protectedView = a.view!
        let lease = a.lease, previous = a.recent.last?.id
        wait("protection in split caption") { marker(window.contentView!, "terminal-agent-lock") != nil }
        a.toggleAgent()
        wait("hidden agent still protected") {
            marker(window.contentView!, "terminal-agent-lock") != nil && marker(window.contentView!, "terminal-agent-divider") == nil
        }
        protectedView.send(txt: "echo protected-input-leaked\r")
        protectedView.send(txt: "\u{03}\u{04}\u{1b}")
        protectedView.insertText("echo unexpected-composition\r", replacementRange: NSRange(location: NSNotFound, length: 0))
        protectedView.paste(protectedView)
        protectedView.setMarkedText("blocked", selectedRange: NSRange(location: 0, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(!protectedView.hasMarkedText() && agent.proposal?.id == proposal.id && agent.running)
        a.toggleAgent()
        if name == "Claude" {
            workspace.toggleMaximize(first)
            for side in [TerminalAgentPlacement.left, .right, .bottom] {
                workspace.updatePane(first) { $0.agentLayout = TerminalAgentLayout(placement: side) }
                wait("restore saved agent position") {
                    guard let divider = marker(window.contentView!, "terminal-agent-divider") else { return false }
                    return a.agentLayout.placement == side && (side == .bottom ? divider.bounds.height == 8 : divider.bounds.width == 8)
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                if let path = ProcessInfo.processInfo.environment["CARONTE_TOOLBAR_CAPTURE_DIR"] {
                    try captureAgent([a], to: URL(fileURLWithPath: path).appendingPathComponent("agent-" + side.rawValue + ".png"))
                }
                precondition(a.view === protectedView && a.lease == lease && agent.proposal?.id == proposal.id)
            }
            workspace.toggleMaximize(first)
            wait("original split restored") { b.view?.window === window }
        }
        precondition(a.recent.last?.id == previous && !a.screenText.contains("protected-input-leaked"))
        print("PASS protected input, hidden agent, stable shell and approval through docking")
        if name == "Claude", let folder = ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] {
            let root = URL(fileURLWithPath: folder)
            let foreign = root.appendingPathComponent("virgy")
            try proposal.id.uuidString.write(
                to: root.appendingPathComponent("caronte"), atomically: true, encoding: .utf8)
            wait("live peer approval") { FileManager.default.fileExists(atPath: foreign.path) }
            let other = UUID(uuidString: try String(contentsOf: foreign, encoding: .utf8))!
            let before = a.receipt
            agent.decide(other, .session)
            precondition(other != proposal.id && agent.proposal?.id == proposal.id)
            precondition(agent.permissions.isEmpty && before == a.receipt)
            if let path = ProcessInfo.processInfo.environment["NH_APPROVAL_CAPTURE"] {
                try captureAgent([a, b], to: URL(fileURLWithPath: path).appendingPathComponent("caronte-approval.png"))
            }
            try Data().write(to: root.appendingPathComponent("caronte-checked"))
            wait("live peer verified") {
                FileManager.default.fileExists(atPath: root.appendingPathComponent("virgy-checked").path)
            }
            print("PASS Caronte rejected Virgy approval while both requests were pending")
        }
        agent.request = "Keep my draft while docking."
        workspace.detach(providers)
        wait("pending approval in detached window") {
            workspace.detached && a.view?.window === workspace.terminalWindow
                && b.view?.window === workspace.terminalWindow
        }
        try checkToolbar(workspace.terminalWindow!, detached: true, name: "detached-split-" + name)
        precondition(a.agent === agent && agent.proposal?.id == proposal.id)
        chooseMenu(menu(second), "Maximize Pane")
        wait("hidden approval pane") { a.view?.window == nil && b.view?.window === workspace.terminalWindow }
        precondition(agent.proposal?.id == proposal.id && agent.request == "Keep my draft while docking.")
        chooseMenu(menu(second), "Restore Pane")
        wait("restored approval pane") { a.view?.window === workspace.terminalWindow }
        workspace.terminalWindow?.performClose(nil)
        try workspace.open(.init("terminal", first))
        wait("pending approval after docking") { a.view?.window === window && b.view?.window === window }
        precondition(agent.request == "Keep my draft while docking." && agent.proposal?.id == proposal.id)
        precondition(workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
        print("PASS", name, "approval identity, draft and running split survive detach and dock")
        workspace.saved.layout.focus = second
        b.agent.decide(proposal.id, .session)
        precondition(agent.proposal?.id == proposal.id && b.agent.permissions.isEmpty)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let receipt = a.receipt
        agent.decide(proposal.id, .session)
        wait("next decision after docking") { agent.proposal != nil || !agent.running }
        if let revised = agent.proposal, revised.permission == .execute {
            precondition(revised.id != proposal.id && revised.operation.value == proposal.operation.value)
            precondition(a.receipt == receipt && !agent.permissions.contains(.execute))
            agent.decide(revised.id, .once)
        }
        wait("read approval") { agent.proposal?.permission == .history }
        agent.decide(agent.proposal!.id, .once)
        wait("MCP result") { !agent.running }
        precondition(agent.entries.last?.text == "Verified pane" && !b.screenText.contains("isolated"))
        agent.revokeAll()
        precondition(agent.permissions.isEmpty)
        wait("badge disappears on completion") { marker(window.contentView!, "terminal-agent-lock") == nil }
        precondition(!a.screenText.contains("protected-input-leaked") && !a.screenText.contains("unexpected-composition"))
        print("PASS scripted", name, "pane-specific execution, read, revocation")
    }
    if let cli = ProcessInfo.processInfo.environment["SWIFTTERM_LIVE_PROVIDER"],
        let path = ProcessInfo.processInfo.environment["SWIFTTERM_LIVE_PATH"]
    {
        let token = UUID().uuidString
        a.view!.send(txt: "test_value=" + token + "\r")
        wait("test value") { a.promptReady && a.recent.last?.command.contains(token) == true }
        let agent = a.agent
        agent.endSession()
        agent.provider = cli
        let before = a.receipt
        agent.request =
            "Use terminal_run once with exactly echo $test_value. Then use terminal_read_result by command_id and reply with only the UUID."
        agent.run(a, path: path)
        wait("live command") { agent.proposal != nil || !agent.running }
        guard let run = agent.proposal, run.operation.action == .execute, run.operation.value == "echo $test_value"
        else {
            fatalError("Unexpected command or CLI failure")
        }
        agent.decide(run.id, .once)
        wait("live result") { agent.proposal != nil || !agent.running }
        guard let read = agent.proposal, read.operation.action == .result,
            read.operation.value == a.recent.last?.id?.uuidString
        else { fatalError("Unexpected result request") }
        agent.decide(read.id, .once)
        wait("live completion") { !agent.running || agent.proposal != nil }
        precondition(!agent.running && a.receipt == before + 1 && agent.entries.last?.text.contains(token) == true)
        print("PASS live", cli, "received only the approved synthetic result")
    }
    a.showAgent = false
    let outdated = workspace.confirmation(.close, for: first)!
    workspace.replace(first)
    wait("reattach") { workspace.runtimes[first]!.link.hasControl }
    precondition(workspace.saved.shells[first]!.terminalRecord?.secret == firstSecret)
    precondition(workspace.currentLink(for: outdated) == nil)
    workspace.execute(outdated)
    wait("stale confirmation refused") { workspace.issue?.contains("shell changed") == true }
    workspace.issue = nil
    precondition(workspace.saved.shells[first]?.terminalRecord?.secret == firstSecret)
    print("PASS a stale confirmation cannot end a remounted shell")
    let delegate = CaronteDelegate()
    workspace.saved.shelf = true
    wait("shelf") { workspace.runtimes[first]?.view?.window == nil }
    let background = Shell(name: "Background", folder: home, executable: "/bin/bash")
    try workspace.saveShell(background, original: nil)
    workspace.saved.shelf = true
    workspace.startInBackground(background)
    workspace.startInBackground(background)
    let hidden = workspace.runtimes[background.id]!
    wait("background prompt") { hidden.link.hasControl && hidden.link.promptReady }
    precondition(hidden.view?.window == nil && workspace.saved.shelf == true)
    wait("idle background pane") { workspace.sessions.values[background.id]?.kind == .idle }
    let identity = background.terminalRecord!.secret
    hidden.view!.send(txt: "sleep 2; false\r")
    wait("silent foreground work") { workspace.sessions.values[background.id]?.kind == .running }
    wait("background failure") { workspace.sessions.values[background.id]?.exitCode == 1 }
    hidden.view!.send(txt: "sleep 2 &\r")
    wait("background job still running at prompt") { workspace.sessions.values[background.id]?.kind == .jobs }
    wait("background job exit") { workspace.sessions.values[background.id]?.kind == .idle }
    precondition(background.terminalRecord?.secret == identity)
    print("PASS silent foreground command, failure and background child lifetime")
    var edited = background
    edited.blocksOverride = true
    try workspace.saveShell(edited, original: background)
    precondition(hidden.link.commandHistoryEnabled && hidden.view?.window == nil)
    try workspace.saveShell(background, original: edited)
    precondition(!hidden.link.commandHistoryEnabled && background.terminalRecord?.secret == identity)
    if ProcessInfo.processInfo.environment["NH_APPROVAL_TEST_DIR"] == nil {
        let prefs = UserDefaults.standard
        let content = window.contentView!
        func frames(_ view: NSView) -> [CGRect] {
            if view.identifier?.rawValue == "drawer-resource-row", !view.visibleRect.isEmpty {
                return [view.convert(view.bounds, to: content)]
            }
            return view.subviews.flatMap(frames)
        }
        func checkShelf(_ width: CGFloat, columns: Int, name: String) throws {
            window.setContentSize(NSSize(width: width, height: 480))
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let cards = frames(content)
            try capture(content, name: name)
            let xs = Set(cards.map { $0.minX.rounded() }).sorted()
            precondition(cards.count >= 2 && xs.count == columns, "\(name) \(cards)")
            precondition(cards.allSatisfy { abs($0.height - 42) < 1 })
            precondition(columns == 1 || abs(xs[1] - xs[0] - cards[0].width - 8) < 1)
        }
        prefs.set(42.0, forKey: NHDrawerRows.heightKey)
        prefs.set("Compact", forKey: "drawerPresentation")
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try checkShelf(1128, columns: 2, name: "compact-terminals")
        let drawer = workspace.drawer!
        let group = try drawer.createTab(title: "Compact group")
        for id in [first, background.id] { try drawer.linkResource(.init("terminal", id), to: group) }
        prefs.set(false, forKey: NHDrawerRows.previewKey)
        try checkShelf(1128, columns: 2, name: "compact-group")
        try checkShelf(620, columns: 1, name: "compact-narrow")
        prefs.set("Center", forKey: "drawerPresentation")
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try checkShelf(1128, columns: 1, name: "center-group")
        try drawer.deleteTab(group)
        prefs.removeObject(forKey: NHDrawerRows.heightKey)
        prefs.removeObject(forKey: NHDrawerRows.previewKey)
        precondition(hidden.link.hasControl && background.terminalRecord?.secret == identity)
        print("PASS compact terminals and groups, resizing, previews and live session identity")
    }
    try workspace.open(.init("terminal", background.id))
    wait("foreground mount") { hidden.view?.window === window }
    precondition(background.terminalRecord?.secret == identity && workspace.runtimes[background.id] === hidden)
    print("PASS repeated background Start and Open preserve one runtime, emulator and shell")
    let requests = [second, first, background.id].map { workspace.confirmation(.close, for: $0)! }
    var answer: Bool?
    func choose(_ choice: NSApplication.ModalResponse) -> NSApplication.TerminateReply {
        delegate.resolve(choice, workspace: workspace, requests: requests) { answer = $0 }
    }
    precondition(choose(.alertThirdButtonReturn) == .terminateCancel)
    precondition(choose(.alertFirstButtonReturn) == .terminateNow)
    precondition(answer == nil && requests.allSatisfy { workspace.currentLink(for: $0)?.hasControl == true })
    // One unopened shell, one controlled sibling and one detached pane in the same quit.
    workspace.detach(providers)
    wait("detached quit target") { hidden.view?.window === workspace.terminalWindow }
    workspace.replace(second)
    let mixed = [first, background.id, second].map { workspace.confirmation(.close, for: $0)! }
    precondition(workspace.runtimes[second]?.task == nil)
    precondition(delegate.resolve(.alertSecondButtonReturn, workspace: workspace, requests: requests,
        recover: { failure in
            precondition(!failure.beganStopping && failure.details.count == 1)
            return .cancel
        }) { answer = $0 } == .terminateLater)
    wait("changed lease rejected") { answer != nil }
    precondition(answer == false && mixed.allSatisfy { $0.shell.terminalRecord == $0.record })
    answer = nil
    precondition(delegate.resolve(.alertSecondButtonReturn, workspace: workspace, requests: mixed,
        recover: { fatalError("Mixed shutdown failed: \($0.details)") }) { answer = $0 } == .terminateLater)
    wait("quit reply") { answer != nil }
    precondition(answer == true && requests.allSatisfy { $0.shell.terminalRecord == nil })
    print("PASS Cancel and Keep Running preserve all shells, End Sessions awaits all exits")
    workspace.terminalWindow?.performClose(nil)
    window.close()
    print("PASS same session after remount and explicit stop")
    try sshStart(home: home, wait: wait)
    try stopAndDelete(home: home, wait: wait)
    try paneLifecycle(home: home, wait: wait)
    try quitAfterRelaunch(home: home, wait: wait)
}

@MainActor func finishTerminal(_ workspace: Workspace, _ request: Workspace.TerminalRequest) throws {
    var result: Result<Void, Error>?
    Task {
        do {
            try await workspace.endTerminal(request)
            result = .success(())
        } catch { result = .failure(error) }
    }
    let deadline = Date().addingTimeInterval(20)
    while result == nil {
        precondition(Date() < deadline, "Timed out ending terminal")
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
    }
    try result!.get()
    precondition(workspace.endingTerminals.isEmpty)
}

@MainActor func exerciseThemes(_ workspace: Workspace, _ id: UUID, wait: (String, () -> Bool) -> Void) throws {
    let original = workspace.saved
    let runtime = workspace.runtimes[id]!
    let shell = runtime.view!
    let token = original.shells[id]!.terminalRecord!.secret
    let folder = "ports/schemes"
    func collection(_ revision: String, _ color: Int) -> ThemeCatalog {
        var ocean = ShellPalette.paper
        ocean.id = "Ocean"
        ocean.background = color
        var legacy = ShellPalette.evergreen
        legacy.id = "Legacy"
        let source = ThemeSource(repository: "https://themes.invalid/git", folder: folder, revision: revision)
        return ThemeCatalog(source: source, entries: [
            "Ocean": .init(path: folder + "/Ocean.itermcolors", palette: ocean),
            "Legacy": .init(path: folder + "/Legacy.itermcolors", palette: legacy)
        ], skipped: 0)
    }
    let first = collection("one", 0x112233)
    let second = collection("two", 0x221144)
    var legacy = ShellPalette.paper
    legacy.id = "Legacy"
    var oldLibrary = original
    oldLibrary.imported = [legacy]
    oldLibrary.catalog = first
    try workspace.publish(oldLibrary)
    // Existing v2 libraries have no favorite or origin keys.
    let old = Workspace()
    precondition(!old.loadFailed && old.themeLibrary.installed == [legacy] && old.themeLibrary.origins.isEmpty)
    let ocean = first.entries["Ocean"]!.palette
    try workspace.install(ocean, from: first.source)
    try workspace.favorite(ocean.id)
    try workspace.applyTheme(ocean.id, to: workspace.profiles[0])
    wait("profile palette") { shell.paneStyle?.palette == ocean }
    let profile = shell.paneStyle!.profile
    let count = try workspace.configure(second, replacing: first.source, refresh: true)
    wait("refreshed palette") { shell.paneStyle?.palette == second.entries["Ocean"]!.palette }
    precondition(count == 1 && shell.paneStyle?.profile == profile && workspace.themes.contains(legacy))
    precondition(runtime.view === shell && runtime.link.hasControl && original.shells[id]?.terminalRecord?.secret == token)
    let reopened = Workspace()
    precondition(reopened.themeLibrary == workspace.themeLibrary && reopened.favorites == ["Ocean"])
    precondition(reopened.themeLibrary.origins["Ocean"]?.path == folder + "/Ocean.itermcolors")
    precondition(reopened.themeLibrary.origins["Legacy"] == nil)
    func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    func click(_ window: NSWindow, _ identifier: String) {
        func marker() -> NSView? { views(window.contentView!).first { $0.identifier?.rawValue == identifier } }
        wait(identifier) { marker() != nil }
        let target = marker()!
        target.scrollToVisible(target.bounds)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
        }
    }
    try workspace.applyTheme(legacy.id, to: workspace.profiles[0])
    workspace.showSettings(Providers(), page: .themes)
    let panel = workspace.settingsWindow!
    for accept in [false, true] {
        click(panel, "link-theme")
        wait("link preview") { panel.attachedSheet != nil }
        precondition(workspace.themes.contains(legacy))
        click(panel.attachedSheet!, accept ? "confirm-theme-link" : "cancel-theme-link")
        wait("dismiss link preview") { panel.attachedSheet == nil }
        precondition((workspace.themeLibrary.origins["Legacy"] != nil) == accept)
    }
    let linked = second.entries["Legacy"]!.palette
    wait("link applied to running pane") { shell.paneStyle?.palette == linked }
    precondition(Workspace().themeLibrary.origins["Legacy"]?.path == folder + "/Legacy.itermcolors")
    func checkPicker(_ window: NSWindow) {
        click(window, "browse-terminal-themes")
        wait("editor theme browser") { window.attachedSheet != nil }
        let sheet = window.attachedSheet!
        click(sheet, "cancel-terminal-theme")
        precondition(!views(sheet.contentView!).contains { $0.identifier?.rawValue == "theme-repository" })
        wait("dismiss editor theme browser") { window.attachedSheet == nil }
    }
    workspace.settingsPage = .profiles
    checkPicker(panel)
    let before = workspace.saved
    let source = before.profiles[1]
    workspace.showSettings(Providers(), page: .profiles, profile: source.id)
    wait("selected profile") { workspace.profileToEdit == nil }
    click(panel, "duplicate-profile")
    wait("duplicate profile") { workspace.profiles.count == before.profiles.count + 1 }
    var duplicate = workspace.profiles.last!
    precondition(duplicate.id != source.id && duplicate.name == source.name + " copy")
    duplicate.id = source.id
    duplicate.name = source.name
    precondition(duplicate == source)
    click(panel, "new-profile")
    wait("new profile") { workspace.profiles.count == before.profiles.count + 2 }
    precondition(workspace.profiles.last?.theme == ShellPalette.midnight.id)
    precondition(Workspace().profiles == workspace.profiles)
    try workspace.publish(before)
    print("PASS profile selection, duplicate, creation and persistence")
    panel.performClose(nil)
    workspace.editTerminal(workspace.saved.shells[id]!)
    checkPicker(workspace.editorWindow!)
    workspace.editorWindow?.performClose(nil)
    wait("dismiss editor") { workspace.editorWindow == nil }
    print("PASS explicit theme link preview, cancel, confirm and independent editor pickers")
    try workspace.configure(nil, replacing: second.source)
    precondition(workspace.catalog == nil && workspace.favorites.contains(ocean.id) && workspace.themes.contains(linked))
    try workspace.publish(original)
    wait("restore palette") { shell.paneStyle?.palette == .midnight }
    print("PASS legacy palette protection, offline origins and favorites, live refresh with the same shell")
}

@MainActor func sshStart(home: String, wait: (String, () -> Bool) -> Void) throws {
    let workspace = Workspace(file: URL(fileURLWithPath: home).appendingPathComponent("ssh/workspace.json"))
    let host = try SSHHost("demo.invalid")
    let shell = Shell(blocksOverride: true, remote: host, folder: "~", executable: "", integration: false, notifications: false)
    try workspace.saveShell(shell, original: nil)
    workspace.saved.shelf = true
    func status() -> NHTerminalShelfStatus {
        let runtime = workspace.runtimes[shell.id]!
        let saved = workspace.saved.shells[shell.id]!
        return RuntimeStatus(shell: saved, runtime: runtime, running: workspace.hasSessions(workspace.saved.layout),
            start: { workspace.startInBackground(saved) }).status
    }
    try workspace.forget(host)
    guard case .shell("SSH unavailable") = status() else { fatalError("Forgotten host can start") }
    workspace.startInBackground(workspace.saved.shells[shell.id]!)
    precondition(workspace.runtimes[shell.id]?.task == nil)
    try workspace.remember(host)
    let runtime = workspace.runtimes[shell.id]!
    runtime.link.daemonURL = URL(fileURLWithPath: "Tests/ssh_prompt.py")
    guard case .start(false, let start) = status() else { fatalError("Missing Start for SSH") }
    start()
    let task = runtime.task
    start()
    precondition(task != nil && runtime.task == task)
    wait("SSH prompt") { runtime.link.hasControl && runtime.link.readiness == .authentication }
    wait("masked session summary") { workspace.sessions.values[shell.id]?.sensitive == true }
    precondition(!runtime.link.commandHistoryEnabled)
    guard case .shell("Possible sign-in") = status() else { fatalError("Missing SSH login prompt status") }
    let identity = shell.terminalRecord!.secret
    start()
    precondition(workspace.saved.shelf == true && runtime.view?.window == nil)
    try workspace.open(.init("terminal", shell.id))
    let window = NSWindow(contentRect: NSRect(x: 50, y: 50, width: 800, height: 500),
        styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: WorkspaceView(workspace: workspace).environmentObject(Providers()))
    window.orderFront(nil)
    wait("mounted SSH prompt") { runtime.view?.window === window }
    precondition(runtime.link.screenText.contains("Password:") && shell.terminalRecord?.secret == identity)
    workspace.saved.shelf = true
    window.close()
    window.contentView = nil
    wait("hidden SSH prompt") { runtime.view?.window == nil }
    runtime.view!.send(txt: "\r")
    wait("SSH failed") { workspace.runtimes[shell.id] !== runtime && shell.terminalRecord == nil }
    precondition(workspace.issue?.contains("SSH ended") == true)
    guard case .start = status() else { fatalError("Missing retry after SSH exit") }
    print("PASS SSH Start, unavailable host, duplicate prevention, simulated login prompt, Open and retry")
}

@MainActor func stopAndDelete(home: String, wait: (String, () -> Bool) -> Void) throws {
    let source = URL(fileURLWithPath: home).appendingPathComponent("stop/workspace.json")
    let workspace = Workspace(file: source)
    let providers = Providers()
    let other = Shell(name: "Leave running", folder: home, executable: "/bin/bash")
    try workspace.saveShell(other, original: nil)
    workspace.saved.shelf = true
    workspace.startInBackground(other)
    wait("unrelated shell") { workspace.runtimes[other.id]?.link.hasControl == true }
    let identity = other.terminalRecord!.secret

    let shell = Shell(name: "Stop together", folder: home, executable: "/bin/bash")
    let resource = NHDrawerResourceID("terminal", shell.id)
    let group = try workspace.drawer!.createTab(title: "Work")
    try workspace.finishEditing(shell, original: nil, existing: false, group: group)
    let pin = try workspace.drawer!.createTab(title: shell.title, destination: .resource(resource), placement: .pinned)
    workspace.detach(providers)
    wait("detached terminal") { workspace.runtimes[shell.id]?.link.hasControl == true }
    let stale = try workspace.terminalRequest(.delete, for: shell)
    workspace.split(beside: shell.id, right: true)
    let child = workspace.saved.layout.focus
    wait("detached split") { workspace.runtimes[child]?.link.hasControl == true }
    do {
        try finishTerminal(workspace, stale)
        preconditionFailure("Stopped a new pane outside the original confirmation")
    } catch { precondition(workspace.quitTargets.count == 3) }
    workspace.toggleMaximize(child)
    let stop = try workspace.terminalRequest(.stop, for: shell)
    precondition(stop.sessions.count == 2)
    try finishTerminal(workspace, stop)
    precondition(stop.sessions.allSatisfy { $0.shell.terminalRecord == nil })
    precondition(workspace.windows.isEmpty && workspace.maximized.isEmpty)
    precondition(workspace.saved.shells[shell.id] == shell && workspace.saved.layout.tree == .pane(shell.id))
    precondition(workspace.drawer!.state.tabs.contains { $0.id == pin })
    precondition(workspace.drawer!.state.tabs.first { $0.id == group }?.members == [resource])
    precondition(other.terminalRecord?.secret == identity && workspace.quitTargets == [other])
    print("PASS Stop Terminal covers maximized and hidden panes, preserves groups, pins and unrelated shells")

    try workspace.detach(resource, providers: providers)
    wait("reopen stopped terminal") { workspace.runtimes[shell.id]?.link.hasControl == true }
    workspace.split(beside: shell.id, right: false)
    let split = workspace.saved.layout.focus
    wait("reopened split") { workspace.runtimes[split]?.link.hasControl == true }
    workspace.terminalWindow!.performClose(nil)
    for id in [shell.id, split, other.id] { workspace.replace(id) }
    let restored = Workspace(file: source)
    let deletion = try restored.terminalRequest(.delete, for: shell)
    precondition(deletion.sessions.count == 2)
    let socket = URL(fileURLWithPath: restored.saved.paneShell(split)!.terminalRecord!.socket)
    let offline = socket.appendingPathExtension("offline")
    let fm = FileManager.default
    try fm.moveItem(at: socket, to: offline)
    defer { if fm.fileExists(atPath: offline.path) { try? fm.moveItem(at: offline, to: socket) } }
    do {
        try finishTerminal(restored, deletion)
        preconditionFailure("Deleted a terminal with an unreachable pane")
    } catch {
        precondition(error.localizedDescription.contains(String(split.uuidString.prefix(6))))
        precondition(deletion.sessions.allSatisfy { $0.shell.terminalRecord == $0.record })
        precondition(restored.saved.shells[shell.id] == shell && restored.endingTerminals.isEmpty)
    }
    try fm.moveItem(at: offline, to: socket)
    try finishTerminal(restored, restored.terminalRequest(.delete, for: shell))
    precondition(deletion.sessions.allSatisfy { $0.shell.terminalRecord == nil })
    precondition(restored.saved.shells[shell.id] == nil && restored.runtimes[split] == nil)
    precondition(other.terminalRecord?.secret == identity && restored.quitTargets == [other])
    let reopened = Workspace(file: source)
    precondition(reopened.saved.shells == [other.id: other])
    precondition(!reopened.drawer!.state.tabs.contains { $0.id == pin || $0.members.contains(resource) })
    try finishTerminal(reopened, reopened.terminalRequest(.delete, for: other))
    precondition(other.terminalRecord == nil && reopened.saved.shells.isEmpty)
    print("PASS Delete Terminal checks unopened panes, blocks on an unreachable pane and removes group links and pins")
}

@MainActor func paneLifecycle(home: String, wait: (String, () -> Bool) -> Void) throws {
    let source = URL(fileURLWithPath: home).appendingPathComponent("panes/workspace.json")
    let providers = Providers()
    let original = Workspace(file: source)
    let shell = Shell(name: "Development", folder: home, executable: "/bin/bash")
    let resource = NHDrawerResourceID("terminal", shell.id)
    try original.saveShell(shell, original: nil)
    original.detach(providers)
    let first = original.runtimes[shell.id]!.link
    wait("root pane") { first.hasControl && first.promptReady }
    let identity = shell.terminalRecord!.secret
    first.view!.send(txt: "mkdir -p child; cd child\r")
    wait("changed directory") { first.promptReady && first.activity.directory?.hasSuffix("/child") == true }
    original.split(beside: shell.id, right: true)
    let other = original.saved.layout.focus
    let second = original.runtimes[other]!.link
    wait("second pane in current directory") {
        second.hasControl && second.promptReady && second.activity.directory?.hasSuffix("/child") == true
    }
    let sibling = original.saved.paneShell(other)!
    var edited = original.saved
    edited.shells[shell.id]?.startupCommand = "echo only-on-root"
    precondition(edited.paneShell(other)?.startupCommand == nil)
    precondition(edited.paneShell(shell.id)?.startupCommand == "echo only-on-root")
    let siblingIdentity = sibling.terminalRecord!.secret
    if case .split(let divider, _, _, _, _) = original.saved.layout.tree {
        original.saved.layout.tree.divide(divider, fraction: 0.37)
    }
    let arrangement = original.saved.layout
    original.terminalWindow!.performClose(nil)
    precondition(original.saved.shelf == true && first.hasControl && second.hasControl)
    original.replace(shell.id)
    original.replace(other)
    // Include a third leaf that ended while the app was away.
    original.split(beside: other, right: false)
    let ended = original.saved.layout.focus
    let restored = Workspace(file: source)
    precondition(restored.saved.layout == arrangement && restored.quitTargets.count == 2)
    precondition(restored.runtimes[ended] == nil)
    try restored.detach(resource, providers: providers)
    let root = restored.runtimes[shell.id]!.link
    let survivor = restored.runtimes[other]!.link
    wait("reattach both") { root.hasControl && survivor.hasControl }
    precondition(shell.terminalRecord?.secret == identity && sibling.terminalRecord?.secret == siblingIdentity)
    root.view!.send(txt: "read -r pending\r")
    wait("active command") { !root.promptReady }
    restored.closePane(shell.id)
    precondition(restored.confirm?.shell.id == shell.id && root.hasControl && survivor.hasControl)
    restored.confirm = nil
    root.view!.send(txt: "done\r")
    wait("after cancelling close") { root.promptReady }
    root.view!.send(txt: "exit\r")
    wait("first exit") { restored.saved.layout.tree == .pane(other) && shell.terminalRecord == nil }
    precondition(restored.saved.layout.resource == resource && survivor.hasControl && restored.saved.layout.focus == other)
    precondition(restored.resources == [resource] && restored.saved.shells == [shell.id: shell])
    restored.terminalWindow!.performClose(nil)
    try restored.detach(resource, providers: providers)
    wait("reopen survivor") { survivor.view?.window === restored.terminalWindow }
    precondition(sibling.terminalRecord?.secret == siblingIdentity && shell.terminalRecord == nil)
    survivor.view!.send(txt: "exit\r")
    wait("last exit dismisses window") { restored.windows.isEmpty && sibling.terminalRecord == nil }
    precondition(restored.saved.shelf == true && restored.saved.layout.tree == .pane(shell.id))
    precondition(restored.saved.layout.panes == nil && restored.quitTargets.isEmpty)
    let fresh = Workspace(file: source)
    try fresh.detach(resource, providers: providers)
    let reopened = fresh.runtimes[shell.id]!.link
    wait("one fresh shell") { reopened.hasControl && reopened.promptReady }
    precondition(fresh.quitTargets.count == 1 && shell.terminalRecord?.secret != identity && sibling.terminalRecord == nil)
    reopened.view!.send(txt: "exit\r")
    wait("fresh exit") { fresh.windows.isEmpty && shell.terminalRecord == nil }
    print("PASS reattach, directory inheritance, root exit, surviving pane, final exit and single fresh reopen")
}

@MainActor func quitWithIdlePreview(home: String) throws {
    let workspace = Workspace(file: URL(fileURLWithPath: home).appendingPathComponent("workspace.json"))
    let shells = ["Previewed", "Controlled", "Unopened"].map {
        Shell(name: $0, folder: home, executable: "/bin/bash")
    }
    for shell in shells {
        try workspace.saveShell(shell, original: nil, navigate: false)
        workspace.saved.shelf = true
        workspace.startInBackground(shell)
    }
    func wait(_ label: String, _ ready: () -> Bool) {
        let deadline = Date().addingTimeInterval(15)
        while !ready() {
            precondition(Date() < deadline, label)
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }
    wait("background shell control") { shells.allSatisfy { workspace.runtimes[$0.id]?.link.hasControl == true } }
    workspace.replace(shells[2].id)
    let requests = shells.map { workspace.confirmation(.close, for: $0.id)! }

    // Mirror LivePanePreview's blocking socket read. Keep it subscribed until the daemon exits.
    let preview = try TerminalClient(requests[0].record!, preview: true)
    defer { preview.cancel() }
    let subscribed = DispatchSemaphore(value: 0)
    Task.detached {
        guard (try? preview.receive()) != nil else { return }
        subscribed.signal()
        while (try? preview.receive()) != nil {}
    }
    wait("preview subscription") { subscribed.wait(timeout: .now()) == .success }
    var answer: Bool?
    let reply = CaronteDelegate().resolve(.alertSecondButtonReturn, workspace: workspace, requests: requests,
        recover: { fatalError("Preview shutdown failed: \($0.details)") }) { answer = $0 }
    precondition(reply == .terminateLater)
    wait("quit with idle preview") { answer != nil }
    precondition(answer == true && shells.allSatisfy { $0.terminalRecord == nil })
    print("PASS End Sessions stops all three shells with an idle preview occupying the cooperative worker")
}

@MainActor func quitAfterRelaunch(home: String, wait: (String, () -> Bool) -> Void) throws {
    let root = URL(fileURLWithPath: home).appendingPathComponent("quit/workspace.json")
    let original = Workspace(file: root)
    let delegate = CaronteDelegate()
    let closed = Shell(name: "Closed", folder: home, executable: "/bin/bash")
    try original.saveShell(closed, original: nil, navigate: false)
    original.saved.shelf = true
    let stale = TerminalRecord(id: closed.id, title: closed.title, folder: home, executable: closed.executable)
    let recordFile = closed.recordDirectory.appendingPathComponent(closed.id.uuidString)
    try JSONEncoder().encode(stale).write(to: recordFile, options: .withoutOverwriting)
    precondition(closed.sessionRecord == nil && original.quitTargets.isEmpty)
    // A pre-lock daemon may still listen. Closing it leaves a refused socket and a stale record.
    let listener = try TerminalWire.endpoint(stale.socket, listen: true)
    defer { unlink(stale.socket) }
    precondition(closed.sessionRecord == stale)
    Darwin.close(listener)
    try Data().write(to: URL(fileURLWithPath: stale.socket + ".lock"), options: .withoutOverwriting)
    defer { unlink(stale.socket + ".lock") }
    precondition(closed.sessionRecord == nil && closed.terminalRecord == stale && original.quitTargets.isEmpty)
    delegate.workspace = original
    precondition(!delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp))
    precondition(delegate.applicationShouldTerminate(NSApp) == .terminateNow)
    print("PASS already closed sessions with missing or refused sockets quit silently")

    let exiting = Shell(name: "Exits during confirmation", folder: home, executable: "/bin/bash")
    try original.saveShell(exiting, original: nil, navigate: false)
    original.saved.shelf = true
    original.startInBackground(exiting)
    wait("launch exiting shell") { original.runtimes[exiting.id]!.link.hasControl }
    let shells = ["Reachable", "Temporarily offline"].map { Shell(name: $0, folder: home, executable: "/bin/bash") }
    for shell in shells {
        try original.saveShell(shell, original: nil, navigate: false)
        original.saved.shelf = true
        original.startInBackground(shell)
    }
    wait("launch disposable sessions") { shells.allSatisfy { original.runtimes[$0.id]!.link.hasControl } }
    for shell in shells { original.replace(shell.id) }

    let restored = Workspace(file: root)
    let requests = restored.quitTargets.map { restored.confirmation(.close, for: $0.id)! }
    precondition(Set(requests.map { $0.shell.id }) == Set((shells + [exiting]).map(\.id)))
    precondition(requests.allSatisfy { $0.record != nil && restored.runtimes[$0.shell.id]?.task == nil })
    original.execute(original.confirmation(.close, for: exiting.id)!)
    wait("shell exited while confirming") { exiting.terminalRecord == nil }
    restored.execute(requests.first { $0.shell.id == exiting.id }!)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    precondition(restored.issue == nil && exiting.terminalRecord == nil)
    let live = requests.filter { $0.shell.id != exiting.id }
    // Simulate an unreachable listener without terminating either disposable daemon.
    let socket = URL(fileURLWithPath: shells[1].terminalRecord!.socket)
    let offline = socket.appendingPathExtension("offline")
    let fm = FileManager.default
    try fm.moveItem(at: socket, to: offline)
    defer { if fm.fileExists(atPath: offline.path) { try? fm.moveItem(at: offline, to: socket) } }
    precondition(shells[1].sessionRecord != nil && restored.quitTargets.count == 2)
    for choice in [CaronteDelegate.Recovery.cancel, .keepRunning, .retry] {
        var answer: Bool?
        var failures = 0
        let result = delegate.resolve(.alertSecondButtonReturn, workspace: restored, requests: requests,
            recover: { failure in
                failures += 1
                precondition(failures == 1 && !failure.beganStopping && failure.details.count == 1)
                precondition(failure.details[0].contains("Temporarily offline"))
                precondition(live.allSatisfy { $0.shell.terminalRecord == $0.record })
                if choice == .retry { try! fm.moveItem(at: offline, to: socket) }
                return choice
            }) { answer = $0 }
        precondition(result == .terminateLater)
        wait("relaunch quit reply") { answer != nil }
        precondition(failures == 1 && answer == (choice != .cancel))
        precondition(requests.allSatisfy { restored.runtimes[$0.shell.id]?.task == nil })
        if choice != .retry { precondition(live.allSatisfy { $0.shell.terminalRecord == $0.record }) }
    }
    precondition(closed.terminalRecord == stale && exiting.terminalRecord == nil)
    print("PASS a session that exits during confirmation is skipped without blocking remaining shells")
    precondition(shells.allSatisfy { $0.terminalRecord == nil } && restored.quitTargets.isEmpty)
    precondition(Workspace(file: root).saved.shells == restored.saved.shells)
    let damaged = shells[0].recordDirectory.appendingPathComponent(shells[0].id.uuidString)
    try Data("invalid".utf8).write(to: damaged, options: .withoutOverwriting)
    precondition(restored.quitTargets == [shells[0]] && shells[0].terminalRecord == nil)
    print("PASS unopened sessions after relaunch, unreachable preflight, Cancel, Keep Running & Quit and Retry")
}

@MainActor func libraryTests(root: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let source = root.appendingPathComponent("workspace.json")
    var legacy = SavedWorkspace()
    let child = legacy.layout.focus
    let second = Shell(
        name: "Server",
        remote: try SSHHost("fixture"),
        folder: "/srv", executable: "", bookmark: Data([0, 1, 2]))
    legacy.shells[second.id] = second
    legacy.layout.tree = .split(UUID(), true, 0.37, .pane(second.id), .pane(child))
    legacy.layout.focus = child
    legacy.layout.set(TerminalPaneState(terminal: child, profile: legacy.profiles[1].id, zoom: -2), for: child)
    var imported = ShellPalette.midnight
    imported.id = "Imported"
    legacy.imported = [imported]
    let bytes = try JSONEncoder().encode(legacy)
    try bytes.write(to: source)
    let ref = NHDrawerResourceID("terminal", second.id)
    let oldLayout = NHDrawerResourceID("layout", legacy.layout.id)
    let oldPane = NHDrawerResourceID("terminal", child)
    let groups = root.appendingPathComponent("groups.json")
    let a = NHDrawerTabID.group(UUID())
    let b = NHDrawerTabID.group(UUID())
    _ = try NHDrawerFileStore(url: groups).save([
        NHDrawerTab(a, title: "Build", placement: .free, color: .purple, members: [oldPane, oldLayout, ref]),
        NHDrawerTab(.resource(oldLayout), title: "Window", placement: .pinned),
        NHDrawerTab(b, title: "Servers", placement: .free, members: [oldPane]),
        NHDrawerTab(.resource(oldPane), title: "Pane", placement: .pinned)
    ], expecting: nil)
    let oldGroups = try Data(contentsOf: groups)
    let firstLoad = Workspace(file: source)
    precondition(!firstLoad.loadFailed && firstLoad.saved.layout.id == legacy.layout.id)
    precondition(firstLoad.saved.layout.tree == .pane(second.id) && firstLoad.saved.shelf == true)
    precondition(firstLoad.saved.shells == [second.id: second] && firstLoad.saved.imported == legacy.imported)
    precondition(firstLoad.saved.profiles == legacy.profiles && firstLoad.runtimes.count == 1)
    let drawer = firstLoad.drawer!
    precondition(drawer.state.tabs.map(\.id) == [.fixed("terminals"), a, .resource(ref), b])
    precondition(drawer.state.tabs[1].color == .purple && drawer.state.tabs[2].placement == .pinned)
    let backup = try Data(contentsOf: groups.appendingPathExtension("pre-v2"))
    precondition(backup == oldGroups)

    // Simulate an interrupted v1 upgrade with already rewritten groups.
    let v1 = root.appendingPathComponent("version1")
    try fm.createDirectory(at: v1, withIntermediateDirectories: true)
    let v1File = v1.appendingPathComponent("library.json")
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TerminalLibrary(legacy))) as! [String: Any]
    json["version"] = 1
    let v1Bytes = try JSONSerialization.data(withJSONObject: json)
    try v1Bytes.write(to: v1File)
    try fm.copyItem(at: groups, to: v1.appendingPathComponent("groups.json"))
    var store = LibraryStore(legacy: v1.appendingPathComponent("workspace.json"))
    let live = try store.load(createInitialShell: false)
    precondition(live.layout.tree == legacy.layout.tree && live.layout.focus == child)
    precondition(live.layout.state(child).terminal == second.id && live.layout.state(child).zoom == -2)
    precondition(live.paneShell(child) == legacy.shells[child] && live.shells == [second.id: second])
    let againLive = try store.load(createInitialShell: false)
    let copy = try Data(contentsOf: v1File.appendingPathExtension("pre-v2"))
    precondition(againLive.layout == live.layout && copy == v1Bytes)
    print("PASS legacy and v1 migration, backups, pinned alias deduplication and retry")
    let owner = firstLoad.runtimes[second.id]
    for group in [a, b] {
        try drawer.linkResource(ref, to: group)
        try drawer.linkResource(ref, to: group)
        drawer.selectTab(group)
        try firstLoad.open(ref)
        precondition(firstLoad.runtimes[second.id] === owner && drawer.state.selectedTab.members == [ref])
    }
    let catalog = ThemeCatalog(
        source: ThemeSource(repository: "https://themes.invalid/sample", folder: "", revision: "1"),
        entries: [imported.id: .init(path: "Imported.itermcolors", palette: imported)], skipped: 0)
    var candidate = firstLoad.saved
    candidate.catalog = catalog
    try firstLoad.publish(candidate)
    candidate.catalog = ThemeCatalog(source: catalog.source, entries: [:], skipped: 0)
    do {
        try firstLoad.publish(candidate)
        preconditionFailure("An empty catalog replaced the offline collection")
    } catch { precondition(firstLoad.saved.catalog == catalog) }
    let again = Workspace(file: source)
    precondition(again.saved.catalog == catalog)
    print("PASS offline theme collection survives invalid replacement and relaunch")
    precondition(again.saved.layout == firstLoad.saved.layout && again.saved.layouts.count == 1)
    precondition(again.drawer?.state.tabs.count == 4)
    let unchanged = try Data(contentsOf: source)
    precondition(unchanged == bytes)
    let newShell = Shell(name: "Dev", folder: root.path)
    try again.finishEditing(newShell, original: nil, existing: false, group: a)
    let another = Shell(name: "Another", folder: root.path, startupCommand: "echo different")
    precondition(again.matchingShell(another) == newShell)
    let stable = again.runtimes[newShell.id]
    again.drawer!.selectTab(b)
    try again.finishEditing(newShell, original: nil, existing: true, group: a)
    try again.finishEditing(newShell, original: nil, existing: false, group: a)
    let key = NHDrawerResourceID("terminal", newShell.id)
    precondition(again.drawer!.state.tabs.first { $0.id == a }!.members == [ref, key])
    precondition(again.drawer!.state.tabs.first { $0.id == b }!.members == [ref])
    var changed = newShell
    changed.name = "Updated"
    try again.finishEditing(changed, original: newShell, existing: false, group: nil)
    do {
        var stale = newShell
        stale.name = "Stale"
        try again.saveShell(stale, original: newShell)
        preconditionFailure("Stale editor overwrote saved changes")
    } catch { precondition(again.saved.shells[newShell.id] == changed) }
    precondition(again.runtimes[newShell.id] === stable)
    precondition(Workspace(file: source).saved.shells[newShell.id] == changed)
    try again.saveShell(newShell, original: changed)
    print("PASS duplicate with a different startup command, original group, retry, stale edit and relaunch")
    do {
        try firstLoad.saveShell(Shell(), original: nil)
        preconditionFailure("Stale library write succeeded")
    } catch { precondition(firstLoad.saved.layouts.count == 1) }
    let host = second.remote!
    precondition(second.remoteHost == nil && second.directSSH?.destination == "fixture")
    let originalHost = RemoteHost(
        id: "osa1-" + String(repeating: "a", count: 32), destination: "old",
        account: "sample", platform: "macOS", version: "1.8.0", providers: [])
    let decoded = try JSONDecoder().decode(SSHHost.self, from: JSONEncoder().encode(originalHost))
    precondition(decoded.id == originalHost.id && decoded.destination == originalHost.destination)
    print("PASS legacy host identity maps to direct SSH only")
    try again.forget(host)
    precondition(
        again.saved.availableHosts.isEmpty && again.saved.shells[second.id]?.unavailableHost == host.destination)
    try again.remember(host)
    precondition(again.saved.shells[second.id] == second && again.saved.availableHosts == [host])
    let shelf = Drawer(workspace: again, service: again.drawer!)
    for query in ["fixture", "/srv", "Servers", "Server"] {
        again.drawer!.search(query)
        precondition(shelf.results.contains(ref))
    }
    precondition(shelf.results.first == ref)
    again.drawer!.search("")
    try finishTerminal(again, again.terminalRequest(.delete, for: newShell))
    precondition(again.saved.layouts.count == 1 && again.saved.shells[newShell.id] == nil)
    if let path = ProcessInfo.processInfo.environment["CARONTE_CAPTURE_DIR"] {
        try capture(workspace: again, path: path)
    }
    let library = root.appendingPathComponent("library.json")
    try Data("damaged".utf8).write(to: library)
    let failed = Workspace(file: source)
    let afterFailure = try Data(contentsOf: library)
    precondition(failed.loadFailed && failed.runtimes.isEmpty && afterFailure == Data("damaged".utf8))
    let empty = Workspace(file: root.appendingPathComponent("empty/workspace.json"))
    precondition(empty.saved.shells.isEmpty && empty.runtimes.isEmpty && !empty.loadFailed)
    let invalid = root.appendingPathComponent("invalid/workspace.json")
    try fm.createDirectory(at: invalid.deletingLastPathComponent(), withIntermediateDirectories: true)
    legacy.layout.tree = .split(UUID(), false, 1.5, .pane(child), .pane(second.id))
    try JSONEncoder().encode(legacy).write(to: invalid)
    precondition(Workspace(file: invalid).loadFailed)
    precondition(
        !fm.fileExists(atPath: invalid.deletingLastPathComponent().appendingPathComponent("library.json").path))
    print("PASS migration, profiles, bookmarks, groups, one runtime, stale writes, damaged and empty libraries")
}

@MainActor func capture(workspace: Workspace, path: String) throws {
    let providers = Providers()
    let directory = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    func render<V: View>(_ view: V, _ name: String, width: CGFloat = 990, height: CGFloat = 630) throws {
        let content = NSHostingView(rootView: view.environmentObject(providers))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = content
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        window.setContentSize(CGSize(width: width, height: height))
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        content.displayIfNeeded()
        guard let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        content.cacheDisplay(in: content.bounds, to: image)
        if name.hasPrefix("setup-") {
            func sample(_ view: NSView) -> TerminalView? {
                if let terminal = view as? TerminalView { return terminal }
                return view.subviews.lazy.compactMap(sample).first
            }
            guard let terminal = sample(content) else { throw CocoaError(.fileReadUnknown) }
            let transcript = String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self)
            precondition(transcript.contains("swift build"), "Missing sample transcript")
            // SwiftTerm's transparent backing layer needs its own drawing pass.
            let rect = terminal.convert(terminal.bounds, to: content)
            let context = NSGraphicsContext(bitmapImageRep: image)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.cgContext.saveGState()
            context.cgContext.translateBy(
                x: rect.minX, y: content.isFlipped ? content.bounds.height - rect.maxY : rect.minY)
            context.cgContext.clip(to: terminal.visibleRect)
            terminal.nativeBackgroundColor.setFill()
            terminal.bounds.fill()
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            terminal.draw(terminal.bounds)
            context.cgContext.endTransparencyLayer()
            for child in terminal.subviews where !child.isHidden && child.frame == terminal.caretFrame {
                context.cgContext.translateBy(x: child.frame.minX, y: child.frame.minY)
                child.layer?.draw(in: context.cgContext)
            }
            context.cgContext.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }
    let comparison = Workspace(
        file: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("comparison/workspace.json"))
    for name in ["Development", "Monitoring", "Research"].reversed() {
        try comparison.saveShell(Shell(name: name, folder: "/Projects/" + name, executable: "/bin/bash"), original: nil)
    }
    comparison.saved.shelf = true
    UserDefaults.standard.set("Graphite", forKey: "theme")
    UserDefaults.standard.set("Dark", forKey: "appearance")
    UserDefaults.standard.set("Dark", forKey: "surfaceTreatment")
    for size in NHDragBarStyle.allCases {
        UserDefaults.standard.set(size.rawValue, forKey: "dragBarStyle")
        for layout in NHDrawerPresentation.allCases {
            UserDefaults.standard.set(layout.rawValue, forKey: "drawerPresentation")
            let side = layout == .left || layout == .right
            try render(
                Drawer(workspace: comparison, service: comparison.drawer!).environment(\.colorScheme, .dark),
                "drawer-" + size.rawValue + "-" + layout.rawValue, width: side ? 620 : 1040, height: side ? 880 : 620)
        }
        UserDefaults.standard.set("Center", forKey: "drawerPresentation")
        try render(
            TerminalEditor(workspace: workspace, initial: Shell(name: "Development", folder: "~/Projects")),
            "setup-" + size.rawValue)
        try render(Drawer(workspace: workspace, service: workspace.drawer!), "groups-" + size.rawValue)
        workspace.settingsPage = .appearance
        try render(SettingsContent {}.environmentObject(workspace), "settings-" + size.rawValue, width: 940)
    }
    for page in SettingsTab.allCases.flatMap(\.pages) {
        workspace.settingsPage = page
        try render(SettingsContent {}.environmentObject(workspace), "settings-" + page.rawValue, width: 940)
    }
    workspace.settingsPage = .appearance
    for theme in NHTheme.allCases {
        UserDefaults.standard.set(theme.rawValue, forKey: "theme")
        UserDefaults.standard.set("Light", forKey: "appearance")
        try render(SettingsContent {}.environmentObject(workspace), "light-" + theme.rawValue, width: 660, height: 470)
    }
}

if CommandLine.arguments.contains("--focus-only") {
    // A real AppKit event loop lets LaunchServices finish foreground activation.
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                do {
                    try run()
                    print("PASS foreground fixture complete")
                    exit(0)
                } catch {
                    fatalError("Workspace suite failed: \(error)")
                }
            }
        }
        app.run()
    }
} else {
    try MainActor.assumeIsolated { try run() }
}
