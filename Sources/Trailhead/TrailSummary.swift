import Foundation

/// Distance, climb and walking time between the landmarks of a hike, day by day.
///
/// Walking time follows DIN 33466 (the rule behind German, Austrian and Swiss trail signs):
///   - flat:  4 km per hour
///   - up:    300 m per hour
///   - down:  500 m per hour
///   time = the larger of (flat time, up+down time) + half of the smaller one.
/// Breaks are not included. A personal pace factor scales the result (1.2 = 20% slower).
enum TrailSummary {
    struct Segment: Identifiable {
        let id = UUID()
        var from: String
        var to: String
        var toKind: PointKind?
        var startKm: Double      // from the start of the day
        var km: Double
        var up: Double?
        var down: Double?
        var hours: Double
    }

    struct Day: Identifiable {
        var id: Int { number }
        var number: Int
        var name: String
        var segments: [Segment]
        var km: Double
        var up: Double?
        var down: Double?
        var hours: Double
        var profileKm: [Double]
        var profileEle: [Double]
        var markers: [(km: Double, name: String, kind: PointKind)]
    }

    /// Points further than this from the trail don't split it (a town down the valley, say).
    static let maxOffTrailKm = 1.0

    static func hours(km: Double, up: Double?, down: Double?, pace: Double) -> Double {
        let flat = km / 4
        let vertical = (up ?? 0) / 300 + (down ?? 0) / 500
        return (max(flat, vertical) + min(flat, vertical) / 2) * pace
    }

    /// The whole summary: days plus where the hike is measured from and to.
    struct Report {
        var days: [Day]
        var start: String?      // trailhead name, when one is used
        var end: String?        // trail finish name, when one is used
        var notes: [String]
    }

    static func build(_ section: TripSection, pace: Double) -> [Day] { report(section, pace: pace).days }

