import Carbon
import NHUI
import SwiftUI

@MainActor final class DrawerShortcut: ObservableObject {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private let toggle: () -> Void
    private let key = "drawerShortcut"
    @Published private(set) var current: NHShortcutBinding?
    @Published var problem = ""

    init(toggle: @escaping () -> Void) {
        self.toggle = toggle
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout.size(ofValue: id), nil, &id)
                guard result == noErr, id.signature == 0x4341_524F, id.id == 1 else {
                    return OSStatus(eventNotHandledErr)
                }
                let owner = Unmanaged<DrawerShortcut>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { owner.toggle() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else {
            problem = "Could not install the shortcut handler."
            return
        }
        if let data = UserDefaults.standard.data(forKey: key),
            let saved = try? JSONDecoder().decode(NHShortcutBinding.self, from: data)
        {
            assign(saved)
        }
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }

    func assign(_ binding: NHShortcutBinding?) {
        guard handler != nil else { return }
        var next: EventHotKeyRef?
        if let binding {
            if current?.matches(binding) == true {
                problem = ""
                return
            }
            let status = RegisterEventHotKey(
                UInt32(binding.keyCode), binding.modifiers,
                EventHotKeyID(signature: 0x4341_524F, id: 1), GetApplicationEventTarget(), 0, &next)
            guard status == noErr else {
                problem = "The shortcut \(binding.display) is unavailable. Choose another shortcut."
                return
            }
        }
        if let registration { UnregisterEventHotKey(registration) }
        registration = next
        current = binding
        problem = ""
        if let binding {
            UserDefaults.standard.set(try? JSONEncoder().encode(binding), forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

struct ShortcutSection: View {
    @ObservedObject var shortcut: DrawerShortcut
    @State private var monitor: Any?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Show/Hide Drawer")
                Spacer()
                Text(shortcut.current?.display ?? "Unassigned").monospaced()
                Button(monitor == nil ? "Record shortcut…" : "Cancel") {
                    if monitor != nil {
                        stop()
                        return
                    }
                    let window = NSApp.keyWindow
                    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                        guard event.window === window else { return event }
                        if event.keyCode == kVK_Escape {
                            stop()
                            return nil
                        }
                        if let value = NHShortcutBinding(event: event) {
                            shortcut.assign(value)
                            stop()
                        } else {
                            shortcut.problem = "Use a modifier with a letter, or a function key."
                        }
                        return nil
                    }
                }
                Button("Clear") {
                    stop()
                    shortcut.assign(nil)
                }
            }
            if !shortcut.problem.isEmpty { Text(shortcut.problem).foregroundStyle(.red) }
        }.onDisappear { stop() }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
