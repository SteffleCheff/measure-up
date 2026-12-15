import SwiftUI

extension Animation {
    /// The spring a value settles with after a finger lets go of it: it starts at the speed the finger had, so a fling
    /// carries on without a stop between following the finger and settling.
    ///
    /// `velocity` is in units of the value per second; the spring wants it as a share of the way still to go.
    static func settle(from value: CGFloat, to target: CGFloat, velocity: CGFloat, duration: TimeInterval, bounce: Double = 0) -> Animation {
        let distance = target - value
        // Almost there already: a relative speed would blow up, and there is nothing left to carry.
        guard abs(distance) > 0.001 else { return .spring(duration: duration, bounce: bounce) }
        // Capped, so a quick flick over a short way still reads as a settle and not a cut.
        let relative = min(max(velocity / distance, -6), 6)
        return .interpolatingSpring(duration: duration, bounce: bounce, initialVelocity: relative)
    }
}
