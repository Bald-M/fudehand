import Foundation

public enum TimerDirection: String, Sendable, CaseIterable { case up, down }

public enum TimerFormat: String, Sendable, CaseIterable {
    case minutesSeconds = "mm:ss", hoursMinutesSeconds = "hh:mm:ss", hundredths = "mm:ss.SS"
}

/// A text layer's timer: the time it shows during playback instead of its text, counting up or down. Editing and snapshots show
/// the layer's own text.
public struct TextTimer: Hashable, Sendable {
    public var direction: TimerDirection
    /// Seconds it starts from; above 0 when it counts down.
    public var from: Double
    public var format: TimerFormat
    public var start: AnimationStart

    public init(direction: TimerDirection, from: Double = 0, format: TimerFormat = .minutesSeconds, start: AnimationStart = .appear) {
        self.direction = direction; self.from = from; self.format = format; self.start = start
    }

    /// 99:59:59.
    public static let maximumSeconds = 359_999.0

    /// The time after it has run for `elapsed` seconds; a countdown stops at 0.
    public func seconds(at elapsed: Double) -> Double {
        direction == .up ? from + max(elapsed, 0) : max(from - max(elapsed, 0), 0)
    }

    /// How many seconds it runs before it ends; nil when it counts up and never does.
    public var duration: Double? { direction == .down ? from : nil }

    /// Units shown: whole seconds, or hundredths. Counting down rounds up, so a whole unit shows before it is gone, and 0 only
    /// at the end; the slack keeps a wake-up a hair early or a binary fraction from showing the unit before.
    private func units(at elapsed: Double) -> Int {
        let value = seconds(at: elapsed) * (format == .hundredths ? 100 : 1)
        return Int(direction == .up ? (value + 1e-6).rounded(.down) : (value - 1e-6).rounded(.up))
    }

    public func text(at elapsed: Double) -> String {
        let units = units(at: elapsed)
        switch format {
        case .minutesSeconds: return String(format: "%02d:%02d", units / 60, units % 60)
        case .hoursMinutesSeconds: return String(format: "%02d:%02d:%02d", units / 3600, units / 60 % 60, units % 60)
        case .hundredths: return String(format: "%02d:%02d.%02d", units / 6000, units / 100 % 60, units % 100)
        }
    }

    /// When the text next changes, in seconds it has run; nil when a countdown is over. Hundredths change at the display's pace,
    /// 60 times a second.
    public func nextChange(after elapsed: Double) -> Double? {
        if let duration, elapsed >= duration { return nil }
        if format == .hundredths { return min(elapsed + 1.0 / 60, duration ?? .infinity) }
        let units = Double(units(at: elapsed))
        return direction == .up ? units + 1 - from : from - (units - 1)
    }
}

/// A layer turning with a timer in playback, like a clock hand, about its center: clockwise by the time the timer shows.
public struct TimerRotation: Equatable, Sendable {
    /// The id of the text layer with the timer.
    public var timer: String
    public var secondsPerTurn: Double

    public static let minimumSecondsPerTurn = 0.01

    public init(timer: String, secondsPerTurn: Double = 60) { self.timer = timer; self.secondsPerTurn = secondsPerTurn }

    /// The rotation with its timer replaced by `map`; nil when that returns nil.
    func retargeted(_ map: (String) -> String?) -> TimerRotation? {
        map(timer).map { TimerRotation(timer: $0, secondsPerTurn: secondsPerTurn) }
    }
}

/// What an action does to timers. Starting runs one from its start value, whatever it was doing; resetting stops it there.
public enum TimerAction: String, Sendable, CaseIterable {
    case start = "start-timer", pause = "pause-timer", resume = "resume-timer", reset = "reset-timer"
}

/// A timer on show in playback. Its time is the time run since `since` added to what it had run before, so late wake-ups do not
/// add up.
public struct TimerRun: Equatable, Sendable {
    public let timer: TextTimer
    /// Seconds it had run before `since`.
    public var elapsed = 0.0
    /// When it last started running, on the window's clock, maybe ahead (after a transition); nil while it stands still.
    public var since: Double?
    /// The top-level frame on show holding it.
    public let frame: String

    public init(timer: TextTimer, elapsed: Double = 0, since: Double? = nil, frame: String) {
        self.timer = timer; self.elapsed = elapsed; self.since = since; self.frame = frame
    }

    public var isRunning: Bool { since != nil }

    public func elapsed(at now: Double) -> Double { elapsed + (since.map { max(now - $0, 0) } ?? 0) }

    public func paused(at now: Double) -> TimerRun { TimerRun(timer: timer, elapsed: elapsed(at: now), frame: frame) }

    /// When it ends, on the window's clock; nil when it counts up or stands still.
    var end: Double? {
        guard let since, let duration = timer.duration else { return nil }
        return since + duration - elapsed
    }

    /// When its text next changes, on the window's clock.
    func nextChange(after now: Double) -> Double? {
        guard let since else { return nil }
        return timer.nextChange(after: elapsed(at: now)).map { since + $0 - elapsed }
    }
}

/// A layer on show that turns with a timer.
public struct TimerHand: Equatable, Sendable {
    public let run: TimerRun
    public let secondsPerTurn: Double
    public init(run: TimerRun, secondsPerTurn: Double) { self.run = run; self.secondsPerTurn = secondsPerTurn }

    /// Radians clockwise.
    public func angle(at now: Double) -> Double { run.timer.seconds(at: run.elapsed(at: now)) / secondsPerTurn * 2 * .pi }
}
