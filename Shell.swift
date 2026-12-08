import AppKit
import Carbon
import ServiceManagement
import SwiftUI

// SwiftUI and the AppKit field editor share the panel's Tab order.
final class PanelKey {
    let code: UInt16
    let backwards: Bool
    var handled = false
    init(_ event: NSEvent) {
        code = event.keyCode
        backwards = event.modifierFlags.contains(.shift)
    }
    static let notification = Notification.Name("GeworfenheitPanelKey")
}

private final class GlancePanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == UInt16(kVK_Escape),
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            onDismiss?()
            return
        }
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true,
           [kVK_Tab, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Return, kVK_Space].contains(Int(event.keyCode)),
           event.keyCode == UInt16(kVK_Tab) || (!event.modifierFlags.contains(.shift) && !(firstResponder is NSTextView)) {
            let key = PanelKey(event)
            NotificationCenter.default.post(name: PanelKey.notification, object: key)
            if key.handled { return }
        }
        super.sendEvent(event)
    }
}

@main
@MainActor
final class GeworfenheitApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let panel = GlancePanel(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    private var statusItem: NSStatusItem!
    private let shortcutStatus = NSMenuItem()
    private let loginItem = NSMenuItem()
    private var shortcut: EventHotKeyRef?
    private var shortcutHandler: EventHandlerRef?

    static func main() {
        let application = NSApplication.shared
        let delegate = GeworfenheitApp()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configurePanel()
        configureMenu()
        registerShortcut()
        if !UserDefaults.standard.bool(forKey: "didIntroducePanel") {
            UserDefaults.standard.set(true, forKey: "didIntroducePanel")
            if shortcut == nil { showShortcutSetup() } else { show() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    private func configurePanel() {
        panel.title = "Geworfenheit"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.delegate = self
        panel.onDismiss = { [weak self] in self?.hide() }

        let material = NSVisualEffectView(frame: panel.contentRect(forFrameRect: panel.frame))
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 20
        material.layer?.cornerCurve = .continuous
        material.layer?.masksToBounds = true
        let host = NSHostingView(rootView: DashboardView(onDismiss: { [weak self] in self?.hide() }))
        host.frame = material.bounds
        host.autoresizingMask = [.width, .height]
        material.addSubview(host)
        panel.contentView = material
        material.layoutSubtreeIfNeeded()
    }

    private func configureMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "scope",
                                           accessibilityDescription: "Geworfenheit")
        statusItem.button?.toolTip = "Geworfenheit"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Open Geworfenheit", action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(shortcutStatus)
        menu.addItem(withTitle: "Set Up ⌘ Space…", action: #selector(showShortcutSetup), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Retry Shortcut", action: #selector(retryShortcut), keyEquivalent: "").target = self
        menu.addItem(.separator())
        loginItem.target = self
        loginItem.action = #selector(toggleLogin)
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Quit Geworfenheit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        // An accessory app has no main-menu nib. Supply standard field-editor shortcuts.
        let editMenu = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"),
                                     ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
                                     ("Select All", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let mainMenu = NSMenu()
        let edit = mainMenu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        edit.submenu = editMenu
        NSApp.mainMenu = mainMenu
    }

    @objc private func registerShortcut() {
        if let shortcut { UnregisterEventHotKey(shortcut); self.shortcut = nil }
        var symbolic: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&symbolic) == noErr,
           let keys = symbolic?.takeRetainedValue() as? [[String: Any]],
           keys.contains(where: {
               $0["kHISymbolicHotKeyCode"] as? Int == kVK_Space &&
               $0["kHISymbolicHotKeyModifiers"] as? Int == cmdKey &&
               $0["kHISymbolicHotKeyEnabled"] as? Bool == true
           }) {
            shortcutStatus.title = "⌘ Space is assigned in System Settings"
            return
        }
        if shortcutHandler == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                          eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil,
                                        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == 0x47575246, id.id == 1 else { return OSStatus(eventNotHandledErr) }
                MainActor.assumeIsolated {
                    Unmanaged<GeworfenheitApp>.fromOpaque(context).takeUnretainedValue().togglePanel()
                }
                return noErr
            }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &shortcutHandler)
            guard result == noErr else {
                shortcutStatus.title = "Shortcut unavailable (\(result))"
                return
            }
        }
        let result = RegisterEventHotKey(UInt32(kVK_Space), UInt32(cmdKey),
                                         EventHotKeyID(signature: 0x47575246, id: 1),
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &shortcut)
        shortcutStatus.title = result == noErr ? "⌘ Space is ready" : "⌘ Space is unavailable (\(result))"
    }

    private func togglePanel() {
        if panel.isVisible { hide() } else { show() }
    }

    @objc private func retryShortcut() {
        registerShortcut()
        if shortcut == nil { showShortcutSetup() } else { show() }
    }

    @objc private func show() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let space = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: (space.midX - size.width / 2).rounded(),
                                     y: (space.minY + (space.height - size.height) * 0.61).rounded()))
        panel.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: Notification.Name("GeworfenheitWillOpen"), object: nil)
        if let query = panel.contentView?.viewWithTag(9231) { panel.makeFirstResponder(query) }
    }

    private func hide() {
        // The nonactivating panel temporarily takes keyboard focus only. Ordering it out
        // returns that focus through WindowServer, including other apps' full-screen Spaces.
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        NotificationCenter.default.post(name: Notification.Name("GeworfenheitDidHide"), object: nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if panel.attachedSheet == nil && panel.isVisible { hide() }
    }

    @objc private func showShortcutSetup() {
        let alert = NSAlert()
        alert.messageText = "Use ⌘ Space for Geworfenheit"
        alert.informativeText = "In System Settings → Keyboard → Keyboard Shortcuts → Spotlight, turn off “Show Spotlight search.” If another launcher uses ⌘ Space, release it there too. Then click the crosshair in your menu bar and choose Retry Shortcut."
        alert.addButton(withTitle: "Open Keyboard Settings")
        alert.addButton(withTitle: "Try the Panel First")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            if !NSWorkspace.shared.open(url) { show() }
        } else {
            show()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let status = SMAppService.mainApp.status
        loginItem.title = status == .requiresApproval ? "Approve in Login Items…" : "Open at Login"
        loginItem.state = status == .enabled ? .on : .off
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.informativeText += "\nMove Geworfenheit to Applications before enabling Open at Login."
            NSApp.activate()
            alert.runModal()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let shortcut { UnregisterEventHotKey(shortcut) }
        if let shortcutHandler { RemoveEventHandler(shortcutHandler) }
    }
}
