import AppKit
import IslandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let configuration: ResolvedConfiguration

    private var panel: OverlayPanel?
    private var registrar: HotkeyRegistrar?
    private var settings: HotkeySettingsCoordinator?
    private var settingsWindow: HotkeySettingsWindow?
    private var statusItem: StatusItemController?
    private var monitor: AgentMonitor?
    private var inbox: AgentInbox?
    private var overlayContent: OverlayContentView?
    private var reopenExecutor: AgentReopenExecutor?
    /// Serial, so two quick clicks cannot interleave their tmux/AppleScript steps.
    private let reopenQueue = DispatchQueue(label: "island.reopen", qos: .userInitiated)
    private var automationDenials = AutomationDenials()
    private let overlayStore = UserDefaultsOverlayStore()
    private let popupStore = UserDefaultsPopupStore()
    private let scenarioStore = UserDefaultsAgentScenarioStore()
    private let petStore = UserDefaultsPetStore()
    /// Pet mode (Settings → Pet); while on, it replaces the auto pop-up.
    private var petSettings: PetSettings
    private var pet: PetController?
    /// Which agent scenarios island watches (Settings → Agents).
    private var scenarios: AgentScenarioSettings
    /// Whether a finished run pops the overlay up, and for how long.
    private var popup: PopupSettings
    /// Separate from `reopenQueue`: a pending automation prompt there must not
    /// stall the monitor.
    private let visibilityQueue = DispatchQueue(label: "island.visibility", qos: .utility)
    private var hideTask: Task<Void, Never>?
    private let updates = UpdateController()
    /// Global ⌃⌘1…9 (Settings → General): open the N-th task directly.
    private let rowHotkeyStore = UserDefaultsRowHotkeyStore()
    private var rowHotkeys: RowHotkeys
    private var rowRegistrars: [HotkeyRegistrar] = []
    /// Last Accessibility state logged, so a change shows up once.
    private var accessibilityTrusted: Bool?

    init(configuration: ResolvedConfiguration) {
        self.configuration = configuration
        popup = popupStore.load(fallback: configuration.duration)
        scenarios = scenarioStore.load()
        petSettings = petStore.load()
        rowHotkeys = rowHotkeyStore.load()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        reportConfiguration()
        // Before registering anything: a copy in /Applications takes over.
        if ApplicationsMover.offerIfNeeded(log: { [weak self] in self?.log($0) }) {
            NSApp.terminate(nil)
            return
        }
        VSCodeExtensionInstaller.installIfNeeded()
        reopenExecutor = AgentReopenExecutor { [weak self] check in
            DispatchQueue.main.async { self?.recordAutomation(check) }
        }

        let content = OverlayContentView(
            frame: NSRect(
                x: 0, y: 0,
                width: OverlayContentView.width,
                height: 120
            )
        )
        content.setTheme(overlayStore.load())
        content.setShowsHints(overlayStore.loadShowsHints())
        content.onOpenSettings = { [weak self] in
            self?.hideOverlay(reason: "overlay hidden to open settings")
            self?.settingsWindow?.show()
        }
        content.onSelect = { [weak self] entry in self?.selectTask(entry) }
        content.onHoverChange = { [weak self] hovering in self?.setOverlayHovered(hovering) }
        content.onDismiss = { [weak self] in self?.hideOverlay(reason: "overlay dismissed") }
        content.onHeightChange = { [weak self] height in
            self?.panel?.setContentSize(width: OverlayContentView.width, height: height)
        }
        overlayContent = content
        let panel = OverlayPanel(contentView: content)
        panel.setContentSize(width: OverlayContentView.width, height: content.preferredHeight)
        // Clicking anywhere else dismisses a summoned overlay.
        panel.onResignKey = { [weak self] in
            // Hiding clears acceptsKeyboard first, so this does not re-enter.
            guard self?.panel?.acceptsKeyboard == true else { return }
            self?.hideOverlay(reason: "overlay hidden after losing focus")
        }
        self.panel = panel

        let registrar = HotkeyRegistrar { [weak self] in
            MainActor.assumeIsolated {
                self?.toggleOverlay()
            }
        }
        self.registrar = registrar

        let settings = HotkeySettingsCoordinator(
            current: configuration.hotkey.spec,
            isEnabled: configuration.hotkeyEnabled,
            store: UserDefaultsHotkeyStore(),
            registrar: registrar
        )
        self.settings = settings

        do {
            try settings.start()
            if settings.isEnabled {
                log("hotkey registered: \(settings.current.displayString)")
            } else {
                log("hotkey is switched off; summon from the menu bar icon")
            }
        } catch {
            log(
                "failed to register \(settings.current.displayString): \(error.localizedDescription)"
            )
        }

        let settingsWindow = HotkeySettingsWindow(
            coordinator: settings,
            theme: content.theme,
            showsHints: content.showsHints,
            popup: popup,
            scenarios: scenarios,
            pet: petSettings,
            rowHotkeys: rowHotkeys,
            updates: updates,
            feedbackEnvironment: FeedbackEnvironment(
                appVersion: updates.current.description,
                osVersion: Self.osVersion),
            onHotkeyChanged: { [weak self] spec, enabled in
                self?.log("hotkey changed to \(spec.displayString) (enabled: \(enabled))")
                self?.statusItem?.setHotkey(spec, source: .menu)
                self?.statusItem?.setHotkeyEnabled(enabled)
                // The summon hotkey may now hold, or have freed, a row's digit.
                self?.registerRowHotkeys()
                self?.refreshAgentUI()
            },
            onThemeChanged: { [weak self] theme in self?.setTheme(theme) },
            onHintsChanged: { [weak self] shows in self?.setShowsHints(shows) },
            onPopupChanged: { [weak self] popup in self?.setPopup(popup) },
            onScenariosChanged: { [weak self] scenarios in self?.setScenarios(scenarios) },
            onPetChanged: { [weak self] pet in self?.setPet(pet) },
            onRowHotkeysChanged: { [weak self] hotkeys in self?.setRowHotkeys(hotkeys) }
        )
        self.settingsWindow = settingsWindow

        statusItem = StatusItemController(
            hotkey: settings.current,
            hotkeySource: configuration.hotkey.source,
            hotkeyEnabled: settings.isEnabled,
            popup: popup,
            petEnabled: petSettings.isEnabled,
            loginItem: LoginItemController(),
            onSummon: { [weak self] in self?.showOverlay(interactive: true) },
            onToggleHotkey: { [weak self] enabled in self?.setHotkeyEnabled(enabled) },
            onTogglePet: { [weak self] enabled in self?.setPetEnabled(enabled) },
            onSelectTask: { [weak self] id in self?.selectTask(id: id) },
            onOpenSettings: { [weak self] in self?.settingsWindow?.show() },
            onOpenUpdates: { [weak self] in self?.settingsWindow?.show(tab: "Updates") },
            onQuit: { NSApp.terminate(nil) }
        )
        log("menu bar item installed; launch at login: \(LoginItemController().status.rawValue)")

        startPet()
        registerRowHotkeys()
        startAgentMonitor()

        updates.onChange = { [weak self] status in
            self?.settingsWindow?.updateStatusChanged()
            if case .available(let latest) = status {
                self?.statusItem?.setAvailableUpdate(latest)
            } else {
                self?.statusItem?.setAvailableUpdate(nil)
            }
        }
        updates.start()

        // Show once at launch so the POC is visible without hunting for the
        // hotkey; the pet already is.
        if popup.isEnabled && !petSettings.isEnabled { showOverlay() }
    }

    /// Watches the local agent session stores and mirrors the unread count into
    /// the menu bar. PLAN § Design: only runs that finish while island is up are
    /// surfaced, so no history is ingested here.
    private func startAgentMonitor() {
        let inbox = AgentInbox(limit: configuration.taskLimit)
        self.inbox = inbox
        let monitor = AgentMonitor(
            scanner: .standard(home: configuration.agentHome, sqlite: ProcessSQLiteQuerying()),
            inbox: inbox,
            scenarios: scenarios,
            inView: { [weak self] tasks in await self?.tasksInView(tasks) ?? [] },
            onChange: { [weak self] alerted in
                guard let self else { return }
                self.refreshAgentUI(alerted: alerted)
                // PLAN § Goal: a finished run pops the overlay with its summary —
                // unless the user watched it finish, switched pop-ups off, or
                // the pet is showing it instead.
                if alerted, self.popup.isEnabled, !self.petSettings.isEnabled {
                    self.showOverlay()
                }
            }
        )
        self.monitor = monitor
        monitor.start()
        refreshAgentUI()
        // Walking back to a finished task clears its dot promptly.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.monitor?.poll()
                self?.refreshAccessibilityHint()
            }
        }
    }

    /// Which of `tasks` the user is looking at: the frontmost app is read here,
    /// on the main thread; the shelling out happens on `visibilityQueue`.
    private func tasksInView(_ tasks: [AgentTask]) async -> Set<String> {
        guard let executor = reopenExecutor else { return [] }
        let frontmost = NSWorkspace.shared.frontmostApplication.map {
            RunningApp(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier)
        }
        let queue = visibilityQueue
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: executor.tasksInView(tasks, frontmost: frontmost))
            }
        }
    }

    /// Pushes the inbox into the three places it shows up: the menu bar badge,
    /// the overlay list, and the menu's task section.
    private func refreshAgentUI(alerted: Bool = false) {
        guard let inbox else { return }
        let entries = inbox.visibleEntries
        statusItem?.setUnreadCount(inbox.unreadCount)
        statusItem?.setTasks(entries)
        pet?.update(unread: inbox.unreadEntries, keys: rowKeys(entries), alerted: alerted)
        overlayContent?.update(
            entries: entries,
            unread: inbox.unreadCount,
            hotkey: settings?.current ?? configuration.hotkey.spec
        )
        log("agent tasks: \(inbox.unreadCount) unread, \(inbox.allEntries.count) tracked")
        refreshAccessibilityHint()
    }

    /// Re-read on every inbox change and app switch: the user flips the grant
    /// in System Settings, then comes back.
    private func refreshAccessibilityHint() {
        let trusted = AXIsProcessTrusted()
        if trusted != accessibilityTrusted {
            accessibilityTrusted = trusted
            log("accessibility: \(trusted ? "granted" : "not granted")")
        }
        statusItem?.setAccessibilityHint(
            AccessibilityHint.menuTitle(
                trusted,
                [
                    (AgentScenario.deepseekApp, DeepSeekActivitySource.bundleID),
                    (AgentScenario.antigravityApp, AntigravityActivitySource.bundleID),
                ].map { scenario, bundleID in
                    AccessibilityHint.App(
                        name: scenario.agent.displayName,
                        watched: scenarios.isEnabled(scenario.id),
                        installed: NSWorkspace.shared.urlForApplication(
                            withBundleIdentifier: bundleID) != nil)
                }))
    }

    // MARK: - Row hotkeys

    /// The summon hotkey, when it is on: a row binding never shadows it.
    private var summonSpec: HotkeySpec? {
        guard let settings, settings.isEnabled else { return nil }
        return settings.current
    }

    private func rowKeys(_ entries: [AgentInbox.Entry]) -> [String: String] {
        rowHotkeys.labels(forRows: entries.map(\.id), avoiding: summonSpec)
    }

    /// (Re)registers ⌃⌘1…9; a digit another app holds is logged and skipped.
    private func registerRowHotkeys() {
        for registrar in rowRegistrars { registrar.unregister() }
        rowRegistrars = []
        var failed: [String] = []
        for binding in rowHotkeys.bindings(avoiding: summonSpec) {
            let row = binding.row
            let registrar = HotkeyRegistrar(id: 100 + UInt32(row)) { [weak self] in
                MainActor.assumeIsolated { self?.openRow(row) }
            }
            do {
                try registrar.register(binding.spec)
                rowRegistrars.append(registrar)
            } catch {
                failed.append(binding.spec.displayString)
            }
        }
        if rowHotkeys.isEnabled {
            log(
                "row hotkeys \(rowHotkeys.symbols)1…9 registered: \(rowRegistrars.count)"
                    + (failed.isEmpty ? "" : ", taken: \(failed.joined(separator: " "))"))
        }
    }

    private func setRowHotkeys(_ hotkeys: RowHotkeys) {
        rowHotkeys = hotkeys
        rowHotkeyStore.save(hotkeys)
        registerRowHotkeys()
        refreshAgentUI()
    }

    /// ⌃⌘N: the row ⌘N would pick in the overlay, without opening it.
    private func openRow(_ row: Int) {
        guard let entries = inbox?.visibleEntries, entries.indices.contains(row - 1) else {
            log("row hotkey \(row): no task in that row")
            NSSound.beep()
            return
        }
        log("row hotkey \(row): \(entries[row - 1].task.title)")
        selectTask(entries[row - 1])
    }

    // MARK: - Task selection

    private func selectTask(id: String) {
        guard let entry = inbox?.allEntries.first(where: { $0.id == id }) else { return }
        selectTask(entry)
    }

    /// PLAN § Design: opening a task marks it read (the red dot clears, the row
    /// stays) and then does its best to put the user back in that session.
    private func selectTask(_ entry: AgentInbox.Entry) {
        // The session may have closed since the last poll; then the row just
        // goes away instead of focusing a terminal that no longer shows it.
        monitor?.pruneClosed()
        // A resumed session runs under a new pid; reopen where it is now.
        monitor?.refreshHosts()
        guard let entry = inbox?.allEntries.first(where: { $0.id == entry.id }) else {
            hideOverlay(reason: "overlay hidden after selecting a closed task")
            return
        }
        inbox?.markRead(id: entry.id)
        refreshAgentUI()
        // PLAN § Design / 下拉框 UX #2: picking a task dismisses the list.
        hideOverlay(reason: "overlay hidden after selecting a task")
        guard let executor = reopenExecutor else { return }
        let task = entry.task
        // Off the main thread: it shells out, and osascript waits for however
        // long the user takes to answer the automation prompt.
        reopenQueue.async {
            let action = executor.plan(for: task)
            executor.perform(action, for: task)
            Log.write("selected \(task.title) -> \(action)")
        }
    }

    // MARK: - Pet

    private func startPet() {
        let pet = PetController(settings: petSettings, store: petStore)
        pet.onSelect = { [weak self] entry in self?.selectTask(entry) }
        pet.onDismiss = { [weak self] entry in
            self?.inbox?.markRead(id: entry.id)
            self?.refreshAgentUI()
        }
        pet.onDismissAll = { [weak self] in
            guard let inbox = self?.inbox else { return }
            for entry in inbox.unreadEntries { inbox.markRead(id: entry.id) }
            self?.refreshAgentUI()
        }
        pet.onOpenList = { [weak self] in self?.toggleOverlay() }
        pet.onOpenSettings = { [weak self] in self?.settingsWindow?.show(tab: "Pet") }
        pet.onHide = { [weak self] in self?.setPetEnabled(false) }
        self.pet = pet
    }

    private func setPetEnabled(_ enabled: Bool) {
        var settings = petSettings
        settings.isEnabled = enabled
        setPet(settings)
        settingsWindow?.setPet(settings)
    }

    /// From Settings → Pet, the menu bar or the pet's own menu.
    private func setPet(_ settings: PetSettings) {
        petSettings = settings
        petStore.save(settings)
        pet?.apply(settings)
        if let inbox {
            pet?.update(
                unread: inbox.unreadEntries, keys: rowKeys(inbox.visibleEntries), alerted: false)
        }
        statusItem?.setPetEnabled(settings.isEnabled)
        log(
            "pet: \(settings.isEnabled ? "on" : "off"), \(settings.avatar.spec), idle opacity \(settings.idleOpacity)"
        )
    }

    private func recordAutomation(_ check: AutomationCheck) {
        let before = automationDenials
        automationDenials.record(check)
        guard automationDenials != before else { return }
        statusItem?.setAutomationHint(automationDenials.menuTitle)
        log("automation for \(check.appName): \(check.authorized ? "allowed" : "denied")")
    }

    /// `interactive` (hotkey, menu): the panel takes the keyboard and stays until
    /// dismissed. Otherwise (a run just finished) it never takes focus and
    /// hides itself after the configured duration. A pop-up never downgrades an
    /// overlay the user is already typing into.
    private func showOverlay(interactive: Bool = false) {
        guard let panel, let content = overlayContent else { return }
        if panel.isKeyWindow && !interactive { return }

        hideTask?.cancel()
        hideTask = nil
        panel.acceptsKeyboard = interactive
        content.setKeyboardMode(interactive)
        panel.setContentSize(width: OverlayContentView.width, height: content.preferredHeight)
        if interactive {
            panel.makeKeyAndOrderFront(nil)
            content.focusQuery()
            log("overlay summoned for keyboard use")
        } else {
            panel.orderFrontRegardless()
            log("overlay shown, hiding in \(ResolvedConfiguration.secondsText(popup.seconds))s")
            scheduleHide()
        }
    }

    /// Settings picked a new theme: apply, remember, and show a preview.
    private func setTheme(_ theme: OverlayTheme) {
        overlayStore.save(theme)
        overlayContent?.setTheme(theme)
        log("overlay theme: \(theme.rawValue)")
        showOverlay()
    }

    /// Settings changed the pop-up: remember it; the next pop-up uses it.
    private func setPopup(_ popup: PopupSettings) {
        self.popup = popup
        popupStore.save(popup)
        statusItem?.setPopup(popup)
        log(
            "pop-up: \(popup.isEnabled ? "on" : "off"), \(ResolvedConfiguration.secondsText(popup.seconds))s"
        )
    }

    /// Settings → Agents switched scenarios: watch accordingly from the next
    /// tick, and drop listed runs of what was switched off so the overlay
    /// matches the settings right away.
    private func setScenarios(_ scenarios: AgentScenarioSettings) {
        self.scenarios = scenarios
        scenarioStore.save(scenarios)
        monitor?.scenarios = scenarios
        if inbox?.removeAll(where: { !scenarios.allows($0) }) == true { refreshAgentUI() }
        log("agent scenarios off: \(scenarios.disabled.sorted().joined(separator: ", "))")
        refreshAccessibilityHint()
    }

    /// Settings switched the keyboard-mode footer on or off.
    private func setShowsHints(_ shows: Bool) {
        overlayStore.saveShowsHints(shows)
        overlayContent?.setShowsHints(shows)
        log("overlay keyboard hints: \(shows ? "on" : "off")")
    }

    /// Hovering a passive overlay pauses the auto-hide so the list stays
    /// clickable; leaving restarts it. A summoned overlay has no timer.
    private func setOverlayHovered(_ hovering: Bool) {
        guard panel?.acceptsKeyboard == false else { return }
        if hovering {
            hideTask?.cancel()
            hideTask = nil
        } else if panel?.isVisible == true {
            scheduleHide()
        }
    }

    private func scheduleHide(after seconds: TimeInterval? = nil) {
        let seconds = seconds ?? popup.seconds
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.panel?.orderOut(nil)
            self?.log("overlay hidden")
        }
    }

    /// PLAN § Scope #5: the hotkey toggles the overlay, so a press while it is
    /// on screen dismisses it instead of only restarting the auto-hide timer.
    private func toggleOverlay() {
        switch OverlayToggle.hotkeyPress(isOverlayVisible: panel?.isVisible ?? false) {
        case .show:
            showOverlay(interactive: true)
        case .hide:
            hideOverlay(reason: "overlay hidden by hotkey")
        }
    }

    private func hideOverlay(reason: String = "overlay hidden") {
        hideTask?.cancel()
        hideTask = nil
        guard let panel, panel.isVisible else { return }
        panel.acceptsKeyboard = false
        panel.orderOut(nil)
        log(reason)
    }

    /// Switches the global hotkey on or off, from either the menu or the
    /// settings window. The status item is always re-synced from the
    /// coordinator, because a refused re-enable must stay visually off.
    private func setHotkeyEnabled(_ enabled: Bool) {
        guard let settings else { return }
        switch settings.setEnabled(enabled) {
        case .enabled(let spec):
            log("hotkey enabled: \(spec.displayString)")
        case .disabled:
            log("hotkey switched off")
        case .registrationFailed(let reason):
            log("could not enable hotkey: \(reason)")
        }
        statusItem?.setHotkeyEnabled(settings.isEnabled)
    }

    private func reportConfiguration() {
        log("island starting")
        for line in configuration.summary.split(separator: "\n") {
            log(String(line))
        }
    }

    /// `26.6.2`, not the `Version 26.6.2 (Build …)` of `operatingSystemVersionString`.
    private static var osVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// Written to stderr, which is only visible when launch happens from a
    /// terminal — the way the POC is meant to be run.
    private func log(_ message: String) {
        Log.write(message)
    }
}
