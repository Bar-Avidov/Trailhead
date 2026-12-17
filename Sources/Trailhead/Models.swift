import Foundation
import CoreLocation
import AppKit

// MARK: - Small building blocks

/// A map position that can be saved to JSON.
struct Coord: Codable, Hashable {
    var lat: Double
    var lon: Double

    init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
    init(_ c: CLLocationCoordinate2D) { lat = c.latitude; lon = c.longitude }

    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var text: String { String(format: "%.5f, %.5f", lat, lon) }
}

/// A web link, e.g. a booking page or a bus timetable.
struct WebLink: Codable, Hashable, Identifiable {
    var id = UUID()
    var title = ""
    var url = ""
}

// MARK: - Countries

enum Countries {
    /// All countries as ISO codes ("NO", "KG"…), sorted by name.
    static let all: [String] = Locale.Region.isoRegions
        .map(\.identifier)
        .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) && Locale.current.localizedString(forRegionCode: $0) != nil }
        .sorted { name($0) < name($1) }

    static func name(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    static func flag(_ code: String) -> String {
        code.uppercased().unicodeScalars
            .compactMap { UnicodeScalar(127397 + $0.value) }
            .map(String.init).joined()
    }

    static func list(_ codes: [String]) -> String {
        codes.map(name).joined(separator: ", ")
    }
}

// MARK: - Map points (research layer)

/// The six groups of map points. Each group has one colour; the icon tells the subcategories apart.
enum PointGroup: String, CaseIterable, Identifiable {
    case sleep, water, landmarks, town, transport, store
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .water: "Water"
        case .landmarks: "Landmarks"
        case .town: "Town"
        case .transport: "Transportation"
        case .store: "Store"
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "tent.fill"
        case .water: "drop.fill"
        case .landmarks: "mountain.2.fill"
        case .town: "building.2.fill"
        case .transport: "bus.fill"
        case .store: "cart.fill"
        }
    }

    var color: NSColor {
        switch self {
        case .sleep: .systemGreen
        case .water: .systemBlue
        case .landmarks: .systemOrange
        case .town: .systemGray
        case .transport: .systemPurple
        case .store: .systemBrown
        }
    }

    var kinds: [PointKind] { PointKind.allCases.filter { $0.group == self } }
}

enum PointKind: String, Codable, CaseIterable, Identifiable {
    // Sleep
    case campsite, hut, hotel
    // Water
    case stream, lake, river, spring
    // Landmarks
    case junction, pass, summit, trailhead, trailEnd, viewpoint
    // Town
    case town
    // Transportation
    case busStop, trainStation, ferry, airport
    // Store
    case grocery, outdoorStore

    var id: String { rawValue }

    /// Older saves used a few names that no longer exist.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "water": self = .spring
        case "wildlife", "other": self = .viewpoint
        default: self = PointKind(rawValue: raw) ?? .viewpoint
        }
    }

    var group: PointGroup {
        switch self {
        case .campsite, .hut, .hotel: .sleep
        case .stream, .lake, .river, .spring: .water
        case .junction, .pass, .summit, .trailhead, .trailEnd, .viewpoint: .landmarks
        case .town: .town
        case .busStop, .trainStation, .ferry, .airport: .transport
        case .grocery, .outdoorStore: .store
        }
    }

    var title: String {
        switch self {
        case .campsite: "Campsite"
        case .hut: "Hut / shelter"
        case .hotel: "Hotel / guesthouse"
        case .stream: "Stream"
        case .lake: "Lake"
        case .river: "River"
        case .spring: "Spring"
        case .junction: "Junction"
        case .pass: "Mountain pass"
        case .summit: "Summit"
        case .trailhead: "Trailhead"
        case .trailEnd: "Trail finish"
        case .viewpoint: "Viewpoint"
        case .town: "Town / village"
        case .busStop: "Bus stop"
        case .trainStation: "Train station"
        case .ferry: "Ferry"
        case .airport: "Airport"
        case .grocery: "Food store"
        case .outdoorStore: "Outdoor store"
        }
    }

    var symbol: String {
        switch self {
        case .campsite: "tent.fill"
        case .hut: "house.fill"
        case .hotel: "bed.double.fill"
        case .stream: "wave.3.right"
        case .lake: "drop.circle.fill"
        case .river: "water.waves"
        case .spring: "drop.fill"
        case .junction: "arrow.triangle.branch"
        case .pass: "mountain.2.fill"
        case .summit: "triangle.fill"
        case .trailhead: "signpost.right.fill"
        case .trailEnd: "flag.checkered"
        case .viewpoint: "binoculars.fill"
        case .town: "building.2.fill"
        case .busStop: "bus.fill"
        case .trainStation: "tram.fill"
        case .ferry: "ferry.fill"
        case .airport: "airplane"
        case .grocery: "cart.fill"
        case .outdoorStore: "backpack.fill"
        }
    }

    var color: NSColor { group.color }

    /// A hike can have only one of these (used later for start/end calculations).
    var onlyOnePerHike: Bool { self == .trailhead || self == .trailEnd }
}

