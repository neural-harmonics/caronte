import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import ScreenCaptureKit
import SwiftUI
import TerminalKit
@testable import CaronteApp

// The capture fixture only captures its own windows. It never feeds text into
// the emulator or substitutes a transcript for a shell's tracked results.
@available(macOS 14.4, *)
@MainActor final class ProductCapture {
    let docs = ProcessInfo.processInfo.environment["CARONTE_DOCS"] != nil
    let home: URL
    let output: URL
    let workspace: Workspace
    let providers = Providers()
    let shell: Shell
    let resource: NHDrawerResourceID
    var images: [(String, NSImage)] = []
    var started: [UUID] = []
    var log: [String] = []
    var details: [String: Int] = [:]

    init() throws {
        home = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
        guard home.lastPathComponent.hasPrefix("swiftterm-check."),
            home.deletingLastPathComponent().lastPathComponent == "tmp",
            Shell().recordDirectory.resolvingSymlinksInPath().path.hasPrefix(home.path + "/"),
            let path = ProcessInfo.processInfo.environment["CARONTE_CAPTURES"]
        else { throw RemoteFailure("Use sh Tests/workspace.sh website in a disposable home.") }
        output = URL(fileURLWithPath: path)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        app.appearance = NSAppearance(named: .darkAqua)
        let defaults = UserDefaults.standard
        for (key, value) in ["theme": "Graphite", "dragBarStyle": "Mini", "appearance": "Dark",
            "drawerPresentation": "Center", "surfaceTreatment": "Dark"] { defaults.set(value, forKey: key) }
        defaults.set(SessionCloseChoice.keep.rawValue, forKey:SessionCloseChoice.key)
        defaults.set(76, forKey: "drawerRowHeight")
        defaults.set(true, forKey: "terminalPreviews")
        workspace = Workspace()
        shell = Shell(color: .mint, name: "Checks", folder: home.appendingPathComponent("Checks").path,
                      executable: "/bin/bash", integration: true, notifications: false)
        resource = .init("terminal", shell.id)
    }

    func record(_ line: String) {
        print(line)
        log.append(line)
    }

