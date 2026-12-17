import SwiftUI
import MapKit
import Charts

// Pieces used by the hike pages.

// MARK: - Chain editor (getting there / getting back)

/// Edits a chain of stop → transport → stop → …
struct ChainEditor: View {
    @Binding var steps: [Step]
    /// True for "getting there" (last stop is the trailhead), false for "getting back" (first stop is the trail end).
    var lastIsTrailStart: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(steps.indices, id: \.self) { i in
                if steps[i].kind == .stop {
                    StopCard(step: $steps[i], hint: hint(i))
                } else {
                    LegCard(step: $steps[i]) { removeLeg(at: i) }
                }
            }
            Button { addHop() } label: { Label("Add transport and stop", systemImage: "plus") }
                .padding(.top, 4)
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    private func hint(_ i: Int) -> String {
        if lastIsTrailStart {
            if i == 0 { return "The town you arrive in" }
            if i == steps.count - 1 { return "Where the walking starts. Leave it off the map to use the start of the route." }
        } else {
            if i == 0 { return "Where the walking ends. Leave it off the map to use the end of the route." }
            if i == steps.count - 1 { return "Where you end up" }
        }
        return "A stop on the way"
    }

    private func addHop() {
        // New leg + stop go just before the trailhead (getting there) or at the end (getting back)
        let pair = [Step(kind: .leg, mode: .bus), Step(kind: .stop, role: .other)]
        if lastIsTrailStart, steps.count >= 1 {
            steps.insert(contentsOf: pair, at: steps.count - 1)
        } else {
            steps += pair
        }
    }

    private func removeLeg(at i: Int) {
        // Remove the leg and the stop after it (or before it, for the last leg of "getting there")
        guard steps.count > 1 else { return }
        if lastIsTrailStart && i + 1 == steps.count - 1 {
            steps.removeSubrange((i - 1)...i)
        } else if i + 1 < steps.count {
            steps.removeSubrange(i...(i + 1))
        } else {
            steps.remove(at: i)
        }
    }
}

struct StopCard: View {
    @Binding var step: Step
    var hint: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: step.role.symbol).foregroundStyle(.secondary).frame(width: 18)
                Picker("", selection: $step.role) {
                    ForEach(StopRole.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().frame(width: 160)
                PlaceField(step: $step)
            }
            Text(hint).font(.caption).foregroundStyle(.secondary).padding(.leading, 26)
        }
        .padding(10)
        .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct LegCard: View {
    @Binding var step: Step
    var onRemove: () -> Void
    @State private var showLinks = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: step.mode.symbol).foregroundStyle(.secondary).frame(width: 18)
                Picker("", selection: $step.mode) {
                    ForEach(LegMode.allCases.filter { $0 != .hike }) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .labelsHidden().frame(width: 160)
                TextField("Name", text: $step.name, prompt: Text("Bus 930 / Furgon"))
                    .textFieldStyle(.roundedBorder)
                Button(action: onRemove) { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("Remove this transport and its stop")
            }
            TextField("Timetable and price", text: $step.schedule,
                      prompt: Text("Daily 07:00 from the main square · 3 h · 10 €"), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .padding(.leading, 26)
            DisclosureGroup("Links (\(step.links.count))", isExpanded: $showLinks) {
                LinksEditor(links: $step.links)
            }
            .padding(.leading, 26)
        }
        .padding(10)
        .padding(.leading, 24)
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.gray.opacity(0.35)).frame(width: 2).padding(.leading, 18)
        }
    }
}

/// A stop's name with a "Find" button that searches OpenStreetMap and puts it on the map.
struct PlaceField: View {
    @Binding var step: Step
    var body: some View { PlaceFinder(name: $step.name, coord: $step.coord) }
}

/// A place name with "Find on map": searches OpenStreetMap and sets the position.
struct PlaceFinder: View {
    @Binding var name: String
    @Binding var coord: Coord?
    var prompt = "Shkodër"
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var showResults = false

    var body: some View {
        HStack(spacing: 6) {
            TextField("Place", text: $name, prompt: Text(prompt))
                .textFieldStyle(.roundedBorder)
                .onSubmit(find)
            Button(searching ? "Searching…" : "Find on map", action: find)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .popover(isPresented: $showResults, arrowEdge: .bottom) { resultList }
            Image(systemName: coord == nil ? "mappin.slash" : "mappin.circle.fill")
                .foregroundStyle(coord == nil ? Color.secondary : Color.green)
                .help(coord?.text ?? "Not on the map yet")
        }
    }

    private var resultList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if results.isEmpty {
                Text("Nothing found").foregroundStyle(.secondary).padding()
            }
            ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                Button {
                    coord = Coord(item.placemark.coordinate)
                    if let n = item.name, !n.isEmpty { name = n }
                    showResults = false
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name ?? "Place")
                        Text(item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .frame(width: 380)
    }

