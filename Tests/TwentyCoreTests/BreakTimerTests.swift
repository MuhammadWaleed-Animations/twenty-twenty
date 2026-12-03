import Foundation
import Testing
@testable import TwentyCore

// Drives a BreakTimer with a fake clock, one tick per call
struct Clock {
    var now = Date(timeIntervalSinceReferenceDate: 0)
    var timer: BreakTimer

    init(_ settings: TimerSettings = .init()) {
        timer = BreakTimer(settings: settings, now: now)
    }

    @discardableResult
    mutating func tick(after seconds: Double = 1, idle: Double = 0) -> [TimerEvent] {
        now = now.addingTimeInterval(seconds)
        return timer.tick(now: now, idleSeconds: idle)
    }

    @discardableResult
    mutating func run(seconds: Int, idle: Double = 0) -> [TimerEvent] {
        (0..<seconds).flatMap { _ in tick(idle: idle) }
    }
}

@Suite("Countdown")
struct CountdownTests {
    @Test func startsAtWorkInterval() {
        let c = Clock()
        #expect(c.timer.secondsLeft == 20 * 60)
        #expect(c.timer.running)
        #expect(!c.timer.onBreak)
    }

    @Test func countsDownOneSecondPerTick() {
        var c = Clock()
        c.run(seconds: 30)
        #expect(c.timer.secondsLeft == 20 * 60 - 30)
    }

    @Test func respectsCustomWorkInterval() {
        let c = Clock(TimerSettings(workMinutes: 45))
        #expect(c.timer.secondsLeft == 45 * 60)
    }

    @Test func breakStartsWhenCountdownHitsZero() {
        var c = Clock(TimerSettings(workMinutes: 1))
        let events = c.run(seconds: 60)
        #expect(events.contains(.breakStarted))
        #expect(c.timer.onBreak)
        #expect(c.timer.secondsLeft == 20)
    }

    @Test func breakStartsExactlyOnce() {
        var c = Clock(TimerSettings(workMinutes: 1))
        let events = c.run(seconds: 65)
        #expect(events.filter { $0 == .breakStarted }.count == 1)
    }
}

@Suite("Idle detection")
struct IdleTests {
    // Regression: v1.0.0 reset the timer after 20 s without input
    @Test func readingWithoutInputDoesNotReset() {
        var c = Clock()
        c.run(seconds: 120, idle: 60)
        #expect(c.timer.secondsLeft == 20 * 60 - 120)
    }

    @Test func idleJustUnderThresholdKeepsCounting() {
        var c = Clock()
        c.run(seconds: 10, idle: 299)
        #expect(c.timer.secondsLeft == 20 * 60 - 10)
    }

    @Test func fiveMinutesAwayResets() {
        var c = Clock()
        c.run(seconds: 100)
        c.tick(idle: 300)
        #expect(c.timer.secondsLeft == 20 * 60)
    }
}

@Suite("Warning")
struct WarningTests {
    @Test func warnsOnceTenSecondsBefore() {
        var c = Clock(TimerSettings(workMinutes: 1))
        var warnAt: [Int] = []
        for _ in 0..<60 where c.tick().contains(.warn) { warnAt.append(c.timer.secondsLeft) }
        #expect(warnAt == [10])
    }

    @Test func noWarningWhenDisabled() {
        var c = Clock(TimerSettings(workMinutes: 1, warnBefore: false))
        let events = c.run(seconds: 60)
        #expect(!events.contains(.warn))
    }
}

@Suite("Breaks")
struct BreakTests {
    @Test func breakEndsAfterBreakLength() {
        var c = Clock(TimerSettings(workMinutes: 1))
        c.run(seconds: 60)
        let events = c.run(seconds: 20)
        #expect(events == [.breakEnded(completed: true)])
        #expect(!c.timer.onBreak)
        #expect(c.timer.secondsLeft == 60)
    }

    @Test func breakCountsDownEachSecond() {
        var c = Clock(TimerSettings(workMinutes: 1, breakSeconds: 20))
        c.run(seconds: 60)
        c.run(seconds: 5)
        #expect(c.timer.secondsLeft == 15)
    }

    // A stalled timer must never leave the break screen up
    @Test func breakEndsEvenIfTicksStall() {
        var c = Clock()
        c.timer.startBreak(now: c.now)
        let events = c.tick(after: 120)
        #expect(events == [.breakEnded(completed: true)])
        #expect(!c.timer.onBreak)
    }

    @Test func idleDuringBreakDoesNotAffectIt() {
        var c = Clock()
        c.timer.startBreak(now: c.now)
        c.run(seconds: 10, idle: 600)
        #expect(c.timer.onBreak)
        #expect(c.timer.secondsLeft == 10)
    }

    @Test func manualBreakTwiceIsIgnored() {
        var c = Clock()
        let first = c.timer.startBreak(now: c.now)
        let second = c.timer.startBreak(now: c.now)
        #expect(first)
        #expect(!second)
    }

    @Test func endingWhenNotOnBreakIsIgnored() {
        var c = Clock()
        let ended = c.timer.endBreak(completed: true)
        #expect(!ended)
    }