    func wait(_ label: String, timeout: TimeInterval = 15, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { throw RemoteFailure("Timed out waiting for \(label)") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    func window<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: view.environmentObject(providers).environmentObject(workspace))
        content.sizingOptions = []
        window.contentView = content
        window.center()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    func capture(_ name: String, _ window: NSWindow, panes: [ShellConnection] = [], detail: Bool = false) async throws {
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        try await wait("Metal in \(name)") {
            panes.allSatisfy { $0.view?.window === window && $0.view?.isUsingMetalRenderer == true }
        }
        for pane in panes { pane.view?.drawMetalFrameNow() }
        try await Task.sleep(for: .milliseconds(450))
        let content = try await SCShareableContent.currentProcess
        guard let target = content.windows.first(where: { $0.windowID == window.windowNumber }) else {
            throw RemoteFailure("No visible capture window for \(name). Check screen capture access.")
        }
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let config = SCStreamConfiguration()
        config.width = Int(target.frame.width * window.backingScaleFactor)
        config.height = Int(target.frame.height * window.backingScaleFactor)
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.captureResolution = .best
        let frame = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let bitmap = NSBitmapImageRep(cgImage: frame)
        for pane in panes {
            guard let view = pane.view, !pane.screenText.contains(NSUserName()) else {
                throw RemoteFailure("Missing or private pane in \(name)")
            }
            let rect = view.convert(view.bounds, to: nil)
            let scale = window.backingScaleFactor
            let x = Int(rect.minX * scale), y = Int((window.frame.height - rect.maxY) * scale)
            let width = Int(rect.width * scale), height = Int(rect.height * scale)
            if detail {
                if name == "command-blocks" {
                    // The history now overlays the shell. Keep the header and
                    // its output in the website's animated detail crop.
                    func history(_ view: NSView) -> NSView? {
                        if view.identifier?.rawValue == "command-history" { return view }
                        return view.subviews.lazy.compactMap(history).first
                    }
                    guard let surface = history(window.contentView!) else {
                        throw RemoteFailure("Command history missing from capture")
                    }
                    let top = surface.convert(surface.bounds, to: nil).maxY
                    details[name] = Int((window.frame.height - top) * scale)
                } else {
                    details[name] = y + height
                }
            }
            let background = bitmap.colorAt(x: x + width / 2, y: y + height / 2)
            let hasText = stride(from: x + 2, to: x + width - 2, by: 5).contains { column in
                stride(from: y + 2, to: y + height - 2, by: 5).contains { row in
                    bitmap.colorAt(x: column, y: row) != background
                }
            }
            guard hasText else { throw RemoteFailure("Blank pane in \(name) at \(rect)") }
        }
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
        images.append((name, NSImage(cgImage: frame, size: target.frame.size)))
        record("Captured \(name) \(frame.width)×\(frame.height) \(panes.map(\.renderer))")
    }

    func run(_ command: String, in link: ShellConnection) async throws {
        let previous = link.recent.last?.id
        link.view?.send(txt: command + "\r")
        try await wait(command) {
            link.promptReady && link.recent.last?.id != previous && link.recent.last?.command == command
        }
        guard link.recent.last?.code == 0 else { throw RemoteFailure("Failed: \(command)") }
        record("Ran \(command)")
    }

    func start(_ entry: Shell) async throws -> ShellConnection {
        started.append(entry.id)
        workspace.startInBackground(entry)
        let link = workspace.runtimes[entry.id]!.link
        try await wait(entry.title) { link.hasControl && link.promptReady }
        return link
    }

    func show() async throws {
        let drawer = workspace.drawer!
        let host = try SSHHost("localhost")
        try workspace.remember(host)
        let entries = [
            shell,
            Shell(color: .blue, name: "SSH", remote: host, folder: "~", executable: "", integration: false),
            Shell(color: .orange, name: "Files", folder: home.appendingPathComponent("Files").path),
            Shell(color: .purple, name: "Logs", folder: home.appendingPathComponent("Logs").path)
        ]
        for entry in entries.reversed() { try workspace.saveShell(entry, original: nil, navigate: false) }
        for (name, color) in [("Local", NHDrawerColor.mint), ("Remote", .blue)] {
            let group = try drawer.createTab(title: name)
            try drawer.setTabColor(group, color)
            for entry in entries where (entry.remote == nil) == (name == "Local") {
                try drawer.linkResource(.init("terminal", entry.id), to: group)
            }
        }
        drawer.selectTab(.fixed("terminals"))
        workspace.saved.shelf = true
        let shelf = window(Drawer(workspace: workspace, service: drawer), width: 970, height: 560)
        let main = try await start(shell)
        try await run("sh check.sh", in: main)
        let filePreview = try await start(entries[2])
        try await run("wc -l *", in: filePreview)
        let logPreview = try await start(entries[3])
        try await run("tail checks.log", in: logPreview)
        shelf.setContentSize(NSSize(width: 1070, height: 535))
        shelf.center()
        try await capture("drawer", shelf)
        drawer.search("ssh")
        try await capture("ssh-start", shelf)
        drawer.search("")
        try workspace.open(resource)
        try await wait("embedded pane") { main.view?.window === shelf }
        workspace.detach(providers)
        let terminal = workspace.terminalWindow!
        terminal.setContentSize(NSSize(width: 1080, height: 570))
        terminal.center()
        try await wait("detached pane") { main.view?.window === terminal }
        try await run("clear", in: main)
        try await run("git diff --cached --stat", in: main)
        try await run("git status --short", in: main)
        let profiles = workspace.saved.profiles
        workspace.split(beside: shell.id, right: true, profile: profiles[1].id)
        let monitorID = workspace.saved.layout.focus
        let monitor = workspace.runtimes[monitorID]!.link
        try await wait("monitor pane") { monitor.promptReady && monitor.hasControl }
        monitor.view?.send(txt: "cd ~/Logs\r")
        try await wait("log directory") { monitor.activity.directory?.hasSuffix("/Logs") == true && monitor.promptReady }
        monitor.view?.send(txt: "tail -f checks.log\r")
        record("Ran tail -f checks.log")
        try await wait("live log") { monitor.screenText.contains("status.csv") }
        workspace.split(beside: monitorID, right: false, profile: profiles[0].id)
        let filesID = workspace.saved.layout.focus
        let files = workspace.runtimes[filesID]!.link
        try await wait("files pane") { files.promptReady && files.hasControl }
        files.view?.send(txt: "cd ~/Files\r")
        try await wait("files directory") { files.activity.directory?.hasSuffix("/Files") == true && files.promptReady }
        try await run("ls -1", in: files)
        try await run("wc -l *", in: files)
        workspace.focusPane(shell.id)
        try await run("sh check.sh", in: main)
        try await run("git diff --cached --check", in: main)
        try await wait("current log") { monitor.screenText.components(separatedBy: "tasks.txt").count >= 3 }
        let panes = [main, monitor, files]
        try await capture("workspace", terminal, panes: panes)
        try workspace.dock(resource)
        try await capture("docked", shelf, panes: panes)
        workspace.detach(providers)
        let detached = workspace.terminalWindow!
        detached.setContentSize(terminal.frame.size)
        detached.center()
        try await capture("detached", detached, panes: panes)
        if docs {
            UserDefaults.standard.removeObject(forKey:SessionCloseChoice.key)
            detached.performClose(nil)
            try await wait("first close sheet") { detached.attachedSheet != nil }
            let sheet = detached.attachedSheet!
            try await Task.sleep(for:.milliseconds(450))
            try captureContent(sheet,name:"session-close")
            detached.endSheet(sheet,returnCode:.alertSecondButtonReturn)
            try await wait("cancel close") { detached.attachedSheet == nil }
            UserDefaults.standard.set(SessionCloseChoice.keep.rawValue,forKey:SessionCloseChoice.key)
        }
        detached.performClose(nil)
        try await wait("closed terminal") { workspace.terminalWindow == nil }
        try await capture("running", shelf)
        if docs {
            func click(_ identifier: String) async throws {
                func find(_ view: NSView) -> NSView? {
                    if view.identifier?.rawValue == identifier { return view }
                    return view.subviews.lazy.compactMap { find($0) }.first
                }
                try await wait(identifier) { find(shelf.contentView!) != nil }
                let view = find(shelf.contentView!)!
                let point = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    shelf.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: shelf.windowNumber,
                        context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
                }
            }
            try await click("session-pane-disclosure")
            try await capture("session-panes", shelf)
            try await click("session-focus-" + monitorID.uuidString)
            try await wait("focused surviving log pane") {
                workspace.saved.layout.focus == monitorID && monitor.view?.window === shelf &&
                shelf.firstResponder === monitor.view && panes.allSatisfy { $0.hasControl }
            }
            workspace.focusPane(shell.id)
        } else {
            try workspace.open(resource)
        }
        try await capture("reopened", shelf, panes: panes)
        guard !monitor.promptReady, monitor.screenText.contains("tasks.txt") else {
            throw RemoteFailure("The live log did not survive window close")
        }

        workspace.toggleMaximize(shell.id)
        shelf.setContentSize(NSSize(width: 840, height: 480))
        for profile in profiles {
            workspace.updatePane(shell.id) { $0.profile = profile.id }
            try await capture(profile.theme.lowercased(), shelf, panes: [main])
        }
        workspace.updatePane(shell.id) { $0.profile = nil }
        workspace.toggleMaximize(shell.id)
        workspace.detach(providers)
        let detail = workspace.terminalWindow!
        workspace.toggleMaximize(shell.id)
        try await wait("detail window") { main.view?.window === detail }
        // Start the example with just the real commands run below, without
        // importing the earlier setup commands from the other captures.
        main.recent.removeAll()
        workspace.saved.shells[shell.id]?.blocksOverride = true
        try await wait("inline command history") { main.commandHistoryEnabled }
        detail.setContentSize(NSSize(width: 800, height: 450))
        detail.center()
        try await run("git status --short", in: main)
        try await run("git diff --cached --stat", in: main)
        try await run("wc -l ../Files/*", in: main)
        try await run("sh check.sh", in: main)
        guard let result = main.recent.last, result.elapsed != nil,
              result.output.contains("3 checks passed") else { throw RemoteFailure("Missing tracked output") }
        try await capture("command-blocks", detail, panes: [main], detail: true)
        workspace.saved.shells[shell.id]?.blocksOverride = false
        detail.setContentSize(NSSize(width: 820, height: 600))
        main.agentHeight = 335
        main.showAgent = true
        main.agent.provider = "Codex"
        main.agent.request = "Which files have changed on this branch?"
        try await capture("agent", detail, panes: [main])
        main.agent.run(main, path: URL(fileURLWithPath: "Tests/provider.py").path)
        try await wait("approval request") { main.agent.proposal != nil }
        try await capture("agent-approval", detail, panes: [main], detail: true)
        main.agent.stop()
        detail.performClose(nil)
        shelf.orderOut(nil)

        var destinations = [(SettingsPage.profiles, "profiles"), (SettingsPage.themes, "color-themes")]
        if docs { destinations.append((.sessions, "sessions")) }
        for (page, name) in destinations {
            workspace.settingsPage = page
            let settings = window(SettingsContent {}, width: 940, height: 575)
            try await capture(name, settings)
            settings.close()
        }
        let quick = window(SSHSheet().fixedSize(), width: 440, height: 229)
        try await capture("ssh-connect", quick)
        quick.close()
        if docs {
            workspace.toggleMaximize(shell.id)
            try await guides()
            try workspace.open(resource)
            shelf.makeKeyAndOrderFront(nil)
            try await wait("pane menu") { main.view?.window === shelf }
            try captureMenu()
        }
        shelf.close()
    }

