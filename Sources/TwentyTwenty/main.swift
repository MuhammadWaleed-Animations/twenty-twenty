import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications
import TwentyCore

// MARK: - Settings + timer state

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    private let d = UserDefaults.standard

    @Published var workMinutes: Int { didSet { d.set(workMinutes, forKey: "workMinutes"); syncSettings(resetIfIdle: true) } }
    @Published var breakSeconds: Int { didSet { d.set(breakSeconds, forKey: "breakSeconds"); syncSettings() } }
    @Published var strict: Bool { didSet { d.set(strict, forKey: "strict") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    @Published var warnBefore: Bool { didSet { d.set(warnBefore, forKey: "warnBefore"); syncSettings() } }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @Published var breaksTaken: Int { didSet { d.set(breaksTaken, forKey: "breaksTaken") } }
    @Published var timer: BreakTimer

    private init() {
        d.register(defaults: ["workMinutes": 20, "breakSeconds": 20, "strict": false, "playSound": true, "warnBefore": true])
        let work = d.integer(forKey: "workMinutes"), brk = d.integer(forKey: "breakSeconds"), warn = d.bool(forKey: "warnBefore")
        workMinutes = work
        breakSeconds = brk
        strict = d.bool(forKey: "strict")
        playSound = d.bool(forKey: "playSound")
        warnBefore = warn
        breaksTaken = d.integer(forKey: "breaksTaken")
        timer = BreakTimer(settings: TimerSettings(workMinutes: work, breakSeconds: brk, warnBefore: warn))
    }

    private func syncSettings(resetIfIdle: Bool = false) {
        timer.settings.workMinutes = workMinutes
        timer.settings.breakSeconds = breakSeconds
        timer.settings.warnBefore = warnBefore
        if resetIfIdle && !timer.onBreak { timer.resetWork() }
    }

    var running: Bool { timer.running }
    var onBreak: Bool { timer.onBreak }
    var secondsLeft: Int { timer.secondsLeft }
    var label: String { timer.label }

    func pause(minutes: Int?) { timer.pause(minutes: minutes, now: Date()) }
    func resume() { timer.resume() }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Login item error: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    var statusText: String {
        if onBreak { return "On break" }
        if running { return "Next break in \(label)" }
        if let until = timer.pausedUntil { return "Paused until \(until.formatted(date: .omitted, time: .shortened))" }
        return "Paused"
    }

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
}

// MARK: - Engine

@MainActor
final class Engine {
    let state = AppState.shared
    private var timer: Timer?
    private var overlays: [NSWindow] = []
    private var activity: NSObjectProtocol?
    var onTick: (() -> Void)?
    var onBreakStarted: (() -> Void)?
    var onBreakEnded: (() -> Void)?

    func start() {
        // Keep App Nap from throttling the timer
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Eye break timer")
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 0.1
        RunLoop.main.add(timer!, forMode: .common)

        // A locked screen means the user is away from it
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.timer.lock(now: Date()) }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.timer.unlock(now: Date()) }
        }
        // Monitors plugged or unplugged mid-break: rebuild the overlays
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.state.onBreak == true { self?.showOverlays() } }
        }
        // Switching to another desktop or full-screen app mid-break: cover it too
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state.onBreak else { return }
                self.overlays.forEach { $0.orderFrontRegardless() }
                self.overlays.first?.makeKey()
            }
        }
    }

    private func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func tick() {
        for event in state.timer.tick(now: Date(), idleSeconds: idleSeconds()) {
            switch event {
            case .warn: warn()
            case .breakStarted: presentBreak()
            case .breakEnded(let completed): dismissBreak(completed: completed)
            case .resumed: break
            }
        }
        onTick?()
    }

    private func warn() {
        let c = UNMutableNotificationContent()
        c.title = "Eye break in 10 seconds"
        c.body = "Get ready to look at something 20 feet away."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "warn", content: c, trigger: nil))
    }

    func beginBreak() {
        if state.timer.startBreak(now: Date()) { presentBreak() }
    }

    func endBreak(completed: Bool) {
        if state.timer.endBreak(completed: completed) { dismissBreak(completed: completed) }
    }

    func snooze(minutes: Int) {
        if state.timer.snooze(minutes: minutes) { dismissBreak(completed: false) }
        onTick?()
    }

    private func presentBreak() {
        onBreakStarted?()
        if state.strict {
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                         .disableForceQuit, .disableHideApplication, .disableAppleMenu]
        }
        showOverlays()
        // Activate only after the overlays are on every Space, so macOS has no reason to switch Spaces
        NSApp.activate(ignoringOtherApps: true)
        overlays.forEach { $0.orderFrontRegardless() }
        // Failsafe: always release the screen even if the timer stalls
        let id = state.timer.breakDeadline
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(state.breakSeconds) + 5) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.state.onBreak, self.state.timer.breakDeadline == id { self.endBreak(completed: true) }
            }
        }
        onTick?()
    }

    private func showOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
        for screen in NSScreen.screens {
            let w = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.isFloatingPanel = true
            w.hidesOnDeactivate = false
            w.becomesKeyOnlyIfNeeded = false
            w.setFrame(screen.frame, display: true)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.contentView = NSHostingView(rootView: BreakView(engine: self).environmentObject(state))
            w.orderFrontRegardless()
            w.makeKey()
            overlays.append(w)
        }
    }

    private func dismissBreak(completed: Bool) {
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
        NSApp.presentationOptions = []
        onBreakEnded?()
        if completed {
            state.breaksTaken += 1
            if state.playSound { NSSound(named: "Glass")?.play() }
        }
        onTick?()
    }
}

