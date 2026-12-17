import Foundation
import CoreLocation

/// Reads a .gpx file: the track line (with elevation), its segments (often one per day),
/// and named waypoints.
enum GPX {
    struct Waypoint {
        var name: String
        var notes: String
        var symbol: String
        var coord: Coord
    }

    struct Track {
        var points: [Coord]
        var ele: [Double]            // same length as points, or empty when the file has no elevation
        var segmentStarts: [Int]     // index where each segment after the first begins
        var waypoints: [Waypoint]

        var ascent: Int? { ele.isEmpty ? nil : Int(Elevation.gainLoss(ele, along: points).up.rounded()) }
        var descent: Int? { ele.isEmpty ? nil : Int(Elevation.gainLoss(ele, along: points).down.rounded()) }
    }

    static func read(_ url: URL) -> Track? {
        guard let parser = XMLParser(contentsOf: url) else { return nil }
        let reader = Reader()
        parser.delegate = reader
        guard parser.parse() else { return nil }

        // Prefer the recorded track; fall back to a planned route.
        let useTrack = !reader.track.isEmpty
        let pts = useTrack ? reader.track : reader.route
        guard !pts.isEmpty || !reader.waypoints.isEmpty else { return nil }

        let allHaveEle = !pts.isEmpty && pts.allSatisfy { $0.ele != nil }
        return Track(points: pts.map { Coord(lat: $0.lat, lon: $0.lon) },
                     ele: allHaveEle ? pts.map { $0.ele! } : [],
                     segmentStarts: useTrack ? reader.segmentStarts.filter { $0 > 0 && $0 < pts.count } : [],
                     waypoints: reader.waypoints)
    }

    private struct Pt { var lat: Double; var lon: Double; var ele: Double? }

    private final class Reader: NSObject, XMLParserDelegate {
        var track: [Pt] = []
        var route: [Pt] = []
        var segmentStarts: [Int] = []
        var waypoints: [Waypoint] = []

        private var current: Pt?
        private var currentTag = ""
        private var wptName = "", wptDesc = "", wptSym = ""
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "trkpt" || name == "rtept" || name == "wpt",
               let lat = Double(attributes["lat"] ?? ""), let lon = Double(attributes["lon"] ?? "") {
                current = Pt(lat: lat, lon: lon)
                currentTag = name
                wptName = ""; wptDesc = ""; wptSym = ""
            }
            if name == "trkseg" { segmentStarts.append(track.count) }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if current != nil {
                switch name {
                case "ele": current?.ele = Double(value)
                case "name" where currentTag == "wpt": wptName = value
                case "desc" where currentTag == "wpt", "cmt" where currentTag == "wpt":
                    if wptDesc.isEmpty { wptDesc = value }
                case "sym" where currentTag == "wpt": wptSym = value
                default: break
                }
            }
            if name == currentTag, let p = current {
                switch name {
                case "trkpt": track.append(p)
                case "rtept": route.append(p)
                default:
                    waypoints.append(Waypoint(name: wptName, notes: wptDesc, symbol: wptSym,
                                              coord: Coord(lat: p.lat, lon: p.lon)))
                }
                current = nil
            }
            text = ""
        }
    }

    /// A best guess of what a waypoint is, from its name and symbol.
    static func guessKind(_ w: Waypoint) -> PointKind {
        let s = (w.name + " " + w.symbol + " " + w.notes).lowercased()
        func has(_ words: [String]) -> Bool { words.contains { s.contains($0) } }
        if has(["spring", "fountain", "source", "drinking", "burim", "kroi"]) { return .spring }
        if has(["lake", "liqen", "tarn"]) { return .lake }
        if has(["river", "lumi"]) { return .river }
        if has(["stream", "creek", "brook", "water"]) { return .stream }
        if has(["camp", "tent", "bivouac", "bivy"]) { return .campsite }
        if has(["hut", "shelter", "refuge", "cabin", "bothy"]) { return .hut }
        if has(["hotel", "hostel", "guest", "lodging", "inn"]) { return .hotel }
        if has(["pass", "qafa", "qafë", "col ", "saddle"]) { return .pass }
        if has(["summit", "peak", "maja", "top"]) { return .summit }
        if has(["finish", "trail end", "end of trail"]) { return .trailEnd }
        if has(["trailhead", "start", "parking"]) { return .trailhead }
        if has(["junction", "crossing", "intersection", "fork"]) { return .junction }
        if has(["view"]) { return .viewpoint }
        if has(["village", "town", "city"]) { return .town }
        if has(["bus"]) { return .busStop }
        if has(["train", "station"]) { return .trainStation }
        if has(["ferry", "boat"]) { return .ferry }
        if has(["airport"]) { return .airport }
        if has(["shop", "store", "market", "food"]) { return .grocery }
        return .viewpoint
    }
}

/// Elevation helpers.
enum Elevation {
    /// Total metres up and down along a line.
    /// Heights are read every 200 m along the trail and changes under 10 m are ignored:
    /// map height data is a coarse grid (and GPS height is jumpy), so reading every few metres
    /// adds up noise. Tested on a 17 km Theth trail: every 50 m gave +1,977 m, every 200 m +1,204 m,
    /// against a physical minimum of +1,044 m.
    static func gainLoss(_ ele: [Double], along line: [Coord]) -> (up: Double, down: Double) {
        guard ele.count == line.count, ele.count > 1 else { return gainLoss(ele) }
        return gainLoss(ele, km: cumulativeKm(line))
    }

