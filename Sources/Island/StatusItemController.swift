import AppKit
import IslandCore

/// The menu-bar presence: shows at a glance that island is alive, offers a
/// manual summon (so the hotkey is never the only way in), the on/off switch for
/// the global hotkey, the settings window, the login-item toggle, and a way out.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private var popup: PopupSettings
    private let loginItem: LoginItemController
    private let onSummon: () -> Void
    private let onToggleHotkey: (Bool) -> Void
    private let onTogglePet: (Bool) -> Void
    private var petEnabled: Bool
    private let onSelectTask: (String) -> Void
    private let onOpenSettings: () -> Void
    private let onOpenUpdates: () -> Void
    private let onQuit: () -> Void

    private var hotkeyDisplay: String
    private var hotkeySourceNote: String
    private var hotkeyEnabled: Bool
    private var unreadCount = 0
    private var taskEntries: [AgentInbox.Entry] = []

    /// Last `SMAppService` failure, surfaced in the menu instead of vanishing
    /// into a log the user cannot see.
    private var lastError: String?

    /// Set when a terminal refused automation; the item opens the settings pane.
    private var automationHint: String?
    /// Set while island lacks the Accessibility grant DeepSeek and Antigravity need.
    private var accessibilityHint: String?

    /// A newer release; the item opens Settings → Updates.
    private var availableUpdate: AppVersion?

    init(
        hotkey: HotkeySpec,
        hotkeySource: HotkeySource,
        hotkeyEnabled: Bool,
        popup: PopupSettings,
        petEnabled: Bool,
        loginItem: LoginItemController,
        onSummon: @escaping () -> Void,
        onToggleHotkey: @escaping (Bool) -> Void,
        onTogglePet: @escaping (Bool) -> Void,
        onSelectTask: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void,
        onOpenUpdates: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.popup = popup
        self.loginItem = loginItem
        self.onSummon = onSummon
        self.onToggleHotkey = onToggleHotkey
        self.onTogglePet = onTogglePet
        self.petEnabled = petEnabled
        self.onSelectTask = onSelectTask
        self.onOpenSettings = onOpenSettings
        self.onOpenUpdates = onOpenUpdates
        self.onQuit = onQuit
        hotkeyDisplay = hotkey.displayString
        hotkeySourceNote = Self.note(for: hotkeySource)
        self.hotkeyEnabled = hotkeyEnabled
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        installButton()
        rebuildMenu()
    }

    /// Called after the hotkey was changed in the settings window.
    func setHotkey(_ spec: HotkeySpec, source: HotkeySource) {
        hotkeyDisplay = spec.displayString
        hotkeySourceNote = Self.note(for: source)
        installButton()
        rebuildMenu()
    }

    /// Called after the hotkey was switched on or off in the settings window.
    func setHotkeyEnabled(_ enabled: Bool) {
        hotkeyEnabled = enabled
        installButton()
        rebuildMenu()
    }

    /// Called after the pop-up was changed in the settings window.
    func setPopup(_ popup: PopupSettings) {
        self.popup = popup
        rebuildMenu()
    }

    func setPetEnabled(_ enabled: Bool) {
        petEnabled = enabled
        rebuildMenu()
    }

    /// Called when the agent monitor sees a new finished run.
    func setAutomationHint(_ hint: String?) {
        automationHint = hint
        rebuildMenu()
    }

    func setAccessibilityHint(_ hint: String?) {
        guard hint != accessibilityHint else { return }
        accessibilityHint = hint
        rebuildMenu()
    }

    func setAvailableUpdate(_ version: AppVersion?) {
        guard version != availableUpdate else { return }
        availableUpdate = version
        installButton()
        rebuildMenu()
    }

    func setUnreadCount(_ count: Int) {
        guard count != unreadCount else { return }
        unreadCount = count
        installButton()
    }

    /// The tasks the menu lists (same order as the overlay).
    func setTasks(_ entries: [AgentInbox.Entry]) {
        taskEntries = entries
        rebuildMenu()
    }

    private func installButton() {
        guard let button = statusItem.button else { return }
        button.image = IslandGlyph.menuBarImage(badged: availableUpdate != nil)
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        button.title = unreadCount > 0 ? " \(unreadCount)" : ""
        button.toolTip =
            (hotkeyEnabled
                ? "island — summon with \(hotkeyDisplay)"
                : "island — hotkey switched off")
            + (availableUpdate.map { "\nUpdate to \($0) available" } ?? "")
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        menu.addItem(
            action("Summon overlay (\(hotkeyDisplay))", #selector(summon), keyEquivalent: "")
        )
        menu.addItem(
            action(
                "Summon hotkey",
                #selector(toggleHotkey),
                keyEquivalent: "",
                isChecked: hotkeyEnabled
            )
        )
        menu.addItem(
            disabled(
                hotkeyEnabled
                    ? "hotkey \(hotkeyDisplay) · \(hotkeySourceNote)"
                    : "hotkey off — the key is free for other apps"
            )
        )
        menu.addItem(
            disabled(
                petEnabled
                    ? "the pet shows finished runs instead of the pop-up"
                    : popup.isEnabled
                        ? "pops up for \(ResolvedConfiguration.secondsText(popup.seconds))s when a run finishes"
                        : "pop-up off — the count still updates"))
        menu.addItem(
            action("Pet mode", #selector(togglePet), keyEquivalent: "", isChecked: petEnabled))
        menu.addItem(.separator())

        if !taskEntries.isEmpty {
            for entry in taskEntries {
                let item = action(
                    entry.task.title, #selector(selectTask(_:)), keyEquivalent: "")
                item.representedObject = entry.id
                item.image = entry.isRead ? nil : Self.unreadDot()
                item.toolTip = Self.toolTip(for: entry.task)
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        if let automationHint {
            let item = action(automationHint, #selector(openAutomationSettings), keyEquivalent: "")
            item.image = NSImage(
                systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            item.toolTip =
                "island could only bring the app forward, not the exact tab. Turn island on for these apps in Privacy & Security → Automation."
            menu.addItem(item)
            menu.addItem(.separator())
        }

        if let accessibilityHint {
            let item = action(
                accessibilityHint, #selector(openAccessibilitySettings), keyEquivalent: "")
            item.image = NSImage(
                systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            item.toolTip =
                "Without it island can only bring the app forward, and a session you open there yourself stays unread. Turn Island on in Privacy & Security → Accessibility."
            menu.addItem(item)
            menu.addItem(.separator())
        }

        if let availableUpdate {
            let item = action(
                "Update to \(availableUpdate) available…", #selector(openUpdates), keyEquivalent: ""
            )
            item.image = Self.unreadDot()
            menu.addItem(item)
        }
        menu.addItem(action("Settings…", #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())

        let presentation = LoginItemMenuPresentation.make(for: loginItem.status)
        menu.addItem(
            action(
                "Launch at login",
                #selector(toggleLoginItem),
                keyEquivalent: "",
                isChecked: presentation.isChecked
            )
        )
        if let hint = presentation.hint {
            menu.addItem(disabled(hint))
        }
        if let lastError {
            menu.addItem(disabled("last attempt failed: \(lastError)"))
        }
        menu.addItem(.separator())

        menu.addItem(action("Quit island", #selector(quit), keyEquivalent: "q"))

        statusItem.menu = menu
    }

    private static func unreadDot() -> NSImage {
        let size = NSSize(width: 8, height: 8)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()
        return image
    }

    private static func toolTip(for task: AgentTask) -> String {
        var pieces = [task.agent.displayName, task.title]
        if let cwd = task.cwd { pieces.append(cwd) }
        if let command = task.resumeCommand { pieces.append(command) }
        return pieces.joined(separator: "\n")
    }

    private static func note(for source: HotkeySource) -> String {
        switch source {
        case .menu: return "set in island"
        case .environment: return "from ISLAND_HOTKEY"
        case .builtInDefault: return "default"
        }
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(
        _ title: String,
        _ selector: Selector,
        keyEquivalent: String,
        isChecked: Bool = false
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: keyEquivalent)
        item.target = self
        item.state = isChecked ? .on : .off
        return item
    }

    @objc private func summon() {
        onSummon()
    }

    @objc private func toggleHotkey() {
        onToggleHotkey(!hotkeyEnabled)
    }

    @objc private func togglePet() {
        onTogglePet(!petEnabled)
    }

    @objc private func selectTask(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        onSelectTask(id)
    }

    @objc private func openAutomationSettings() {
        guard let url = URL(string: AutomationDenials.settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openAccessibilitySettings() {
        // Asking once more puts Island in the list, so there is a switch to flip.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        guard let url = URL(string: AccessibilityHint.settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openSettings() {
        onOpenSettings()
    }

    @objc private func openUpdates() {
        onOpenUpdates()
    }

    @objc private func quit() {
        onQuit()
    }

    @objc private func toggleLoginItem() {
        let shouldEnable = loginItem.status != .enabled
        do {
            try loginItem.setEnabled(shouldEnable)
            lastError = nil
            log("launch at login \(shouldEnable ? "enabled" : "disabled")")
        } catch {
            lastError = error.localizedDescription
            log("launch at login toggle failed: \(error)")
        }
        rebuildMenu()
    }

    private func log(_ message: String) {
        Log.write(message)
    }
}