// Non-activating panel: the only window kind macOS lets float over other apps' full-screen Spaces
final class OverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Swallow Cmd-W / Cmd-Q / Esc while the overlay is up
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }
    override func keyDown(with event: NSEvent) {}
    // Panels close on Esc by default; only the app may dismiss the overlay
    override func cancelOperation(_ sender: Any?) {}
    override func close() {}
}

// MARK: - Views

struct BreakView: View {
    let engine: Engine
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            VisualEffect().ignoresSafeArea()
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 28) {
                Image(systemName: "eye")
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(.white.opacity(0.9))
                Text("Look at something 20 feet away")
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Relax your eyes. Blink a few times.")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.7))
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: CGFloat(state.secondsLeft) / CGFloat(max(state.breakSeconds, 1)))
                        .stroke(.white, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: state.secondsLeft)
                    Text("\(state.secondsLeft)")
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .frame(width: 180, height: 180)
                .padding(.top, 12)
                if !state.strict {
                    HStack(spacing: 12) {
                        Button("Snooze 5 min") { engine.snooze(minutes: 5) }
                        Button("Skip this break") { engine.endBreak(completed: false) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .tint(.white)
                }
            }
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .fullScreenUI
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct SettingsView: View {
    let engine: Engine
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "eye.circle.fill").font(.system(size: 40)).foregroundStyle(.tint)
                VStack(alignment: .leading) {
                    Text("20-20-20 Rule").font(.title2.bold())
                    Text("Every \(state.workMinutes) min, look 20 ft away for \(state.breakSeconds) s")
                        .foregroundStyle(.secondary)
                }
            }

            GroupBox {
                HStack {
                    VStack(alignment: .leading) {
                        Text(state.onBreak ? "On break" : (state.running ? "Next break in" : state.statusText))
                            .foregroundStyle(.secondary)
                        Text(state.running || state.onBreak ? state.label : "--:--").font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        if state.running {
                            Menu("Pause") {
                                Button("For 30 minutes") { state.pause(minutes: 30) }
                                Button("For 1 hour") { state.pause(minutes: 60) }
                                Button("Until I resume") { state.pause(minutes: nil) }
                            }
                            .fixedSize()
                            .disabled(state.strict)
                        } else {
                            Button("Resume") { state.resume() }
                        }
                        Button("Break now") { engine.beginBreak() }
                    }
                }
                .padding(6)
            }

            Form {
                Stepper("Work interval: \(state.workMinutes) min", value: $state.workMinutes, in: 1...120)
                Stepper("Break length: \(state.breakSeconds) s", value: $state.breakSeconds, in: 10...300, step: 5)
                Toggle(isOn: $state.strict) {
                    Text("Strict mode")
                    Text("Breaks can't be skipped or snoozed, app switching is blocked, and Pause and Quit are hidden")
                }
                Toggle("Warn 10 seconds before a break", isOn: $state.warnBefore)
                Toggle("Play sound when break ends", isOn: $state.playSound)
                Toggle("Launch at login", isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) }))
            }
            .formStyle(.grouped)

            HStack {
                Text("Breaks taken: \(state.breaksTaken)  ·  v\(AppState.version)").foregroundStyle(.secondary)
                Spacer()
                if !state.strict { Button("Quit") { NSApp.terminate(nil) } }
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

// MARK: - App delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let engine = Engine()
    let state = AppState.shared
    var statusItem: NSStatusItem!
    var settingsWindow: NSWindow?
    private var launchedAtLogin = false
    private var settingsHiddenForBreak = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        let ev = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = ev?.eventID == kAEOpenApplication &&
            ev?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Only one copy at a time: hand over to the running one
        let me = NSRunningApplication.current
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0 != me }) {
            if let url = other.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
            exit(0)
        }

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        NSApp.mainMenu = makeMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "20-20-20")
        statusItem.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        engine.onTick = { [weak self] in self?.refreshTitle() }
        // Hide settings during a break so activating the app can't pull the user to its desktop
        engine.onBreakStarted = { [weak self] in
            guard let self, let w = self.settingsWindow, w.isVisible else { return }
            self.settingsHiddenForBreak = true
            w.orderOut(nil)
        }
        engine.onBreakEnded = { [weak self] in
            guard let self, self.settingsHiddenForBreak else { return }
            self.settingsHiddenForBreak = false
            self.settingsWindow?.orderFront(nil)
        }
        engine.start()
        refreshTitle()
        if !launchedAtLogin { openSettings() }
    }

    func refreshTitle() {
        let t = state.onBreak ? " break" : (state.running ? " \(state.label)" : " paused")
        statusItem.button?.attributedTitle = NSAttributedString(string: t, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)])
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let info = NSMenuItem(title: state.statusText, action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(info)
        menu.addItem(.separator())
        if state.running && !state.strict {
            let pause = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.addItem(item("For 30 minutes", #selector(pause30)))
            sub.addItem(item("For 1 hour", #selector(pause60)))
            sub.addItem(item("Until I resume", #selector(pauseForever)))
            pause.submenu = sub
            menu.addItem(pause)
            menu.addItem(item("Snooze 5 minutes", #selector(snooze)))
        } else if !state.running {
            menu.addItem(item("Resume", #selector(resume)))
        }
        menu.addItem(item("Take a break now", #selector(breakNow)))
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        if !state.strict { menu.addItem(item("Quit", #selector(quit), key: "q")) }
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    // Standard app menu so Cmd-W, Cmd-M, Cmd-H and copy/paste work in the settings window
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Hide 20-20-20", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(item("Quit 20-20-20", #selector(quit), key: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editItem.submenu = edit
        main.addItem(editItem)
        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.windowsMenu = win
        return main
    }

    @objc func pause30() { state.pause(minutes: 30); refreshTitle() }
    @objc func pause60() { state.pause(minutes: 60); refreshTitle() }
    @objc func pauseForever() { state.pause(minutes: nil); refreshTitle() }
    @objc func resume() { state.resume(); refreshTitle() }
    @objc func snooze() { engine.snooze(minutes: 5) }
    @objc func breakNow() { engine.beginBreak() }
    @objc func quit() {
        if state.strict { return }
        NSApp.terminate(nil)
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(engine: engine).environmentObject(state))
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.title = "20-20-20"
            w.isReleasedWhenClosed = false
            // Open on whichever desktop the user is on instead of jumping to an old one
            w.collectionBehavior = [.moveToActiveSpace]
            w.setContentSize(host.view.fittingSize)
            if !w.setFrameUsingName("Settings") { w.center() }
            w.setFrameAutosaveName("Settings")
            settingsWindow = w
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let ev = NSAppleEventManager.shared().currentAppleEvent
        // Shutdown, restart and log out always win
        if isSystemShutdown(ev) { return .terminateNow }
        if state.onBreak && state.strict { return .terminateCancel }
        return .terminateNow
    }

    private func isSystemShutdown(_ ev: NSAppleEventDescriptor?) -> Bool {
        let reason = ev?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.typeCodeValue
        return reason == kAEShutDown || reason == kAERestart || reason == kAEReallyLogOut || reason == kAELogOut
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