struct MapPoint: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: PointKind
    var name = ""
    var coord: Coord
    var notes = ""
    var links: [WebLink] = []

    var displayName: String { name.isEmpty ? kind.title : name }
}

// MARK: - The chain: stops and legs

/// What a stop is for in the journey.
enum StopRole: String, Codable, CaseIterable, Identifiable {
    case regionTown, trailhead, sleep, exit, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .regionTown: "Region town"
        case .trailhead: "Trailhead village"
        case .sleep: "Sleep spot"
        case .exit: "End point"
        case .other: "Other stop"
        }
    }

    var symbol: String {
        switch self {
        case .regionTown: "building.2"
        case .trailhead: "signpost.right"
        case .sleep: "tent"
        case .exit: "flag.checkered"
        case .other: "mappin"
        }
    }
}

/// How a leg is travelled. A hiking day is a leg done on foot.
enum LegMode: String, Codable, CaseIterable, Identifiable {
    case hike, bus, train, ferry, taxi, car, flight, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hike: "Hiking day"
        case .bus: "Bus"
        case .train: "Train"
        case .ferry: "Ferry / boat"
        case .taxi: "Taxi / pickup"
        case .car: "Car / hitchhike"
        case .flight: "Flight"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .hike: "figure.hiking"
        case .bus: "bus"
        case .train: "tram"
        case .ferry: "ferry"
        case .taxi: "car"
        case .car: "car.side"
        case .flight: "airplane"
        case .other: "arrow.right"
        }
    }
}

/// One link in a section's chain: either a stop (where you are) or a leg (how you move).
struct Step: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case stop, leg }

    var id = UUID()
    var kind: Kind
    var name = ""
    var notes = ""
    var links: [WebLink] = []

    // Stop fields
    var role: StopRole = .other
    var coord: Coord?

    // Leg fields
    var mode: LegMode = .bus
    var route: [Coord] = []          // drawn on the map or imported from GPX
    var routeEle: [Double]?          // height of each route point, when known
    var distanceOverride: Double?    // km, when typed by hand
    var ascent: Int?                 // metres up
    var descent: Int?                // metres down
    var terrain = ""
    var schedule = ""                // timetable, duration, price

    var isHike: Bool { kind == .leg && mode == .hike }

    /// Length of the drawn route in km.
    var routeKm: Double {
        guard route.count > 1 else { return 0 }
        var m = 0.0
        for i in 1..<route.count {
            let a = CLLocation(latitude: route[i - 1].lat, longitude: route[i - 1].lon)
            let b = CLLocation(latitude: route[i].lat, longitude: route[i].lon)
            m += a.distance(from: b)
        }
        return m / 1000
    }

    /// Typed distance wins over the drawn one.
    var distanceKm: Double? {
        if let d = distanceOverride { return d }
        return route.count > 1 ? routeKm : nil
    }
}

// MARK: - Sections and trips

enum SectionKind: String, Codable, CaseIterable, Identifiable {
    case hike, wildlife, park
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hike: "Hike"
        case .wildlife: "Wildlife"
        case .park: "National park"
        }
    }

    var symbol: String {
        switch self {
        case .hike: "figure.hiking"
        case .wildlife: "binoculars"
        case .park: "tree"
        }
    }
}