    @Test func customBreakLength() {
        var c = Clock(TimerSettings(breakSeconds: 45))
        c.timer.startBreak(now: c.now)
        #expect(c.timer.secondsLeft == 45)
        let during = c.run(seconds: 44)
        let last = c.tick()
        #expect(during.isEmpty)
        #expect(last == [.breakEnded(completed: true)])
    }
}

@Suite("Sleep and lock")
struct SleepLockTests {
    @Test func shortSleepKeepsCountdown() {
        var c = Clock()
        c.tick(after: 10)
        #expect(c.timer.secondsLeft == 20 * 60 - 10)
    }

    @Test func sleepAsLongAsABreakResets() {
        var c = Clock()
        c.run(seconds: 300)
        c.tick(after: 20)
        #expect(c.timer.secondsLeft == 20 * 60)
    }

    @Test func shortSleepCanTriggerBreak() {
        var c = Clock(TimerSettings(workMinutes: 1))
        c.run(seconds: 50)
        let events = c.tick(after: 15)
        #expect(events.contains(.breakStarted))
    }

    @Test func sleepDuringBreakEndsItOnWake() {
        var c = Clock()
        c.timer.startBreak(now: c.now)
        let events = c.tick(after: 3600)
        #expect(events == [.breakEnded(completed: true)])
    }

    @Test func noCountdownWhileLocked() {
        var c = Clock()
        c.timer.lock(now: c.now)
        c.run(seconds: 10)
        #expect(c.timer.secondsLeft == 20 * 60)
    }

    @Test func longLockResetsOnUnlock() {
        var c = Clock()
        c.run(seconds: 300)
        c.timer.lock(now: c.now)
        c.run(seconds: 25)
        c.timer.unlock(now: c.now)
        #expect(c.timer.secondsLeft == 20 * 60)
    }

    @Test func shortLockKeepsProgress() {
        var c = Clock()
        c.run(seconds: 300)
        c.timer.lock(now: c.now)
        c.run(seconds: 5)
        c.timer.unlock(now: c.now)
        #expect(c.timer.secondsLeft == 20 * 60 - 300)
    }

    @Test func unlockWithoutLockIsHarmless() {
        var c = Clock()
        c.run(seconds: 10)
        c.timer.unlock(now: c.now)
        #expect(c.timer.secondsLeft == 20 * 60 - 10)
    }
}

@Suite("Pause and snooze")
struct PauseSnoozeTests {
    @Test func pauseStopsCountdown() {
        var c = Clock()
        c.timer.pause(minutes: nil, now: c.now)
        c.run(seconds: 100)
        #expect(!c.timer.running)
        #expect(c.timer.secondsLeft == 20 * 60)
    }

    @Test func timedPauseAutoResumes() {
        var c = Clock()
        c.timer.pause(minutes: 30, now: c.now)
        c.tick(after: 29 * 60)
        #expect(!c.timer.running)
        let events = c.tick(after: 60)
        #expect(events == [.resumed])
        #expect(c.timer.running)
        #expect(c.timer.secondsLeft == 20 * 60)
    }

    @Test func indefinitePauseNeverResumes() {
        var c = Clock()
        c.timer.pause(minutes: nil, now: c.now)
        c.tick(after: 24 * 3600)
        #expect(!c.timer.running)
    }

    @Test func resumeResetsCountdown() {
        var c = Clock()
        c.run(seconds: 100)
        c.timer.pause(minutes: nil, now: c.now)
        c.timer.resume()
        #expect(c.timer.secondsLeft == 20 * 60)
        #expect(c.timer.pausedUntil == nil)
    }

    @Test func noBreakWhilePaused() {
        var c = Clock(TimerSettings(workMinutes: 1))
        c.timer.pause(minutes: nil, now: c.now)
        let events = c.run(seconds: 120)
        #expect(!events.contains(.breakStarted))
    }

    @Test func snoozeDuringBreakEndsItAndWaitsFiveMinutes() {
        var c = Clock()
        c.timer.startBreak(now: c.now)
        let cut = c.timer.snooze(minutes: 5)
        #expect(cut)
        #expect(!c.timer.onBreak)
        #expect(c.timer.secondsLeft == 300)
    }

    @Test func snoozeOutsideBreakJustDelays() {
        var c = Clock()
        let cut = c.timer.snooze(minutes: 5)
        #expect(!cut)
        #expect(c.timer.secondsLeft == 300)
    }
}

@Suite("Edge cases")
struct EdgeCaseTests {
    @Test func clockGoingBackwardsStillCounts() {
        var c = Clock()
        c.tick(after: -3600)
        #expect(c.timer.secondsLeft == 20 * 60 - 1)
    }

    @Test func settingsChangeAppliesOnReset() {
        var c = Clock()
        c.timer.settings.workMinutes = 30
        c.timer.resetWork()
        #expect(c.timer.secondsLeft == 30 * 60)
    }

    @Test(arguments: [(0, "0:00"), (5, "0:05"), (65, "1:05"), (1200, "20:00"), (-3, "0:00")])
    func labelFormat(seconds: Int, expected: String) {
        #expect(BreakTimer.format(seconds) == expected)
    }
}
