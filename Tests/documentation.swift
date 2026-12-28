import NHDrawer
import NHTerminalUI
import NHUI
import NHWindows
import SwiftTerm
import SwiftUI
import TerminalKit
@testable import CaronteApp

// Run with sh Tests/workspace.sh docs. Only use the harness's disposable home.
@MainActor func run() throws {
    setbuf(stdout, nil)
    let home = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
    let fm = FileManager.default
    precondition(home.lastPathComponent.hasPrefix("swiftterm-check.") && home.deletingLastPathComponent().lastPathComponent == "tmp" &&
        Shell().recordDirectory.resolvingSymlinksInPath().path.hasPrefix(home.path + "/"))
    let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CARONTE_DOCS"]!)
    try fm.createDirectory(at: output, withIntermediateDirectories: true)
    let project = home.appendingPathComponent("Beacon")
    try fm.createDirectory(at: project, withIntermediateDirectories: true)
    try "PS1='beacon $ '".write(to: home.appendingPathComponent(".bashrc"), atomically: true, encoding: .utf8)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    app.appearance = NSAppearance(named: .darkAqua)
    let defaults = UserDefaults.standard
    for (key, value) in ["theme": "Graphite", "dragBarStyle": "Mini", "appearance": "Dark",
        "drawerPresentation": "Center", "surfaceTreatment": "Dark"] { defaults.set(value, forKey: key) }
    defaults.set(52, forKey: "drawerRowHeight")
    defaults.set(true, forKey: "terminalPreviews")
    let providers = Providers()
    let workspace = Workspace()
    let drawer = workspace.drawer!
    func pump(_ seconds: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func wait(_ condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(12)
        while !condition() {
            guard Date() < deadline else { throw RemoteFailure("Timed out waiting for demo content") }
            pump(0.05)
        }
    }
    func host<V: View>(_ view: V, _ width: CGFloat, _ height: CGFloat, light: Bool = false) -> NSWindow {
        let size = CGSize(width: width, height: height)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        let content = NSHostingView(rootView: view.environmentObject(providers).environmentObject(workspace)
            .environment(\.colorScheme, light ? .light : .dark))
        content.sizingOptions = []
        window.contentView = content
        window.center()
        window.orderFront(nil)
        pump()
        window.setContentSize(size)
        return window
    }
    func capture(_ window: NSWindow, _ name: String, settle: Bool = true, top: CGFloat? = nil) throws {
        if settle { pump(0.5) }
        guard let content = window.contentView else { throw CocoaError(.fileReadUnknown) }
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        func grids(_ view: NSView) -> [TerminalView] {
            if let terminal = view as? TerminalView { return [terminal] }
            return view.subviews.flatMap(grids)
        }
        let terminals = grids(content)
        for terminal in terminals {
            try terminal.setUseMetal(false)
            let text = String(decoding: terminal.getTerminal().getBufferAsData(), as: UTF8.self)
            precondition(!text.contains(home.path) && !text.contains(NSUserName() + "@"))
        }
        var region = content.bounds
        if let top {
            if !content.isFlipped { region.origin.y = region.maxY - top }
            region.size.height = top
        }
        guard let bitmap = content.bitmapImageRepForCachingDisplay(in: region) else {
            throw CocoaError(.fileWriteUnknown)
        }
        content.cacheDisplay(in: region, to: bitmap)
        // SwiftTerm's transparent backing layer requires a separate native drawing pass.
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        if name == "pane-menu" {
            // The system draws the menu material in a separate window. Supply a
            // solid backing so the light menu labels also work on a white page.
            context.cgContext.setBlendMode(.destinationOver)
            context.cgContext.setFillColor(NSColor(white: 0.16, alpha: 1).cgColor)
            context.cgContext.fill(region)
        }
        for terminal in terminals where !terminal.isHiddenOrHasHiddenAncestor {
            let rect = terminal.convert(terminal.bounds, to: content)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.cgContext.saveGState()
            context.cgContext.translateBy(x: rect.minX, y: content.isFlipped ? content.bounds.height - rect.maxY : rect.minY)
            context.cgContext.scaleBy(x: rect.width / terminal.bounds.width, y: rect.height / terminal.bounds.height)
            context.cgContext.clip(to: terminal.visibleRect)
            terminal.nativeBackgroundColor.setFill()
            terminal.bounds.fill()
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            terminal.draw(terminal.bounds)
            context.cgContext.endTransparencyLayer()
            context.cgContext.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: output.appendingPathComponent(name + ".png"))
        print("Captured", name)
    }

    let staging = try SSHHost("staging.example.com")
    let logs = try SSHHost("logs.example.com")
    let build = Shell(color: .mint, name: "Beacon", folder: project.path, executable: "/bin/bash")
    let shells = [
        build, Shell(color: .blue, name: "Staging", remote: staging, folder: "~", executable: ""),
        Shell(color: .orange, name: "Release checks", folder: "/Projects/Beacon/tools"),
        Shell(color: .purple, name: "Service logs", remote: logs, folder: "/srv/beacon", executable: "")
    ]
    for shell in shells.reversed() { try workspace.saveShell(shell, original: nil, navigate: false) }
    let group = try drawer.createTab(title: "Beacon")
    for shell in shells { try drawer.linkResource(.init("terminal", shell.id), to: group) }
    try drawer.setTabColor(group, .mint)
    try drawer.createTab(title: "Infrastructure")
    try drawer.createTab(title: "Experiments")
    drawer.selectTab(group)
    workspace.saved.shelf = true
    func showSettings(_ page: SettingsPage, _ name: String, _ height: CGFloat, light: Bool = false) throws {
        defaults.set(light ? "Light" : "Dark", forKey: "appearance")
        workspace.settingsPage = page
        let window = host(SettingsContent {}, 940, height, light: light)
        try capture(window, name)
        window.close()
    }
    try showSettings(.appearance, "appearance-light", 470, light: true)
    try showSettings(.hosts, "ssh-hosts", 470)
    try showSettings(.profiles, "profiles", 535)
    if ProcessInfo.processInfo.environment["CARONTE_THEME_EXAMPLE"] == "1" {
        // Only this opt-in capture reads the public example repository.
        let url = "https://github.com/mbadolato/iTerm2-Color-Schemes"
        var result: Result<ThemeCatalog, Error>?
        Task {
            do { result = .success(try await ThemeCollection.connect(url).catalog("schemes")) }
            catch { result = .failure(error) }
        }
        while result == nil { pump(0.05) }
        let catalog = try result!.get()
        print("Fetched", catalog.entries.count, "themes")
        try workspace.configure(catalog, replacing: nil)
        for name in ["Dracula", "Nord", "Solarized Dark"] {
            guard let theme = catalog.entries[name]?.palette else { continue }
            try workspace.install(theme, from: catalog.source)
            try workspace.favorite(name)
        }
        try showSettings(.themes, "color-themes", 640)
        defaults.set("Light", forKey: "appearance")
        let compact = host(SettingsContent {}, 660, 470, light: true)
        try capture(compact, "themes-compact")
        compact.close()
        defaults.set("Dark", forKey: "appearance")
        workspace.showSettings(providers, page: .themes)
        let panel = workspace.settingsWindow!
        func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
        func click(_ window: NSWindow, _ identifier: String) throws {
            try wait { views(window.contentView!).contains { $0.identifier?.rawValue == identifier } }
            let target = views(window.contentView!).first { $0.identifier?.rawValue == identifier }!
            let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            }
            pump()
        }
        try click(panel, "theme-repository")
        try wait { panel.attachedSheet != nil }
        let sheet = panel.attachedSheet!
        try click(sheet, "connect-theme-repository")
        let deadline = Date().addingTimeInterval(90)
        while !views(sheet.contentView!).contains(where: { $0.identifier?.rawValue == "choose-theme-folder" }) {
            guard Date() < deadline else { throw RemoteFailure("Theme folder picker unavailable") }
            pump(0.05)
        }
        try capture(sheet, "theme-repository")
        try click(sheet, "cancel-theme-repository")
        try wait { panel.attachedSheet == nil }
        precondition(workspace.catalog == catalog)
        panel.performClose(nil)
        workspace.settingsPage = .appearance
    }
    let editor = host(TerminalEditor(workspace: workspace,
        initial: Shell(name: "Beacon", folder: "~/Projects/Beacon", executable: "/bin/zsh")), 1080, 850)
    try capture(editor, "new-terminal")
    editor.close()

    defer { if !workspace.quitTargets.isEmpty { try? awaitStop(workspace, shell: build) } }
    workspace.startInBackground(build)
    let main = workspace.runtimes[build.id]!
    try wait { main.link.promptReady && main.link.hasControl }
    main.view!.send(txt: "printf 'Beacon API    ready\\nQueue         ready\\nCache         ready\\n'\r")
    try wait { main.link.promptReady && !main.link.recent.isEmpty }
    let stopped = host(Drawer(workspace: workspace, service: drawer), 990, 432)
    try capture(stopped, "drawer")
    stopped.close()
    stopped.contentView = nil
    drawer.search("staging")
    let shelf = host(Drawer(workspace: workspace, service: drawer), 990, 432)
    try capture(shelf, "ssh-start", top: 198)
    shelf.close()
    shelf.contentView = nil
    drawer.search("")
    try workspace.open(.init("terminal", build.id))
    workspace.detach(providers)
    let window = workspace.terminalWindow!
    func resize(_ w: CGFloat, _ h: CGFloat) {
        window.setContentSize(NSSize(width: w, height: h))
        window.center()
        pump()
    }
    resize(890, 538)
    try wait { main.view?.window === window }
    let prompt = "\u{1b}[1;36mbeacon\u{1b}[0m \u{1b}[35mmain\u{1b}[0m  \u{1b}[32m❯\u{1b}[0m "
    // Example transcripts go to the emulator only, never to a shell or remote host.
    func display(_ runtime: PaneRuntime, _ directory: String, _ text: String) {
        runtime.link.activity.directory = directory
        runtime.view!.feed(text: "\u{1b}[2J\u{1b}[H" + text.replacingOccurrences(of: "\n", with: "\r\n") + "\u{1b}[0m")
    }
    let code = "\u{1b}[34m", green = "\u{1b}[32m", muted = "\u{1b}[90m", gold = "\u{1b}[33m", reset = "\u{1b}[0m"
    let path = "~/Projects/Beacon"
    let git = """
    \(prompt)git status --short --branch
    \(code)## main...origin/main\(reset)
     \(gold)M\(reset) Sources/Beacon/Router.swift
     \(gold)M\(reset) Tests/BeaconTests/RouterTests.swift

    \(prompt)git diff --stat
     Sources/Beacon/Router.swift            |  8 \(green)++++++\(reset)--
     Tests/BeaconTests/RouterTests.swift    | 12 \(green)++++++++++++\(reset)
     2 files changed, 18 insertions(+), 2 deletions(-)
    """
    let tests = """
    \(prompt)swift test --filter RouterTests
    \(muted)Building for debugging...\(reset)
    \(code)[4/4]\(reset) Linking BeaconPackageTests
    Build complete! (1.48s)

    \(code)◇\(reset) Suite RouterTests started.
    \(green)✔\(reset) Test healthCheck() passed.
    \(green)✔\(reset) Test acceptsEvent() passed.
    \(green)✔\(reset) Test rejectsEmptyBody() passed.
    \(green)✔\(reset) Test unknownRoute() passed.
    \(green)✔\(reset) Suite RouterTests passed after 0.084 seconds.

    \(prompt)\(code)█\(reset)
    """
    display(main, path, git + "\n\n" + tests)
    try capture(window, "detached")
    resize(840, 430)
    workspace.updatePane(build.id) { $0.profile = nil }
    workspace.saved.shells[build.id]?.blocksOverride = true
    let block = ShellActivity(id: UUID(), command: "swift test --filter RouterTests",
        output: "Suite RouterTests passed.\n4 tests passed in 0.084 seconds.", elapsed: 1.62, code: 0)
    main.link.recent = [block]
    main.link.expandedBlocks = [block.id!]
    pump()
    display(main, path, tests)
    try capture(window, "command-blocks")
    workspace.saved.shells[build.id]?.blocksOverride = nil
    main.link.recent = []
    resize(900, 654)
    display(main, path, tests)
    main.link.agentHeight = 332
    main.link.showAgent = true
    main.link.agent.provider = "Codex"
    main.link.agent.request = "Which files have changed on this branch?"
    main.link.agent.run(main.link, path: URL(fileURLWithPath: "Tests/provider.py").path)
    try wait { main.link.agent.proposal != nil }
    pump()
    display(main, path, tests)
    try capture(window, "agent-approval")
    main.link.agent.stop()
    main.link.showAgent = false
    resize(1090, 555)
    workspace.split(beside: build.id, right: true, profile: workspace.saved.profiles[1].id)
    let monitor = workspace.runtimes[workspace.saved.layout.focus]!
    try wait { monitor.link.hasControl && monitor.link.promptReady }
    workspace.split(beside: workspace.saved.layout.focus, right: false, profile: workspace.saved.profiles[0].id)
    let status = workspace.runtimes[workspace.saved.layout.focus]!
    try wait { status.link.hasControl && status.link.promptReady }
    workspace.focusPane(build.id)
    pump()
    func populate() {
        display(main, path, git + "\n\n" + tests)
        display(monitor, path + "/logs", """
        \(prompt)tail -f access.log

        \(muted)10:42:08\(reset)  \(green)200\(reset)  GET   /health           2 ms
        \(muted)10:42:12\(reset)  \(green)200\(reset)  GET   /v1/events       18 ms
        \(muted)10:42:15\(reset)  \(code)201\(reset)  POST  /v1/events       24 ms
        \(muted)10:42:19\(reset)  \(green)200\(reset)  GET   /v1/events/42     6 ms
        \(muted)10:42:21\(reset)  \(green)200\(reset)  GET   /health           1 ms
        \(muted)10:42:23\(reset)  \(green)200\(reset)  GET   /v1/metrics      12 ms
        \(muted)10:42:29\(reset)  \(green)200\(reset)  GET   /v1/events        9 ms
        \(muted)10:42:31\(reset)  \(code)201\(reset)  POST  /v1/events       20 ms
        \(muted)10:42:34\(reset)  \(green)200\(reset)  GET   /v1/events/43     7 ms
        \(muted)10:42:40\(reset)  \(green)200\(reset)  GET   /health           1 ms
        """)
        display(status, path + "/tools", """
        \(prompt)curl -s localhost:8080/health | jq
        {
          \(code)"service"\(reset):  \(green)"beacon-api"\(reset),
          \(code)"status"\(reset):   \(green)"healthy"\(reset),
          \(code)"version"\(reset):  \(green)"1.8.2"\(reset),
          \(code)"workers"\(reset):  \(gold)4\(reset),
          \(code)"queue"\(reset):    \(gold)0\(reset)
        }

        \(prompt)\(code)█\(reset)
        """)
    }
    populate()
    try capture(window, "workspace")
    guard let view = main.view, let menu = view.paneMenu?(view) else { throw CocoaError(.fileReadUnknown) }
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    var menuCapture: Result<Void, Error>?
    let recordMenu: @MainActor @Sendable () -> Void = {
        defer { menu.cancelTracking() }
        // The glass backdrop also has a window. Capture only the menu's content.
        let candidates = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible }
        if let popup = candidates.min(by: {
            abs($0.frame.width - menu.size.width) < abs($1.frame.width - menu.size.width)
        }) {
            menuCapture = Result { try capture(popup, "pane-menu", settle: false) }
        }
    }
    let timer = Timer(timeInterval: 0.35, repeats: false) { _ in MainActor.assumeIsolated { recordMenu() } }
    RunLoop.main.add(timer, forMode: .common)
    menu.popUp(positioning: nil, at: NSPoint(x: 200, y: 160), in: view)
    timer.invalidate()
    guard let menuCapture else { throw RemoteFailure("Unable to capture the pane menu") }
    try menuCapture.get()
    pump()
    try workspace.dock(.init("terminal", build.id))
    let docked = host(Drawer(workspace: workspace, service: drawer), 1090, 620)
    try wait { status.view?.window === docked }
    pump()
    populate()
    try capture(docked, "docked")
    docked.close()
    try awaitStop(workspace, shell: build)
}

@MainActor func awaitStop(_ workspace: Workspace, shell: Shell) throws {
    let request = try workspace.terminalRequest(.stop, for: shell)
    var result: Result<Void, Error>?
    Task {
        do { try await workspace.endTerminal(request); result = .success(()) }
        catch { result = .failure(error) }
    }
    while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    try result!.get()
}

try MainActor.assumeIsolated { try run() }