    private func find() {
        let q = name.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        PlaceSearch.run(q, near: nil) { items in
            searching = false
            results = items
            showResults = true
        }
    }
}

// MARK: - Map of the draft

/// Shows the draft hike on the map: the route split into days, stops, and named points.
struct DraftMap: View {
    var draft: HikeDraft
    var highlightDay: Int?
    var sleepOverride: (Int, Coord?)? = nil
    var tool: MapTool
    var highlight: [Coord] = []
    var onTrailClick: (CLLocationCoordinate2D, CLLocationCoordinate2D) -> Void = { _, _ in }
    var onTap: (CLLocationCoordinate2D) -> Void

    @AppStorage("showTrails") private var showTrails = true
    @AppStorage("mapStyle") private var mapStyle: MapStyle = .osm

    var body: some View {
        MapCanvas(section: preview, selected: selected, tool: tool,
                  showTrails: showTrails, style: mapStyle, searchResults: [], highlight: highlight,
                  onTap: onTap, onSelect: { _ in }, onTrailClick: onTrailClick)
            .overlay(alignment: .topTrailing) {
                HStack {
                    Toggle("Trails", isOn: $showTrails)
                    MapStyleMenu(style: $mapStyle)
                }
                .toggleStyle(.button).controlSize(.small).padding(8)
            }
            .overlay(alignment: .bottomLeading) { if showTrails { TrailLegend() } }
    }

    private static func stableID(_ kind: Int, _ n: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-%04d-%012d", kind, n))!
    }

    private var selected: MapRef? {
        if tool == .drawRoute { return .step(draft.trackLegID) }
        return highlightDay.map { .step(Self.stableID(1, $0)) }
    }

    private var preview: TripSection {
        var sec = TripSection()
        var steps: [Step] = draft.approach.filter { $0.kind == .stop && $0.coord != nil }

        if tool == .drawRoute || draft.track.count < 2 {
            var leg = Step(kind: .leg, mode: .hike)
            leg.id = draft.trackLegID
            leg.route = draft.track
            steps.append(leg)
        } else {
            for d in draft.days.indices {
                var leg = Step(kind: .leg, mode: .hike)
                leg.id = Self.stableID(1, d)
                leg.route = draft.dayRoute(d)
                steps.append(leg)
                if d < draft.days.count - 1 {
                    var stop = Step(kind: .stop, role: .sleep)
                    stop.id = Self.stableID(2, d)
                    stop.name = draft.days[d].sleepName.isEmpty ? "End of day \(d + 1)" : draft.days[d].sleepName
                    stop.coord = draft.days[d].sleepCoord ?? leg.route.last
                    steps.append(stop)
                }
            }
        }
        steps += draft.back.filter { $0.kind == .stop && $0.coord != nil }
        sec.steps = steps
        sec.points = draft.waypoints.filter(\.include).map { MapPoint(id: $0.id, kind: $0.kind, name: $0.name, coord: $0.coord) }
        return sec
    }
}

// MARK: - Elevation profile

struct ElevationProfile: View {
    var km: [Double]
    var ele: [Double]
    var dayEnds: [Int]
    var onPick: (Int) -> Void

    private struct Sample: Identifiable { let id: Int; let km: Double; let ele: Double }

    /// At most ~600 points, so the chart stays fast with long tracks.
    private var samples: [Sample] {
        let step = max(1, ele.count / 600)
        return stride(from: 0, to: ele.count, by: step).map { Sample(id: $0, km: km[$0], ele: ele[$0]) }
    }

    var body: some View {
        let lo = (ele.min() ?? 0), hi = (ele.max() ?? 100)
        Chart {
            ForEach(samples) { s in
                AreaMark(x: .value("km", s.km), yStart: .value("m", lo - 20), yEnd: .value("m", s.ele))
                    .foregroundStyle(Color.green.opacity(0.18))
                LineMark(x: .value("km", s.km), y: .value("m", s.ele))
                    .foregroundStyle(Color.green)
            }
            ForEach(Array(dayEnds.enumerated()), id: \.offset) { n, i in
                RuleMark(x: .value("km", km[i]))
                    .foregroundStyle(Color.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .annotation(position: .top, alignment: .center) {
                        Text("End day \(n + 1)").font(.caption2).foregroundStyle(.orange)
                    }
            }
        }
        .chartYScale(domain: (lo - 20)...(hi + 40))
        .chartXAxisLabel("km")
        .chartYAxisLabel("m")
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { loc in
                        guard let frame = proxy.plotFrame else { return }
                        let x = loc.x - geo[frame].origin.x
                        guard let at: Double = proxy.value(atX: x) else { return }
                        let i = km.indices.min { abs(km[$0] - at) < abs(km[$1] - at) } ?? 0
                        onPick(i)
                    }
            }
        }
    }
}
