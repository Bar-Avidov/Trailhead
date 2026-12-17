import Foundation

/// Builds a hike's route from its numbered points: follows hiking paths between them
/// (BRouter, free, using OpenStreetMap trails and its own height data), from the trailhead
/// to the trail finish. Every Sleep point (campsite, hut, hotel) ends a day.
enum RouteFromPoints {
    struct Plan {
        var days: [[MapPoint]]   // points of each day, first and last are the day's ends
    }

    enum Problem: LocalizedError {
        case tooFewPoints, finishBeforeTrailhead, routingFailed(String)
        var errorDescription: String? {
            switch self {
            case .tooFewPoints: "Add at least two points (ideally a trailhead and a trail finish)."
            case .finishBeforeTrailhead: "The trail finish comes before the trailhead in your list. Drag them into order."
            case .routingFailed(let s): "Couldn't find a path between \(s). Move one of the points closer to a trail, or try again."
            }
        }
    }

    /// Which points take part and how they split into days (uses your order in the points list).
    static func plan(_ section: TripSection) throws -> Plan {
        let pts = section.points
        let start = pts.firstIndex { $0.kind == .trailhead } ?? 0
        let end = pts.firstIndex { $0.kind == .trailEnd } ?? pts.count - 1
        guard end > start else { throw pts.count < 2 ? Problem.tooFewPoints : Problem.finishBeforeTrailhead }
        let walk = Array(pts[start...end])

        var days: [[MapPoint]] = [[walk[0]]]
        for (i, p) in walk.enumerated().dropFirst() {
            days[days.count - 1].append(p)
            if p.kind.group == .sleep && i < walk.count - 1 { days.append([p]) } // a night: next day starts here
        }
        return Plan(days: days)
    }

    /// Routes each day and returns the new steps (trailhead, day, sleep spot, day, …, trail finish).
    static func build(_ section: TripSection, done: @escaping (Result<[Step], Error>) -> Void) {
        let plan: Plan
        do { plan = try RouteFromPoints.plan(section) } catch { return done(.failure(error)) }

        var legs: [(route: [Coord], ele: [Double])] = []
        func next(_ d: Int) {
            guard d < plan.days.count else {
                return DispatchQueue.main.async { done(.success(makeSteps(plan, legs))) }
            }
            route(plan.days[d].map(\.coord), retries: 2) { result in
                guard let r = result else {
                    let a = plan.days[d].first!.displayName, b = plan.days[d].last!.displayName
                    return DispatchQueue.main.async { done(.failure(Problem.routingFailed("\(a) and \(b) (day \(d + 1))"))) }
                }
                legs.append(r)
                next(d + 1)
            }
        }
        next(0)
    }

    private static func makeSteps(_ plan: Plan, _ legs: [(route: [Coord], ele: [Double])]) -> [Step] {
        let first = plan.days[0][0]
        var steps = [Step(kind: .stop, name: first.name, role: .trailhead, coord: first.coord)]
        for (d, leg) in legs.enumerated() {
            var s = Step(kind: .leg, mode: .hike)
            s.route = leg.route
            s.routeEle = leg.ele.count == leg.route.count ? leg.ele : nil
            if let e = s.routeEle {
                let g = Elevation.gainLoss(e, along: leg.route)
                s.ascent = Int(g.up.rounded()); s.descent = Int(g.down.rounded())
            }
            steps.append(s)
            let endPoint = plan.days[d].last!
            let isLast = d == legs.count - 1
            steps.append(Step(kind: .stop, name: endPoint.name.isEmpty ? endPoint.kind.title : endPoint.name,
                              role: isLast ? .exit : .sleep, coord: endPoint.coord))
        }
        return steps
    }

    /// Puts the new hiking part into the section, keeping any transport before and after it.
    static func apply(_ newSteps: [Step], to section: inout TripSection) {
        let old = section.steps
        guard let firstHike = old.firstIndex(where: \.isHike), let lastHike = old.lastIndex(where: \.isHike) else {
            section.steps = old + newSteps
            return
        }
        var before = Array(old[..<firstHike])
        if before.last?.kind == .stop { before.removeLast() }          // replaced by the trailhead
        var after = Array(old[(lastHike + 1)...])
        if after.first?.kind == .stop { after.removeFirst() }          // replaced by the trail finish
        section.steps = before + newSteps + after
    }

    // MARK: BRouter

    /// One request through all of a day's points. Returns the line and its heights.
    private static func route(_ pts: [Coord], retries: Int, done: @escaping (([Coord], [Double])?) -> Void) {
        let lonlats = pts.map { String(format: "%.6f,%.6f", $0.lon, $0.lat) }.joined(separator: "|")
        let urlString = "https://brouter.de/brouter?lonlats=\(lonlats)&profile=hiking-mountain&alternativeidx=0&format=geojson"
        guard let url = URL(string: urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? urlString) else {
            return done(nil)
        }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.setValue("Trailhead/1.0 (personal trip planner, macOS)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            if ok, let data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let feature = (obj["features"] as? [[String: Any]])?.first,
               let coords = (feature["geometry"] as? [String: Any])?["coordinates"] as? [[Double]], coords.count > 1 {
                let line = coords.map { Coord(lat: $0[1], lon: $0[0]) }
                let ele = coords.compactMap { $0.count > 2 ? $0[2] : nil }
                return done((line, ele))
            }
            if retries > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { route(pts, retries: retries - 1, done: done) }
            } else {
                done(nil)
            }
        }.resume()
    }
}