    /// Measures from the trailhead to the trail finish when they're set (and on the trail);
    /// otherwise from the start to the end of the route. Parts outside are left out.
    static func report(_ section: TripSection, pace: Double) -> Report {
        let placed = section.orderedPoints()
        let totalPoints = section.steps.filter(\.isHike).map(\.route.count).reduce(0, +)
        var notes: [String] = []

        // Where the hike starts and ends along the whole trail line
        func anchor(_ kind: PointKind) -> PlacedPoint? {
            guard totalPoints > 1 else { return nil } // no route yet: nothing to measure along
            guard let p = placed.first(where: { $0.point.kind == kind }) else {
                notes.append(kind == .trailhead ? "No trailhead set: measured from the start of the route."
                                                : "No trail finish set: measured to the end of the route.")
                return nil
            }
            guard p.trailIndex != nil, p.offTrailKm <= maxOffTrailKm else {
                notes.append(String(format: "The %@ “%@” is %.1f km from the route, so it isn't used.",
                                    kind.title.lowercased(), p.point.displayName, p.offTrailKm))
                return nil
            }
            return p
        }
        var head = anchor(.trailhead), finish = anchor(.trailEnd)
        if let h = head?.trailIndex, let f = finish?.trailIndex, f <= h {
            notes.append("The trail finish comes before the trailhead along the route, so it isn't used. Is the route drawn the other way round?")
            finish = nil
        }
        let startG = head?.trailIndex ?? 0
        let endG = finish?.trailIndex ?? max(0, totalPoints - 1)

        var days: [Day] = []
        var globalStart = 0
        var dayNumber = 0

        for (i, step) in section.steps.enumerated() where step.isHike {
            dayNumber += 1
            let line = step.route
            defer { globalStart += line.count }
            guard line.count > 1 else {
                // No route line: one segment using the typed distance, if any
                let km = step.distanceKm ?? 0
                let up = step.ascent.map(Double.init), down = step.descent.map(Double.init)
                let seg = Segment(from: before(i, section), to: after(i, section), toKind: nil,
                                  startKm: 0, km: km, up: up, down: down, hours: hours(km: km, up: up, down: down, pace: pace))
                days.append(Day(number: dayNumber, name: section.label(of: step), segments: km > 0 ? [seg] : [],
                                km: km, up: up, down: down, hours: seg.hours, profileKm: [], profileEle: [], markers: []))
                continue
            }

            // The part of this day between trailhead and trail finish
            let gs = globalStart, ge = globalStart + line.count - 1
            let lo = max(startG, gs), hi = min(endG, ge)
            guard lo < hi else { continue } // this day is wholly before the trailhead or after the finish
            let a0 = lo - gs, b0 = hi - gs
            let startsHere = head != nil && startG >= gs && startG <= ge
            let endsHere = finish != nil && endG >= gs && endG <= ge

            let ele = step.routeEle.flatMap { $0.count == line.count ? $0 : nil }
            let cum = Elevation.cumulativeKm(line)

            // Landmarks inside that part, in walking order (trailhead and finish are the ends)
            let stops = placed
                .filter { $0.day == dayNumber && $0.offTrailKm <= maxOffTrailKm && $0.trailIndex != nil
                          && !$0.point.kind.onlyOnePerHike }
                .map { (index: $0.trailIndex! - gs, point: $0.point) }
                .filter { $0.index > a0 && $0.index < b0 }
                // a point right at the start or end of the day is that boundary (e.g. last night's campsite)
                .filter { cum[$0.index] - cum[a0] > 0.05 && cum[b0] - cum[$0.index] > 0.05 }
                .sorted { $0.index < $1.index }

            var marks: [(index: Int, name: String, kind: PointKind?)] = [
                (a0, startsHere ? head!.point.displayName : before(i, section), startsHere ? .trailhead : nil)
            ]
            for s in stops { marks.append((s.index, s.point.displayName, s.point.kind)) }
            marks.append((b0, endsHere ? finish!.point.displayName : after(i, section), endsHere ? .trailEnd : nil))

            var segments: [Segment] = []
            for k in 1..<marks.count {
                let a = marks[k - 1].index, b = marks[k].index
                guard b > a else { continue }
                let km = cum[b] - cum[a]
                var up: Double?, down: Double?
                if let ele {
                    let g = Elevation.gainLoss(Array(ele[a...b]), km: Array(cum[a...b]))
                    up = g.up; down = g.down
                }
                segments.append(Segment(from: marks[k - 1].name, to: marks[k].name, toKind: marks[k].kind,
                                        startKm: cum[a] - cum[a0], km: km, up: up, down: down,
                                        hours: hours(km: km, up: up, down: down, pace: pace)))
            }

            let partKm = Array(cum[a0...b0]).map { $0 - cum[a0] }
            let partEle = ele.map { Array($0[a0...b0]) }
            let total = partEle.map { Elevation.gainLoss($0, km: partKm) }
            var markers = stops.map { (km: cum[$0.index] - cum[a0], name: $0.point.displayName, kind: $0.point.kind) }
            if startsHere { markers.insert((0, head!.point.displayName, .trailhead), at: 0) }
            if endsHere { markers.append((partKm.last ?? 0, finish!.point.displayName, .trailEnd)) }

            days.append(Day(
                number: dayNumber,
                name: section.label(of: step),
                segments: segments,
                km: partKm.last ?? 0,
                up: total?.up, down: total?.down,
                hours: segments.map(\.hours).reduce(0, +),
                profileKm: partEle == nil ? [] : partKm,
                profileEle: partEle ?? [],
                markers: markers))
        }
        return Report(days: days, start: head?.point.displayName, end: finish?.point.displayName, notes: notes)
    }

    /// Name of the stop before / after a hiking day in the chain.
    private static func before(_ i: Int, _ s: TripSection) -> String {
        i > 0 && s.steps[i - 1].kind == .stop ? s.label(of: s.steps[i - 1]) : "Start"
    }
    private static func after(_ i: Int, _ s: TripSection) -> String {
        i + 1 < s.steps.count && s.steps[i + 1].kind == .stop ? s.label(of: s.steps[i + 1]) : "End of day"
    }

    static func timeText(_ h: Double) -> String {
        let m = Int((h * 60).rounded())
        return m < 60 ? "\(m) min" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }
}