    // NSMenu tracks synchronously in a nested run loop. Read its native view
    // before dismissing it, with a backing for the separate glass layer.
    func captureContent(_ popup: NSWindow, name: String) throws {
        guard let content = popup.contentView,
              let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileReadUnknown) }
        content.cacheDisplay(in: content.bounds, to: bitmap)
        context.cgContext.setBlendMode(.destinationOver)
        context.cgContext.setFillColor(NSColor(white: 0.16, alpha: 1).cgColor)
        context.cgContext.fill(content.bounds)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: output.appendingPathComponent(name + ".png"))
        images.append((name, NSImage(data: data)!))
        record("Captured \(name)")
    }

    func captureMenu() throws {
        guard let view = workspace.runtimes[shell.id]?.view, let menu = view.paneMenu?(view) else { throw CocoaError(.fileReadUnknown) }
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        var menuCapture: Result<Void, Error>?
        let recordMenu: @MainActor @Sendable () -> Void = {
            defer { menu.cancelTracking() }
            // The glass backdrop also has a window. Capture only the menu's content.
            let candidates = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible }
            if let popup = candidates.min(by: {
                abs($0.frame.width - menu.size.width) < abs($1.frame.width - menu.size.width)
            }) {
                menuCapture = Result { try self.captureContent(popup, name: "pane-menu") }
            }
        }
        let timer = Timer(timeInterval: 0.35, repeats: false) { _ in MainActor.assumeIsolated { recordMenu() } }
        RunLoop.main.add(timer, forMode: .common)
        menu.popUp(positioning: nil, at: NSPoint(x: 200, y: 160), in: view)
        timer.invalidate()
        guard let menuCapture else { throw RemoteFailure("Unable to capture the pane menu") }
        try menuCapture.get()
    }

    func guides() async throws {
        let editor = window(TerminalEditor(workspace: workspace,
            initial: Shell(name: "Checks", folder: "~/Checks", executable: "/bin/zsh")), width: 1080, height: 850)
        try await capture("new-terminal", editor)
        editor.close()
        workspace.settingsPage = .hosts
        let hosts = window(SettingsContent {}, width: 940, height: 470)
        try await capture("ssh-hosts", hosts)
        hosts.close()
        let defaults = UserDefaults.standard
        defaults.set("Light", forKey: "appearance")
        NSApp.appearance = NSAppearance(named: .aqua)
        for (page, name, width) in [(SettingsPage.appearance, "appearance-light", CGFloat(940)), (.themes, "themes-compact", 660)] {
            workspace.settingsPage = page
            let settings = window(SettingsContent {}, width: width, height: 470)
            try await capture(name, settings)
            settings.close()
        }
        defaults.set("Dark", forKey: "appearance")
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let example = ProcessInfo.processInfo.environment["CARONTE_THEME_EXAMPLE"] == "1"
        if example {
            let url = "https://github.com/mbadolato/iTerm2-Color-Schemes"
            let catalog = try await ThemeCollection.connect(url).catalog("schemes")
            try workspace.configure(catalog, replacing: nil)
        }
        workspace.showSettings(providers, page: .themes)
        let panel = workspace.settingsWindow!
        func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
        func click(_ window: NSWindow, _ identifier: String) async throws {
            try await wait(identifier) { views(window.contentView!).contains { $0.identifier?.rawValue == identifier } }
            let target = views(window.contentView!).first { $0.identifier?.rawValue == identifier }!
            let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        try await click(panel, "theme-repository")
        try await wait("repository sheet") { panel.attachedSheet != nil }
        let sheet = panel.attachedSheet!
        if example {
            try await click(sheet, "connect-theme-repository")
            try await wait("folder picker", timeout: 90) {
                views(sheet.contentView!).contains { $0.identifier?.rawValue == "choose-theme-folder" }
            }
        }
        try await Task.sleep(for: .milliseconds(400))
        try captureContent(sheet, name: "theme-repository")
        try await click(sheet, "cancel-theme-repository")
        try await wait("dismissal") { panel.attachedSheet == nil }
        panel.performClose(nil)
    }


    func finish() async throws {
        do {
            try await show()
        } catch {
            try await stop()
            throw error
        }
        try await stop()
        try contactSheet()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(details).write(to: output.appendingPathComponent("details.json"))
        try log.joined(separator: "\n").write(to: output.appendingPathComponent("capture.log"), atomically: true, encoding: .utf8)
    }

    func stop() async throws {
        for id in started {
            guard let entry = workspace.saved.shells[id], !workspace.sessionTargets(in: id).isEmpty else { continue }
            try await workspace.endTerminal(workspace.terminalRequest(.stop, for: entry))
        }
        guard workspace.quitTargets.isEmpty else { throw RemoteFailure("Demo sessions still running") }
    }

    func contactSheet() throws {
        let columns = 3
        let size = NSSize(width: 360, height: 240)
        let rows = (images.count + columns - 1) / columns
        let sheet = NSImage(size: NSSize(width: size.width * CGFloat(columns), height: size.height * CGFloat(rows)))
        sheet.lockFocus()
        NSColor.black.setFill()
        NSRect(origin: .zero, size: sheet.size).fill()
        for (index, item) in images.enumerated() {
            let x = CGFloat(index % columns) * size.width
            let y = CGFloat(rows - 1 - index / columns) * size.height
            let scale = min((size.width - 24) / item.1.size.width, (size.height - 42) / item.1.size.height)
            let width = item.1.size.width * scale
            let height = item.1.size.height * scale
            item.1.draw(in: NSRect(x: x + (size.width - width) / 2, y: y + 32 + (size.height - 42 - height) / 2,
                                   width: width, height: height))
            item.0.draw(at: NSPoint(x: x + 12, y: y + 7), withAttributes: [.foregroundColor: NSColor.white])
        }
        sheet.unlockFocus()
        guard let tiff = sheet.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output.appendingPathComponent("contact-sheet.png"))
    }
}

setbuf(stdout, nil)
// Keep AppKit events flowing while NSMenu runs its own tracking loop.
Task { @MainActor in
    do {
        guard #available(macOS 14.4, *) else { throw RemoteFailure("Capture requires macOS 14.4 or later") }
        try await ProductCapture().finish()
        exit(0)
    } catch {
        print("Capture failed:", error)
        exit(1)
    }
}
RunLoop.main.run()
