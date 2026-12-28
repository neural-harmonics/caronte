import AppKit
@testable import CaronteApp

@MainActor private func buttons(in view: NSView) -> [NSButton] {
    if let button = view as? NSButton { return [button] }
    return view.subviews.flatMap { buttons(in: $0) }
}

@MainActor private func install() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let root = Bundle.main.bundleURL.deletingLastPathComponent()
    precondition(Shell().recordDirectory.deletingLastPathComponent() == root)
    let workspace = Workspace()
    precondition(!workspace.loadFailed)
    let updates = SoftwareUpdates.shared
    updates.start(in: workspace)
    precondition(!updates.enabled && updates.canCheck && updates.localFeed == Bundle.main.infoDictionary?["SUFeedURL"] as? String)
    updates.check()
    precondition(updates.enabled)

    // Only operate on Sparkle's own windows in the disposable app. The action
    // selectors are independent of the runner's language and button labels.
    let actions = ["installUpdate:", "installAndRestart:"]
    var next = 0
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
        MainActor.assumeIsolated {
            let controls = app.windows.filter(\.isVisible).compactMap(\.contentView).flatMap { buttons(in: $0) }
            guard let button = controls.first(where: {
                $0.isEnabled && $0.action.map(NSStringFromSelector) == actions[next]
            }) else { return }
            print("Sparkle", actions[next])
            next += 1
            if next == actions.count { timer.invalidate() }
            button.performClick(nil)
        }
    }
    withExtendedLifetime(workspace) { app.run() }
}

@MainActor private func verifyRelaunch(identifier: String, path: String) {
    let expected = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let deadline = Date().addingTimeInterval(30)
    while Date() < deadline {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        if let app = apps.first(where: { $0.bundleURL?.resolvingSymlinksInPath() == expected && $0.isFinishedLaunching }) {
            precondition(app.terminate(), "Could not quit the relaunched test copy")
            while !app.isTerminated && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
            precondition(app.isTerminated, "The test copy did not quit")
            return
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    fatalError("Sparkle did not relaunch the test copy")
}

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    if arguments.count == 3 {
        verifyRelaunch(identifier: arguments[1], path: arguments[2])
    } else {
        install()
    }
}
