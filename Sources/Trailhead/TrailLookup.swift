import Foundation
import MapKit
import SwiftUI

/// A marked hiking route from OpenStreetMap (through the Waymarked Trails service).
struct TrailInfo: Identifiable, Hashable {
    let id: Int
    var ref: String?          // the route's own number, e.g. "P08"
    var name: String?
    var network: String?      // iwn / nwn / rwn / lwn
    var operatorName: String?
    var lengthKm: Double?
    var from: String?
    var to: String?
    var website: String?
    var description: String?
    var colour: String?

    var title: String {
        switch (ref, name) {
        case let (r?, n?): "\(r) · \(n)"
        case let (r?, nil): "Route \(r)"
        case let (nil, n?): n
        default: "Unnamed marked route"
        }
    }

    var level: TrailLevel? { network.flatMap(TrailLevel.init(network:)) }

    var pageURL: URL? { URL(string: "https://hiking.waymarkedtrails.org/#route?id=\(id)") }
}

/// The four route levels and their colours on the trails layer.
enum TrailLevel: CaseIterable {
    case international, national, regional, local

    init?(network: String) {
        switch network.lowercased() {
        case "iwn", "int": self = .international
        case "nwn", "nat": self = .national
        case "rwn", "reg": self = .regional
        case "lwn", "loc": self = .local
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .international: "International"
        case .national: "National"
        case .regional: "Regional"
        case .local: "Local"
        }
    }

    var color: Color {
        switch self {
        case .international: Color(red: 0.85, green: 0.10, blue: 0.10)
        case .national: Color(red: 0.10, green: 0.30, blue: 0.85)
        case .regional: Color(red: 0.95, green: 0.55, blue: 0.05)
        case .local: Color(red: 0.55, green: 0.15, blue: 0.65)
        }
    }
}

enum TrailLookup {
    private static let base = "https://hiking.waymarkedtrails.org/api/v1"

