import Foundation

public struct TimerSettings: Equatable {
    public var workMinutes: Int
    public var breakSeconds: Int
    public var warnBefore: Bool
    // No mouse/keyboard this long counts as a real break
    public var idleResetSeconds: Double
    public var warnLeadSeconds: Int

    public init(workMinutes: Int = 20, breakSeconds: Int = 20, warnBefore: Bool = true,
                idleResetSeconds: Double = 300, warnLeadSeconds: Int = 10) {
        self.workMinutes = workMinutes
        self.breakSeconds = breakSeconds
        self.warnBefore = warnBefore
        self.idleResetSeconds = idleResetSeconds
        self.warnLeadSeconds = warnLeadSeconds
    }
}

public enum TimerEvent: Equatable {
    case warn
    case breakStarted
    case breakEnded(completed: Bool)
    case resumed
}

// Pure 20-20-20 timer logic; the app feeds it the clock and idle time
public struct BreakTimer {
    public var settings: TimerSettings
    public private(set) var secondsLeft: Int
    public private(set) var onBreak = false
    public private(set) var running = true
    public private(set) var pausedUntil: Date?
    public private(set) var breakDeadline: Date?
    public private(set) var lockedAt: Date?
    private var lastTick: Date

    // A tick gap longer than this means the Mac was asleep or the timer stalled
    static let sleepGapSeconds: Double = 5

    public init(settings: TimerSettings = .init(), now: Date = Date()) {
        self.settings = settings
        self.secondsLeft = settings.workMinutes * 60
        self.lastTick = now
    }

    public var workSeconds: Int { settings.workMinutes * 60 }

    public mutating func resetWork() { secondsLeft = workSeconds }

    public mutating func tick(now: Date, idleSeconds: Double) -> [TimerEvent] {
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now

        if onBreak {
            // Deadline-based so a stalled timer can never trap the user
            let left = Int((breakDeadline ?? now).timeIntervalSince(now).rounded(.up))
            secondsLeft = max(0, left)
            if left <= 0 {
                endBreak(completed: true)
                return [.breakEnded(completed: true)]
            }
            return []
        }

        if !running {
            if let until = pausedUntil, now >= until {
                resume()
                return [.resumed]
            }
            return []
        }

        if lockedAt != nil { return [] }

        var events: [TimerEvent] = []
        if elapsed > Self.sleepGapSeconds {
            // Asleep as long as a break counts as one
            if elapsed >= Double(settings.breakSeconds) {
                resetWork()
                return []
            }
            secondsLeft -= Int(elapsed.rounded())
        } else {
            if idleSeconds >= settings.idleResetSeconds {
                resetWork()
                return []
            }
            let before = secondsLeft
            secondsLeft -= max(1, Int(elapsed.rounded()))
            let lead = settings.warnLeadSeconds
            if settings.warnBefore && before > lead && secondsLeft <= lead && secondsLeft > 0 {
                events.append(.warn)
            }
        }

        if secondsLeft <= 0 && startBreak(now: now) { events.append(.breakStarted) }
        return events
    }

    @discardableResult
    public mutating func startBreak(now: Date) -> Bool {
        guard !onBreak else { return false }
        onBreak = true
        secondsLeft = settings.breakSeconds
        breakDeadline = now.addingTimeInterval(Double(settings.breakSeconds))
        return true
    }

    @discardableResult
    public mutating func endBreak(completed: Bool) -> Bool {
        guard onBreak else { return false }
        onBreak = false
        breakDeadline = nil
        resetWork()
        return true
    }

    // Returns true if a running break was cut short
    @discardableResult
    public mutating func snooze(minutes: Int) -> Bool {
        let wasOnBreak = endBreak(completed: false)
        secondsLeft = minutes * 60
        return wasOnBreak
    }

    public mutating func pause(minutes: Int?, now: Date) {
        running = false
        pausedUntil = minutes.map { now.addingTimeInterval(Double($0) * 60) }
    }

    public mutating func resume() {
        running = true
        pausedUntil = nil
        resetWork()
    }

    public mutating func lock(now: Date) { lockedAt = now }

    public mutating func unlock(now: Date) {
        guard let at = lockedAt else { return }
        lockedAt = nil
        if !onBreak && now.timeIntervalSince(at) >= Double(settings.breakSeconds) { resetWork() }
    }

    public var label: String { Self.format(secondsLeft) }

    public static func format(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