/// A part of a trip: one hike, or one park / wildlife visit.
struct TripSection: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = ""
    var kind: SectionKind = .hike
    var notes = ""
    var links: [WebLink] = []
    var steps: [Step] = []
    var points: [MapPoint] = []

    var displayName: String { name.isEmpty ? "Untitled \(kind.title.lowercased())" : name }

    /// "Day 1", "Day 2"… for hiking legs, counted along the chain.
    func dayNumber(of step: Step) -> Int? {
        guard step.isHike else { return nil }
        var n = 0
        for s in steps where s.isHike {
            n += 1
            if s.id == step.id { return n }
        }
        return nil
    }

    func label(of step: Step) -> String {
        if !step.name.isEmpty { return step.name }
        if let d = dayNumber(of: step) { return "Day \(d)" }
        return step.kind == .stop ? step.role.title : step.mode.title
    }

    var hikeDays: Int { steps.filter(\.isHike).count }
    var hikeKm: Double { steps.filter(\.isHike).compactMap(\.distanceKm).reduce(0, +) }
}

struct Trip: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = ""
    var countries: [String] = []        // ISO codes, e.g. ["NO", "SE"]
    var earliestStart = Trip.defaultStart  // first day you could leave
    var latestEnd = Trip.defaultEnd        // last day you could be back
    var minDays = 12
    var maxDays = 14
    var notes = ""
    var links: [WebLink] = []
    var sections: [TripSection] = []
    var journey: [JourneyItem] = []      // the trip from arrival to departure

    init() {}

    static var defaultStart: Date { Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: .now), month: 9, day: 1)) ?? .now }
    static var defaultEnd: Date { Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: .now), month: 9, day: 30)) ?? .now }

    var displayName: String {
        if !name.isEmpty { return name }
        return countries.isEmpty ? "New trip" : Countries.list(countries)
    }

    /// How many days the date window spans (inclusive).
    var windowDays: Int {
        let cal = Calendar.current
        let d = cal.dateComponents([.day], from: cal.startOfDay(for: earliestStart), to: cal.startOfDay(for: latestEnd)).day ?? 0
        return d + 1
    }

    /// "1 Sep – 30 Sep 2027"
    var windowLabel: String {
        let f = Date.FormatStyle().day().month(.abbreviated)
        return "\(earliestStart.formatted(f)) – \(latestEnd.formatted(f.year()))"
    }

    /// "12–14 days" or "10 days"
    var daysLabel: String { minDays == maxDays ? "\(minDays) days" : "\(minDays)–\(maxDays) days" }

    // Reads older saves too: any missing field gets its default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        countries = try c.decodeIfPresent([String].self, forKey: .countries) ?? []
        earliestStart = try c.decodeIfPresent(Date.self, forKey: .earliestStart) ?? Trip.defaultStart
        latestEnd = try c.decodeIfPresent(Date.self, forKey: .latestEnd) ?? Trip.defaultEnd
        minDays = try c.decodeIfPresent(Int.self, forKey: .minDays) ?? 12
        maxDays = try c.decodeIfPresent(Int.self, forKey: .maxDays) ?? 14
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        links = try c.decodeIfPresent([WebLink].self, forKey: .links) ?? []
        sections = try c.decodeIfPresent([TripSection].self, forKey: .sections) ?? []
        journey = try c.decodeIfPresent([JourneyItem].self, forKey: .journey) ?? []
    }

    /// The journey with every hike / park in it exactly once: new ones are added at the end
    /// (before a final airport, if there is one), deleted ones are dropped.
    var fullJourney: [JourneyItem] {
        let ids = Set(sections.map(\.id))
        var items = journey.filter { $0.kind != .section || ids.contains($0.sectionID ?? UUID()) }
        let present = Set(items.compactMap(\.sectionID))
        var insertAt = items.count
        if let last = items.last, last.kind == .place, last.placeKind == .airport, items.count > 1 { insertAt -= 1 }
        for sec in sections where !present.contains(sec.id) {
            items.insert(JourneyItem(kind: .section, sectionID: sec.id), at: insertAt)
            insertAt += 1
        }
        return items
    }
}

// MARK: - Points in trail order

/// A map point with its place along the hike: number, day, km from the start.
struct PlacedPoint: Identifiable {
    var point: MapPoint
    var number: Int
    var day: Int?          // 1-based hiking day
    var km: Double?        // distance along the trail from the start
    var offTrailKm: Double // how far the point is from the trail line
    var trailIndex: Int? = nil // nearest point of the whole trail line
    var id: UUID { point.id }

    var whereText: String {
        guard let km else { return "" }
        var s = day.map { "Day \($0) · " } ?? ""
        s += String(format: "km %.1f", km)
        if offTrailKm > 0.3 { s += String(format: " · %.1f km off trail", offTrailKm) }
        return s
    }
}

