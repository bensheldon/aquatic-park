import Foundation

/// How far the current tab's arrow tips, to show where the current is in its cycle. It follows the
/// change in speed: level at slack and at the peak, tipped up 45° halfway from slack to the peak
/// (building fastest), and down 45° halfway from the peak to the next slack (slowing fastest):
/// 45° × sin(π × the fraction of the way between the events either side). The real event times are
/// used, so an early or late peak still lands level.
enum CurrentTilt {
    /// Where `t` is in the current's cycle, decided by the next event: a max next means building
    /// toward it, a slack next means dying toward it. After the last event, by the last: a slack
    /// before means building, a max before means dying. Also how far through that stretch (0 to 1),
    /// and its peak (the max it's building to or dying from), if known. Where only one event is
    /// known, how far through is measured with the typical gap between events.
    struct Stretch { var building: Bool; var fraction: Double; var peak: Event? }

    static func stretch(at t: Date, events: [Event]) -> Stretch? {
        let e = events.sorted { $0.t < $1.t }
        guard let first = e.first, let last = e.last else { return nil }
        let gap = e.count > 1 ? last.t.timeIntervalSince(first.t) / Double(e.count - 1) : 3 * 3600
        func f(_ dt: TimeInterval) -> Double { min(1, max(0, dt / gap)) }
        guard let i = e.firstIndex(where: { $0.t > t }) else {
            // After the last event: leaving it.
            let building = last.type == "slack"
            return Stretch(building: building, fraction: f(t.timeIntervalSince(last.t)), peak: building ? nil : last)
        }
        let next = e[i], prev = i > 0 ? e[i - 1] : nil
        let building = next.type != "slack"
        let fraction = prev.map { t.timeIntervalSince($0.t) / next.t.timeIntervalSince($0.t) } ?? 1 - f(next.t.timeIntervalSince(t))
        return Stretch(building: building, fraction: fraction, peak: building ? next : prev)
    }

    static func degrees(at t: Date, events: [Event]) -> Double {
        guard let s = stretch(at: t, events: events) else { return 0 }
        // Building: tip up. Dying: tip down.
        return (s.building ? 1 : -1) * 45 * sin(.pi * s.fraction)
    }

    /// "Building" between a slack and the next peak, "Dying" between a peak and the next slack (the
    /// same split as the tilt). Nil without events.
    static func trend(at t: Date, events: [Event]) -> String? {
        stretch(at: t, events: events).map { $0.building ? "Building" : "Dying" }
    }

    /// "Building flood", "Max flood" or "Dying flood" (ebb likewise). Max while the speed is within
    /// 5% of this cycle's peak, so a flat, slow peak stays "Max" longer, as it feels in the water.
    /// Nil without events.
    static func kind(speed v: Double, at t: Date, events: [Event]) -> String? {
        guard let s = stretch(at: t, events: events) else { return nil }
        let dir = v >= 0 ? "flood" : "ebb"
        if let peak = s.peak.map({ abs($0.v) }), peak > 0, abs(v) >= peak * 0.95 { return "Max \(dir)" }
        return "\(s.building ? "Building" : "Dying") \(dir)"
    }

    /// "building flood" or "slack", to follow the speed, as in "2.3 kt building flood".
    static func kindAfterSpeed(_ v: Double, at t: Date, events: [Event]) -> String {
        if abs(v) < Glance.slack { return "slack" }
        return (kind(speed: v, at: t, events: events) ?? (v >= 0 ? "Flood" : "Ebb")).lowercased()
    }

    /// "flood", "ebb" or "slack", to follow the speed on a Bay map station's card.
    static func stationKind(knots: Double, flood: Bool) -> String { knots < 0.15 ? "slack" : flood ? "flood" : "ebb" }

    /// The shaft's share of its full length: the speed as a share of this cycle's peak, from 0.3
    /// near slack to 1 at the peak, so "just turned" (short) and "at the peak" (long) look different
    /// even though both are level.
    static func length(speed v: Double, at t: Date, events: [Event]) -> Double {
        guard let peak = stretch(at: t, events: events)?.peak.map({ abs($0.v) }), peak > 0 else { return 1 }
        return 0.3 + 0.7 * min(1, abs(v) / peak)
    }
}