    /// Finds marked routes within a small box around a clicked point.
    static func routes(near a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D,
                       done: @escaping ([TrailInfo]) -> Void) {
        // The service wants web-map (mercator) metres
        func merc(_ c: CLLocationCoordinate2D) -> (Double, Double) {
            let r = 20037508.34
            return (c.longitude * r / 180, log(tan((90 + c.latitude) * .pi / 360)) * r / .pi)
        }
        let p = merc(a), q = merc(b)
        let bbox = String(format: "%.0f,%.0f,%.0f,%.0f", min(p.0, q.0), min(p.1, q.1), max(p.0, q.0), max(p.1, q.1))
        get("\(base)/list/by_area?bbox=\(bbox)&limit=8") { json in
            let ids = ((json?["results"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? Int }
            guard !ids.isEmpty else { return DispatchQueue.main.async { done([]) } }

            // Fetch full details for each route
            let group = DispatchGroup()
            var found: [Int: TrailInfo] = [:]
            let lock = NSLock()
            for id in ids {
                group.enter()
                get("\(base)/details/relation/\(id)") { d in
                    defer { group.leave() }
                    guard let d else { return }
                    let tags = d["tags"] as? [String: String] ?? [:]
                    let length = (d["official_length"] as? Double) ?? (d["mapped_length"] as? Double)
                    let info = TrailInfo(
                        id: id,
                        ref: tags["ref"],
                        name: tags["name:en"] ?? tags["name"],
                        network: tags["network"] ?? (d["group"] as? String),
                        operatorName: tags["operator"],
                        lengthKm: length.map { $0 / 1000 } ?? tags["distance"].flatMap(Double.init),
                        from: tags["from"],
                        to: tags["to"],
                        website: tags["website"] ?? tags["url"],
                        description: tags["description:en"] ?? tags["description"],
                        colour: tags["colour"])
                    lock.lock(); found[id] = info; lock.unlock()
                }
            }
            group.notify(queue: .main) {
                done(ids.compactMap { found[$0] }) // keep the service's order (most important first)
            }
        }
    }

    /// Searches marked routes by name (e.g. "Theth", "Peaks of the Balkans").
    static func search(_ query: String, done: @escaping ([TrailInfo]) -> Void) {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        get("\(base)/list/search?query=\(q)&limit=20") { json in
            let list = (json?["results"] as? [[String: Any]]) ?? []
            let found = list.compactMap { r -> TrailInfo? in
                guard let id = r["id"] as? Int else { return nil }
                return TrailInfo(id: id, ref: r["ref"] as? String, name: r["name"] as? String,
                                 network: r["group"] as? String)
            }
            DispatchQueue.main.async { done(found) }
        }
    }

    /// The full line of a route, start to end, as map coordinates.
    /// A route can be made of several separate pieces (variants); pieces that join up are chained,
    /// the rest are left out so there are no straight jumps across the map.
    static func geometry(_ id: Int, done: @escaping ([Coord]) -> Void) {
        get("\(base)/details/relation/\(id)") { d in
            var pieces: [[Coord]] = []
            if let route = d?["route"] as? [String: Any] { collect(route, into: &pieces) }
            let line = chain(pieces)
            DispatchQueue.main.async { done(line) }
        }
    }

    /// Collects one continuous line per "linear" part (ways already run in route order).
    private static func collect(_ node: [String: Any], into pieces: inout [[Coord]]) {
        if let ways = node["ways"] as? [[String: Any]] {
            var line: [Coord] = []
            for w in ways {
                guard let g = w["geometry"] else { continue }
                var pts = parseLine(g)
                if let dir = (w["direction"] as? Int) ?? Int(w["direction"] as? String ?? ""), dir < 0 { pts.reverse() }
                if let last = line.last, let first = pts.first, gap(last, first) < 1e-12 { pts.removeFirst() }
                line += pts
            }
            if line.count > 1 { pieces.append(line) }
            return
        }
        for key in ["main"] {
            for child in (node[key] as? [[String: Any]]) ?? [] { collect(child, into: &pieces) }
        }
        // Where the route splits into two directions, take the first branch
        if let forward = node["forward"] as? [[String: Any]], let first = forward.first {
            collect(first, into: &pieces)
        }
    }

    private static func gap(_ a: Coord, _ b: Coord) -> Double {
        pow(a.lat - b.lat, 2) + pow((a.lon - b.lon) * cos(a.lat * .pi / 180), 2)
    }

    /// Starts with the first piece and adds following pieces only if they touch the end (within ~200 m).
    private static func chain(_ pieces: [[Coord]]) -> [Coord] {
        guard var out = pieces.first else { return [] }
        let near: Double = (200.0 / 111_000.0) * (200.0 / 111_000.0)
        for var p in pieces.dropFirst() {
            guard let end = out.last, let a = p.first, let b = p.last else { continue }
            if gap(end, b) < gap(end, a) { p.reverse() }
            guard gap(end, p[0]) < near else { continue }
            out += p
        }
        return out
    }

    /// Geometry comes as GeoJSON (sometimes as a string) in web-map metres.
    private static func parseLine(_ geom: Any) -> [Coord] {
        var obj = geom as? [String: Any]
        if obj == nil, let str = geom as? String {
            let json = str.replacingOccurrences(of: "'", with: "\"")
            obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        }
        guard let coords = obj?["coordinates"] as? [[Double]] else { return [] }
        let r = 20037508.34
        return coords.compactMap { c in
            guard c.count >= 2 else { return nil }
            let lon = c[0] / r * 180
            let lat = atan(exp(c[1] / r * .pi)) * 360 / .pi - 90
            return Coord(lat: lat, lon: lon)
        }
    }

    private static func get(_ url: String, done: @escaping ([String: Any]?) -> Void) {
        guard let u = URL(string: url) else { return done(nil) }
        var req = URLRequest(url: u)
        req.setValue("Trailhead/1.0 (personal trip planner, macOS)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            done(data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        }.resume()
    }
}

// MARK: - Legend shown on the map

struct TrailLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Marked trails").font(.caption.weight(.semibold))
            ForEach(TrailLevel.allCases, id: \.self) { level in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(level.color).frame(width: 18, height: 4)
                    Text(level.title).font(.caption)
                }
            }
            Text("Click a trail for details").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(10)
    }
}

// MARK: - Panel listing trails at a clicked spot

struct TrailsInspector: View {
    var trails: [TrailInfo]
    var loading: Bool

    var body: some View {
        Form {
            Section("Trails here") {
                if loading {
                    ProgressView().controlSize(.small)
                } else if trails.isEmpty {
                    Text("No marked trail at that spot. Try clicking right on the coloured line.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(trails) { t in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if let level = t.level {
                                RoundedRectangle(cornerRadius: 2).fill(level.color).frame(width: 14, height: 4)
                            }
                            Text(t.title).font(.headline)
                        }
                        if let level = t.level { info("Level", level.title) }
                        if let ref = t.ref { info("Number", ref) }
                        if let km = t.lengthKm { info("Length", String(format: "%.1f km", km)) }
                        if t.from != nil || t.to != nil { info("From – to", "\(t.from ?? "?") – \(t.to ?? "?")") }
                        if let op = t.operatorName { info("Maintained by", op) }
                        if let d = t.description { Text(d).font(.callout).foregroundStyle(.secondary) }
                        HStack {
                            if let w = t.website, let u = URL(string: w.hasPrefix("http") ? w : "https://\(w)") {
                                Link("Website", destination: u)
                            }
                            if let u = t.pageURL { Link("Route page", destination: u) }
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func info(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).textSelection(.enabled) }.font(.callout)
    }
}
