import Foundation

/// Everything entered in the hike pages, before it becomes a TripSection.
struct HikeDraft {
    var name = ""
    var notes = ""

    /// Getting there: stop, leg, stop, leg, stop… (starts and ends with a stop)
    var approach: [Step] = [
        Step(kind: .stop, role: .regionTown),
        Step(kind: .leg, mode: .bus),
        Step(kind: .stop, role: .trailhead),
    ]

    /// The whole trail line, and the height of each point (empty if unknown).
    var track: [Coord] = [] { didSet { cumKm = Elevation.cumulativeKm(track) } }
    var ele: [Double] = []
    private(set) var cumKm: [Double] = []
    var gpxName: String?

    /// Track indices where days 1…n-1 end (the last day ends at the end of the track).
    private(set) var dayEnds: [Int] = []
    var days: [DayDraft] = [DayDraft(), DayDraft(), DayDraft()]

    /// Getting back: stop (end of trail), leg, stop…
    var back: [Step] = [
        Step(kind: .stop, role: .exit),
        Step(kind: .leg, mode: .bus),
        Step(kind: .stop, role: .regionTown),
    ]

    var waypoints: [WaypointDraft] = []

    /// A fixed id so the map can treat the whole drawn line as one selected leg.
    let trackLegID = UUID()

    // MARK: Loading a GPX

    mutating func load(_ gpx: GPX.Track, fileName: String) {
        gpxName = fileName
        track = gpx.points
        ele = gpx.ele
        waypoints = gpx.waypoints.map {
            WaypointDraft(kind: GPX.guessKind($0), name: $0.name, notes: $0.notes, coord: $0.coord)
        }
        if !gpx.segmentStarts.isEmpty {
            // One segment per day: each segment ends just before the next begins
            setDayEnds(gpx.segmentStarts.map { $0 - 1 })
        } else {
            splitEvenly(into: days.count)
        }
        if name.isEmpty { name = (fileName as NSString).deletingPathExtension }
    }

    // MARK: Days

    var totalKm: Double { cumKm.last ?? 0 }

    mutating func setDayEnds(_ ends: [Int]) {
        let valid = Set(ends.filter { $0 > 0 && $0 < track.count - 1 }).sorted()
        dayEnds = valid
        let count = valid.count + 1
        if days.count < count { days += (days.count..<count).map { _ in DayDraft() } }
        if days.count > count { days.removeLast(days.count - count) }
    }

    /// Without a track, the number of days is just chosen.
    mutating func setDayCount(_ n: Int) {
        guard n >= 1 else { return }
        if track.count > 1 { splitEvenly(into: n); return }
        if days.count < n { days += (days.count..<n).map { _ in DayDraft() } }
        if days.count > n { days.removeLast(days.count - n) }
    }

    /// Splits the track into days of about equal distance.
    mutating func splitEvenly(into n: Int) {
        guard track.count > 2, n > 1 else { setDayEnds([]); days = Array(days.prefix(max(1, n))); return }
        let ends = (1..<n).map { k -> Int in
            let target = totalKm * Double(k) / Double(n)
            return cumKm.firstIndex { $0 >= target } ?? track.count - 2
        }
        setDayEnds(ends)
    }

    /// Adds a day end near this track index, or removes one already close to it.
    mutating func toggleDayEnd(near index: Int) {
        if let existing = dayEnds.first(where: { abs(cumKm[$0] - cumKm[index]) < max(0.3, totalKm * 0.01) }) {
            setDayEnds(dayEnds.filter { $0 != existing })
        } else {
            setDayEnds(dayEnds + [index])
        }
    }

    func dayRange(_ d: Int) -> ClosedRange<Int>? {
        guard track.count > 1 else { return nil }
        let start = d == 0 ? 0 : dayEnds[d - 1]
        let end = d < dayEnds.count ? dayEnds[d] : track.count - 1
        return start...end
    }

    func dayRoute(_ d: Int) -> [Coord] { dayRange(d).map { Array(track[$0]) } ?? [] }
    func dayEle(_ d: Int) -> [Double] { (dayRange(d)).flatMap { ele.isEmpty ? nil : Array(ele[$0]) } ?? [] }

    func dayKm(_ d: Int) -> Double? { dayRange(d).map { cumKm[$0.upperBound] - cumKm[$0.lowerBound] } }

    func dayClimb(_ d: Int) -> (up: Int, down: Int)? {
        let e = dayEle(d)
        guard e.count > 1 else { return nil }
        let g = Elevation.gainLoss(e, along: dayRoute(d))
        return (Int(g.up.rounded()), Int(g.down.rounded()))
    }

    /// Nearest track point to a clicked spot.
    func nearestIndex(to c: Coord) -> Int? {
        guard !track.isEmpty else { return nil }
        let k = cos(c.lat * .pi / 180)
        return track.indices.min { a, b in
            let da = pow(track[a].lat - c.lat, 2) + pow((track[a].lon - c.lon) * k, 2)
            let db = pow(track[b].lat - c.lat, 2) + pow((track[b].lon - c.lon) * k, 2)
            return da < db
        }
    }

    // MARK: Turning the draft into a hike

    func makeSection() -> TripSection {
        var steps = approach
        if let i = steps.indices.last, steps[i].coord == nil, let first = track.first { steps[i].coord = first }

        for d in days.indices {
            var leg = Step(kind: .leg, mode: .hike)
            leg.name = days[d].name
            leg.terrain = days[d].terrain
            leg.notes = days[d].notes
            leg.links = days[d].links
            leg.route = dayRoute(d)
            let e = dayEle(d)
            leg.routeEle = e.isEmpty ? nil : e
            if let c = dayClimb(d) { leg.ascent = c.up; leg.descent = c.down }
            if track.count < 2, let km = days[d].manualKm { leg.distanceOverride = km }
            steps.append(leg)

            if d < days.count - 1 {
                var stop = Step(kind: .stop, role: .sleep)
                stop.name = days[d].sleepName
                stop.notes = days[d].sleepNotes
                stop.coord = days[d].sleepCoord ?? leg.route.last
                steps.append(stop)
            }
        }

        var backSteps = back
        if !backSteps.isEmpty, backSteps[0].coord == nil, let last = track.last { backSteps[0].coord = last }
        steps += backSteps

        var sec = TripSection(name: name, kind: .hike, notes: notes)
        sec.steps = steps
        sec.points = waypoints.filter(\.include).map {
            MapPoint(kind: $0.kind, name: $0.name, coord: $0.coord, notes: $0.notes)
        }
        sec.sortPointsAlongTrail() // points from a GPX start in walking order
        return sec
    }
}

struct DayDraft {
    var name = ""
    var terrain = ""
    var notes = ""
    var sleepName = ""
    var sleepNotes = ""
    var sleepCoord: Coord?
    var manualKm: Double?   // only used when there's no route line
    var links: [WebLink] = []
}

struct WaypointDraft: Identifiable {
    var id = UUID()
    var include = true
    var kind: PointKind
    var name: String
    var notes: String
    var coord: Coord
}