    static func gainLoss(_ ele: [Double], km: [Double], spacingKm: Double = 0.2) -> (up: Double, down: Double) {
        guard ele.count == km.count, ele.count > 1 else { return gainLoss(ele) }
        var sampled: [Double] = [ele[0]]
        var lastIndex = 0
        for i in 1..<ele.count where km[i] - km[lastIndex] >= spacingKm {
            sampled.append(ele[i])
            lastIndex = i
        }
        if lastIndex != ele.count - 1 { sampled.append(ele[ele.count - 1]) } // always end at the end
        return gainLoss(sampled, threshold: 10)
    }

    /// Up and down for heights already spaced out; changes under `threshold` metres are ignored.
    static func gainLoss(_ ele: [Double], threshold: Double = 10) -> (up: Double, down: Double) {
        guard var ref = ele.first else { return (0, 0) }
        var up = 0.0, down = 0.0
        for e in ele.dropFirst() {
            let d = e - ref
            if d >= threshold { up += d; ref = e } else if d <= -threshold { down -= d; ref = e }
        }
        return (up, down)
    }

    /// Kilometres from the start for each point.
    static func cumulativeKm(_ pts: [Coord]) -> [Double] {
        var out: [Double] = [], total = 0.0
        for (i, p) in pts.enumerated() {
            if i > 0 {
                total += CLLocation(latitude: pts[i - 1].lat, longitude: pts[i - 1].lon)
                    .distance(from: CLLocation(latitude: p.lat, longitude: p.lon)) / 1000
            }
            out.append(total)
        }
        return out
    }

    /// Adds points along straight lines so there's one about every `stepKm`.
    static func densify(_ pts: [Coord], stepKm: Double = 0.1) -> [Coord] {
        guard pts.count > 1 else { return pts }
        var out: [Coord] = [pts[0]]
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let km = CLLocation(latitude: a.lat, longitude: a.lon).distance(from: CLLocation(latitude: b.lat, longitude: b.lon)) / 1000
            let n = max(1, Int(km / stepKm))
            for k in 1...n {
                let t = Double(k) / Double(n)
                out.append(Coord(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t))
            }
        }
        return out
    }

    /// Heights for a whole line. Sparse (hand-drawn) lines first get extra points every 100 m;
    /// long detailed lines are sampled (about 1,500 points) and filled in between.
    /// Returns the (possibly denser) line and one height per point, or nil if the lookup failed.
    static func heights(for track: [Coord], done: @escaping (([Coord], [Double])?) -> Void) {
        guard track.count > 1 else { return done(nil) }
        let line = track.count < 300 ? densify(track) : track
        // One height about every 100 m (at most 1,000 per line), filled in between
        let km = cumulativeKm(line)
        let spacing = max(0.1, (km.last ?? 0) / 1000)
        var idx = [0]
        for i in 1..<line.count where km[i] - km[idx.last!] >= spacing { idx.append(i) }
        if idx.last != line.count - 1 { idx.append(line.count - 1) }
        fetch(idx.map { line[$0] }) { h in
            guard let h else { return done(nil) }
            done((line, fill(h, at: idx, km: cumulativeKm(line))))
        }
    }

    /// Spreads heights known at some indices over every point, by distance along the line.
    static func fill(_ heights: [Double], at idx: [Int], km: [Double]) -> [Double] {
        guard let first = idx.first, idx.count == heights.count else { return [] }
        var out = [Double](repeating: heights[0], count: km.count)
        for j in 0..<idx.count - 1 {
            let a = idx[j], b = idx[j + 1]
            for i in a...b {
                let t = km[b] > km[a] ? (km[i] - km[a]) / (km[b] - km[a]) : 0
                out[i] = heights[j] + (heights[j + 1] - heights[j]) * t
            }
        }
        if let last = idx.last, last < km.count - 1 { for i in last..<km.count { out[i] = heights[heights.count - 1] } }
        _ = first
        return out
    }

    /// Looks up ground height for each point from Open-Meteo (free, no key), 100 points per request.
    /// Requests go one after another; if the service says "too many requests this minute",
    /// it waits a minute and tries again (twice at most).
    static func fetch(_ pts: [Coord], done: @escaping ([Double]?) -> Void) {
        let chunks = stride(from: 0, to: pts.count, by: 100).map { Array(pts[$0..<min($0 + 100, pts.count)]) }
        var results: [Double] = []

        func request(_ i: Int, retries: Int) {
            guard i < chunks.count else { return DispatchQueue.main.async { done(results) } }
            let chunk = chunks[i]
            let lats = chunk.map { String(format: "%.5f", $0.lat) }.joined(separator: ",")
            let lons = chunk.map { String(format: "%.5f", $0.lon) }.joined(separator: ",")
            let url = URL(string: "https://api.open-meteo.com/v1/elevation?latitude=\(lats)&longitude=\(lons)")!
            URLSession.shared.dataTask(with: url) { data, _, _ in
                let obj = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                if let e = obj?["elevation"] as? [Double], e.count == chunk.count {
                    results += e
                    request(i + 1, retries: retries)
                } else if retries > 0 {
                    DispatchQueue.global().asyncAfter(deadline: .now() + 61) { request(i, retries: retries - 1) }
                } else {
                    DispatchQueue.main.async { done(nil) }
                }
            }.resume()
        }
        request(0, retries: 2)
    }
}
