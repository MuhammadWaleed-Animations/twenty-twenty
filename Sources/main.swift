import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications

// MARK: - Settings + timer state

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    private let d = UserDefaults.standard

    @Published var workMinutes: Int { didSet { d.set(workMinutes, forKey: "workMinutes"); if !onBreak { resetWork() } } }
    @Published var breakSeconds: Int { didSet { d.set(breakSeconds, forKey: "breakSeconds") } }
    @Published var strict: Bool { didSet { d.set(strict, forKey: "strict") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    @Published var warnBefore: Bool { didSet { d.set(warnBefore, forKey: "warnBefore") } }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    @Published var running = true
    @Published var onBreak = false
    @Published var secondsLeft = 0
    @Published var breaksTaken: Int { didSet { d.set(breaksTaken, forKey: "breaksTaken") } }

    private init() {
        d.register(defaults: ["workMinutes": 20, "breakSeconds": 20, "strict": true, "playSound": true, "warnBefore": true])
        workMinutes = d.integer(forKey: "workMinutes")
        breakSeconds = d.integer(forKey: "breakSeconds")
        strict = d.bool(forKey: "strict")
        playSound = d.bool(forKey: "playSound")
        warnBefore = d.bool(forKey: "warnBefore")
        breaksTaken = d.integer(forKey: "breaksTaken")
        secondsLeft = workMinutes * 60
    }

    func resetWork() { secondsLeft = workMinutes * 60 }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Login item error: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    var label: String {
        let m = secondsLeft / 60, s = secondsLeft % 60
        return String(format: "%d:%02d", m, s)
    }
}

// MARK: - Engine

@MainActor
final class Engine {
    let state = AppState.shared
    private var timer: Timer?
    private var overlays: [NSWindow] = []
    var onTick: (() -> Void)?

    private var lastTick = Date()
    private var activity: NSObjectProtocol?
    // Idle this long (no mouse/keyboard) counts as a real break
    private let idleResetSeconds: Double = 300

    func start() {
        // Keep App Nap from throttling the timer
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Eye break timer")
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 0.1
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func tick() {
        defer { onTick?() }
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard state.running || state.onBreak else { return }

        // Big gap means the Mac was asleep; only a long enough sleep counts as rest
        if elapsed > 5 && !state.onBreak {
            if elapsed >= idleResetSeconds { state.resetWork() } else { state.secondsLeft -= Int(elapsed.rounded()) }
            if state.secondsLeft <= 0 { beginBreak() }
            return
        }
        let step = max(1, Int(elapsed.rounded()))

        if state.onBreak {
            state.secondsLeft -= step
            if state.secondsLeft <= 0 { endBreak(completed: true) }
            return
        }

        // Away from the keyboard for 5+ minutes: that was a real break
        if idleSeconds() >= idleResetSeconds {
            state.resetWork()
            return
        }

        let before = state.secondsLeft
        state.secondsLeft -= step
        if state.warnBefore && before > 10 && state.secondsLeft <= 10 { warn() }
        if state.secondsLeft <= 0 { beginBreak() }
    }

    private func warn() {
        let c = UNMutableNotificationContent()
        c.title = "Eye break in 10 seconds"
        c.body = "Get ready to look at something 20 feet away."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "warn", content: c, trigger: nil))
    }

    func beginBreak() {
        guard !state.onBreak else { return }
        state.onBreak = true
        state.secondsLeft = state.breakSeconds
        if state.strict {
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                         .disableForceQuit, .disableSessionTermination,
                                         .disableHideApplication, .disableAppleMenu]
        }
        for screen in NSScreen.screens {
            let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(screen.frame, display: true)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.contentView = NSHostingView(rootView: BreakView(engine: self).environmentObject(state))
            w.makeKeyAndOrderFront(nil)
            overlays.append(w)
        }
        NSApp.activate(ignoringOtherApps: true)
        onTick?()
    }

    func endBreak(completed: Bool) {
        guard state.onBreak else { return }
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
        NSApp.presentationOptions = []
        state.onBreak = false
        if completed {
            state.breaksTaken += 1
            if state.playSound { NSSound(named: "Glass")?.play() }
        }
        state.resetWork()
        onTick?()
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // Swallow Cmd-W / Cmd-Q / Esc while the overlay is up
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }
    override func keyDown(with event: NSEvent) {}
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
                    Button("Skip this break") { engine.endBreak(completed: false) }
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
                        Text(state.onBreak ? "On break" : (state.running ? "Next break in" : "Paused"))
                            .foregroundStyle(.secondary)
                        Text(state.label).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        Button(state.running ? "Pause" : "Resume") {
                            state.running.toggle()
                            if state.running { state.resetWork() }
                        }
                        .disabled(state.strict && state.running)
                        Button("Break now") { engine.beginBreak() }
                    }
                }
                .padding(6)
            }

            Form {
                Stepper("Work interval: \(state.workMinutes) min", value: $state.workMinutes, in: 1...120)
                Stepper("Break length: \(state.breakSeconds) s", value: $state.breakSeconds, in: 10...300, step: 5)
                Toggle("Strict mode (no skip, no pause, no app switching)", isOn: $state.strict)
                Toggle("Warn 10 seconds before a break", isOn: $state.warnBefore)
                Toggle("Play sound when break ends", isOn: $state.playSound)
                Toggle("Launch at login", isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) }))
            }
            .formStyle(.grouped)

            HStack {
                Text("Breaks taken: \(state.breaksTaken)").foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.disabled(state.strict)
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "20-20-20")
        statusItem.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        engine.onTick = { [weak self] in self?.refreshTitle() }
        engine.start()
        refreshTitle()
        openSettings()
    }

    func refreshTitle() {
        let t = state.onBreak ? " break" : (state.running ? " \(state.label)" : " paused")
        statusItem.button?.title = t
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let info = NSMenuItem(title: state.running ? "Next break in \(state.label)" : "Paused", action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(info)
        menu.addItem(.separator())
        if !(state.strict && state.running) {
            menu.addItem(item(state.running ? "Pause" : "Resume", #selector(togglePause)))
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

    @objc func togglePause() { state.running.toggle(); if state.running { state.resetWork() }; refreshTitle() }
    @objc func breakNow() { engine.beginBreak() }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "20-20-20"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(engine: engine).environmentObject(state))
            w.center()
            settingsWindow = w
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Strict mode: refuse to quit (log out / restart still allowed outside a break)
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if state.onBreak { return .terminateCancel }
        if state.strict, NSApp.currentEvent != nil, !isSystemShutdown { return .terminateCancel }
        return .terminateNow
    }

    private var isSystemShutdown: Bool {
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.typeCodeValue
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