extension TripSection {
    /// Points in your order (the order of `points`), numbered 1, 2, 3…, each with its place on the trail.
    func orderedPoints() -> [PlacedPoint] {
        // The whole walk: every hiking day's route joined, remembering where each day starts
        var line: [Coord] = []
        var dayOfIndex: [Int] = []
        var day = 0
        for s in steps where s.isHike {
            day += 1
            line += s.route
            dayOfIndex += Array(repeating: day, count: s.route.count)
        }
        let cum = Elevation.cumulativeKm(line)

        var placed: [PlacedPoint] = points.map { p in
            guard !line.isEmpty else { return PlacedPoint(point: p, number: 0, day: nil, km: nil, offTrailKm: 0) }
            let k = cos(p.coord.lat * .pi / 180)
            var best = 0, bestD = Double.infinity
            for (i, c) in line.enumerated() {
                let d = (c.lat - p.coord.lat) * (c.lat - p.coord.lat) + (c.lon - p.coord.lon) * (c.lon - p.coord.lon) * k * k
                if d < bestD { bestD = d; best = i }
            }
            let off = CLLocation(latitude: p.coord.lat, longitude: p.coord.lon)
                .distance(from: CLLocation(latitude: line[best].lat, longitude: line[best].lon)) / 1000
            return PlacedPoint(point: p, number: 0, day: dayOfIndex[best], km: cum[best], offTrailKm: off, trailIndex: best)
        }
        for i in placed.indices { placed[i].number = i + 1 }
        return placed
    }

    /// Another point of a kind that's allowed only once, if there is one.
    func conflict(for kind: PointKind, excluding id: UUID? = nil) -> MapPoint? {
        guard kind.onlyOnePerHike else { return nil }
        return points.first { $0.kind == kind && $0.id != id }
    }

    var hasTrailLine: Bool { steps.contains { $0.isHike && $0.route.count > 1 } }

    /// Puts the points in walking order: by km from the start of the trail.
    mutating func sortPointsAlongTrail() {
        guard hasTrailLine else { return }
        let placed = orderedPoints()
        points = placed.enumerated()
            .sorted { ($0.element.km ?? 0, $0.offset) < ($1.element.km ?? 0, $1.offset) }
            .map(\.element.point)
    }
}


// MARK: - Journey (trip level)

enum JourneyPlaceKind: String, Codable, CaseIterable, Identifiable {
    case airport, city, town, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .airport: "Airport"
        case .city: "City"
        case .town: "Town / village"
        case .other: "Other place"
        }
    }
    var symbol: String {
        switch self {
        case .airport: "airplane"
        case .city: "building.2.fill"
        case .town: "house.fill"
        case .other: "mappin"
        }
    }
    /// The map-point kind used to draw it.
    var pointKind: PointKind {
        switch self {
        case .airport: .airport
        case .city, .town, .other: .town
        }
    }
}

/// One line of the trip's journey: a place, transport between places, or a hike / park.
struct JourneyItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case place, transport, section }

    var id = UUID()
    var kind: Kind
    var name = ""
    var notes = ""
    var links: [WebLink] = []

    // Place
    var placeKind: JourneyPlaceKind = .city
    var coord: Coord?

    // Transport
    var mode: LegMode = .bus
    var duration = ""
    var price = ""
    var schedule = ""
    var fromName: String?
    var fromCoord: Coord?
    var toName: String?
    var toCoord: Coord?

    // Hike / park
    var sectionID: UUID?

    var placeLabel: String { name.isEmpty ? placeKind.title : name }
    var transportLabel: String { name.isEmpty ? mode.title : name }
    var fromToLabel: String? {
        let a = fromName ?? "", b = toName ?? ""
        return a.isEmpty && b.isEmpty ? nil : "\(a.isEmpty ? "?" : a) → \(b.isEmpty ? "?" : b)"
    }
    /// Stable map ids for the From / To pins of a transport line.
    var fromPinID: UUID { var u = id.uuid; u.15 ^= 0x01; return UUID(uuid: u) }
    var toPinID: UUID { var u = id.uuid; u.15 ^= 0x02; return UUID(uuid: u) }
}

extension LegMode {
    /// The point kind used for a stop of this transport on the map.
    var stopKind: PointKind {
        switch self {
        case .train: .trainStation
        case .ferry: .ferry
        case .flight: .airport
        default: .busStop
        }
    }
}
