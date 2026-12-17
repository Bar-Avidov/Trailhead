import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// Step-by-step pages for adding a hike:
/// basics → getting there → route → split into days → each day → getting back → summary.
struct HikeWizard: View {
    var onCreate: (TripSection) -> Void
    @Environment(\.dismiss) private var dismiss

    enum Page: Hashable {
        case basics, approach, route, split, day(Int), back, summary
    }

    @State private var draft = HikeDraft()
    @State private var page: Page = .basics
    @State private var gpxError: String?
    @State private var fetchingEle = false
    @State private var routeSource: RouteSource = .find
    @State private var trailQuery = ""
    @State private var trailResults: [TrailInfo] = []
    @State private var trailSearching = false
    @State private var previewTrail: TrailInfo?
    @State private var previewLine: [Coord] = []
    @State private var loadingLine = false
    @State private var onlyOneWarning: String?

    private var pages: [Page] {
        [.basics, .approach, .route, .split] + draft.days.indices.map { .day($0) } + [.back, .summary]
    }
    private var pageIndex: Int { pages.firstIndex(of: page) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            progress
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            footer
        }
        .frame(width: 1100, height: 760)
        .alert("Only one per hike", isPresented: Binding(
            get: { onlyOneWarning != nil }, set: { if !$0 { onlyOneWarning = nil } })) {
            Button("OK") { onlyOneWarning = nil }
        } message: { Text(onlyOneWarning ?? "") }
    }

    // MARK: Frame

    private var progress: some View {
        HStack(spacing: 4) {
            ForEach(Array(pages.enumerated()), id: \.offset) { i, _ in
                Capsule().fill(i <= pageIndex ? Color.accentColor : Color.gray.opacity(0.25)).frame(height: 4)
            }
        }
        .padding([.horizontal, .top], 20)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title2.weight(.semibold))
            Text(subtitle).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)
    }

    private var title: String {
        switch page {
        case .basics: "New hike"
        case .approach: "Getting there"
        case .route: "The route"
        case .split: "Split into days"
        case .day(let d): "Day \(d + 1) of \(draft.days.count)"
        case .back: "Getting back"
        case .summary: "Summary"
        }
    }

    private var subtitle: String {
        switch page {
        case .basics: "Name the hike. If you have a GPX file, load it now: it fills in the route for you."
        case .approach: "From the town you arrive in to where the walking starts."
        case .route: "Find a marked trail, draw the route by clicking the map, or load a GPX file."
        case .split: draft.track.count > 1 ? "Click the elevation profile or the map where each day ends. Click an end again to remove it."
                                           : "No route line, so just choose the number of days."
        case .day: "Where you sleep, the terrain, water, and anything else for this day."
        case .back: "From the end of the trail back to a town."
        case .summary: "Check everything, then add the hike to your trip."
        }
    }

    private var footer: some View {
        HStack {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            if fetchingEle { ProgressView().controlSize(.small); Text("Getting heights…").foregroundStyle(.secondary) }
            if pageIndex > 0 { Button("Back") { page = pages[pageIndex - 1] } }
            if page == .summary {
                Button("Add hike") { onCreate(draft.makeSection()); dismiss() }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Next") { next() }.keyboardShortcut(.defaultAction).disabled(fetchingEle)
            }
        }
        .padding(14)
    }

    private func next() {
        // Only one trailhead and one trail finish per hike
        if page == .route {
            for kind in PointKind.allCases where kind.onlyOnePerHike {
                let named = draft.waypoints.filter { $0.include && $0.kind == kind }
                if named.count > 1 {
                    onlyOneWarning = "The file has \(named.count) points set as \(kind.title.lowercased()) (\(named.map(\.name).joined(separator: ", "))). Only one is allowed per hike: change the type of the others or untick them."
                    return
                }
            }
        }
        // Leaving the route page with a hand-drawn line: look up heights so days get climb numbers
        if page == .route, draft.track.count > 1, draft.ele.isEmpty {
            fetchingEle = true
            Elevation.heights(for: draft.track) { result in
                fetchingEle = false
                if let (line, heights) = result {
                    draft.track = line
                    draft.ele = heights
                }
                draft.splitEvenly(into: draft.days.count)
                page = pages[pageIndex + 1]
            }
            return
        }
        page = pages[min(pageIndex + 1, pages.count - 1)]
    }

    // MARK: Pages

    @ViewBuilder private var content: some View {
        switch page {
        case .basics: basics
        case .approach:
            ScrollView { ChainEditor(steps: $draft.approach, lastIsTrailStart: true).padding(20) }
        case .route: routePage
        case .split: splitPage
        case .day(let d): if d < draft.days.count { dayPage(d) }
        case .back:
            ScrollView { ChainEditor(steps: $draft.back, lastIsTrailStart: false).padding(20) }
        case .summary: summary
        }
    }

    // 1. Basics
    private var basics: some View {
        Form {
            Section {
                TextField("Hike name", text: $draft.name, prompt: Text("Theth to Valbona"))
                    .font(.title3)
            }
            Section("GPX file (optional)") {
                HStack {
                    Button(draft.gpxName == nil ? "Load GPX…" : "Load another GPX…") { loadGPX() }
                    if let n = draft.gpxName {
                        Label(n, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                if let gpxError { Text(gpxError).foregroundStyle(.red) }
                if draft.gpxName != nil {
                    Text(gpxSummary).foregroundStyle(.secondary)
                }
            }
            Section("Notes") {
                TextEditor(text: $draft.notes).frame(minHeight: 120).font(.body)
            }
        }
        .formStyle(.grouped)
    }

    private var gpxSummary: String {
        var parts = [String(format: "%.1f km", draft.totalKm), "\(draft.track.count) points"]
        if !draft.ele.isEmpty {
            let g = Elevation.gainLoss(draft.ele, km: draft.cumKm)
            parts.append("+\(Int(g.up)) m / −\(Int(g.down)) m")
        } else { parts.append("no heights (they'll be looked up)") }
        if draft.dayEnds.count > 0 { parts.append("\(draft.days.count) days found") }
        if !draft.waypoints.isEmpty { parts.append("\(draft.waypoints.count) named points") }
        return parts.joined(separator: " · ")
    }

    private func loadGPX() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let gpx = GPX.read(url) else {
            gpxError = "Couldn't read that file."
            return
        }
        gpxError = nil
        draft.load(gpx, fileName: url.lastPathComponent)
        routeSource = .file
    }

    // 3. Route
    enum RouteSource: String, CaseIterable, Identifiable {
        case find = "Marked trail", draw = "Draw", file = "GPX file"
        var id: String { rawValue }
    }

    private var routePage: some View {
        HStack(spacing: 0) {
            DraftMap(draft: draft, highlightDay: nil,
                     tool: routeSource == .draw ? .drawRoute : .select,
                     highlight: previewLine,
                     onTrailClick: { a, b in findTrails(near: a, b) }) { c in
                guard routeSource == .draw else { return }
                if draft.gpxName != nil { draft.track = []; draft.gpxName = nil; draft.waypoints = [] }
                draft.track.append(Coord(c))
                draft.ele = []
            }

            Form {
                Section {
                    Picker("Route from", selection: $routeSource) {
                        ForEach(RouteSource.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if draft.track.count > 1 {
                        Label(currentRouteText, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }

                switch routeSource {
                case .find: findTrailSection
                case .draw:
                    Section("Drawing") {
                        Text("Click along the trail on the map.").foregroundStyle(.secondary)
                        HStack {
                            Button("Undo point") { _ = draft.track.popLast(); draft.ele = [] }.disabled(draft.track.isEmpty)
                            Button("Clear") { draft.track = []; draft.ele = []; draft.gpxName = nil }.disabled(draft.track.isEmpty)
                        }
                        Text("You can also skip this and just set the number of days.").font(.caption).foregroundStyle(.secondary)
                    }
                case .file:
                    Section("GPX file") {
                        Button(draft.gpxName == nil ? "Load GPX…" : "Load another GPX…") { loadGPX() }
                        if let gpxError { Text(gpxError).foregroundStyle(.red) }
                    }
                }

                if !draft.waypoints.isEmpty {
                    Section("Named points from the file") {
                        ForEach($draft.waypoints) { $w in
                            HStack {
                                Toggle("", isOn: $w.include).labelsHidden()
                                TextField("Name", text: $w.name)
                                Picker("", selection: $w.kind) {
                                    ForEach(PointGroup.allCases) { g in Section(g.title) { ForEach(g.kinds) { Label($0.title, systemImage: $0.symbol).tag($0) } } }
                                }
                                .labelsHidden().frame(width: 130)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 400)
        }
    }

    private var currentRouteText: String {
        let src = draft.gpxName.map { "\($0) · " } ?? "Drawn · "
        return src + String(format: "%.1f km", draft.totalKm)
    }

    // Find a marked trail (OpenStreetMap, through Waymarked Trails)
    private var findTrailSection: some View {
        Section("Find a marked trail") {
            HStack {
                TextField("Trail or place", text: $trailQuery, prompt: Text("Theth, Peaks of the Balkans…"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(searchTrails)
                Button("Search", action: searchTrails)
            }
            Text("Or click a coloured trail on the map.").font(.caption).foregroundStyle(.secondary)
            if trailSearching { ProgressView().controlSize(.small) }
            ForEach(trailResults) { t in
                Button { preview(t) } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(t.level?.color ?? .gray).frame(width: 14, height: 4)
                        Text(t.title).lineLimit(2)
                        Spacer()
                        if previewTrail?.id == t.id {
                            if loadingLine { ProgressView().controlSize(.small) }
                            else { Text(String(format: "%.1f km", Elevation.cumulativeKm(previewLine).last ?? 0)).foregroundStyle(.secondary) }
                        }
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(previewTrail?.id == t.id ? Color.yellow.opacity(0.2) : .clear)
            }
            if let t = previewTrail, previewLine.count > 1 {
                HStack {
                    Button("Use this trail as the route") { use(t) }
                        .keyboardShortcut(.return, modifiers: .command)
                    Button("Reverse direction") { previewLine.reverse() }
                }
                Text("Starts at the first point. Reverse it if you walk it the other way.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func searchTrails() {
        let q = trailQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        trailSearching = true
        TrailLookup.search(q) { found in
            trailSearching = false
            trailResults = found
        }
    }

    private func findTrails(near a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) {
        guard routeSource == .find else { return }
        trailSearching = true
        TrailLookup.routes(near: a, b) { found in
            trailSearching = false
            trailResults = found
            if found.count == 1 { preview(found[0]) }
        }
    }

    private func preview(_ t: TrailInfo) {
        previewTrail = t
        previewLine = []
        loadingLine = true
        TrailLookup.geometry(t.id) { line in
            guard previewTrail?.id == t.id else { return }
            loadingLine = false
            previewLine = line
        }
    }

    private func use(_ t: TrailInfo) {
        draft.track = previewLine
        draft.ele = []
        draft.waypoints = []
        draft.gpxName = t.title
        if draft.name.isEmpty { draft.name = t.name ?? t.title }
        draft.splitEvenly(into: draft.days.count)
        previewLine = []
        previewTrail = nil
    }

    // 4. Split
    private var splitPage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Stepper(value: Binding(get: { draft.days.count }, set: { draft.setDayCount($0) }), in: 1...30) {
                    Text("\(draft.days.count) days").font(.headline)
                }
                if draft.track.count > 2 {
                    Button("Split evenly") { draft.splitEvenly(into: draft.days.count) }
                }
                Spacer()
                ForEach(draft.days.indices, id: \.self) { d in
                    if let km = draft.dayKm(d) {
                        Text("Day \(d + 1): \(km, specifier: "%.1f") km").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 8)

            if draft.track.count > 1 {
                DraftMap(draft: draft, highlightDay: nil, tool: .pick) { c in
                    if let i = draft.nearestIndex(to: Coord(c)) { draft.toggleDayEnd(near: i) }
                }
                if !draft.ele.isEmpty {
                    ElevationProfile(km: draft.cumKm, ele: draft.ele, dayEnds: draft.dayEnds) { i in
                        draft.toggleDayEnd(near: i)
                    }
                    .frame(height: 170)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                }
            } else {
                Text("Each day gets its own page next, where you can type its distance by hand.")
                    .foregroundStyle(.secondary).padding(20)
                Spacer()
            }
        }
    }

    // 5. One day
    private func dayPage(_ d: Int) -> some View {
        let isLast = d == draft.days.count - 1
        return HStack(spacing: 0) {
            Form {
                Section("Day \(d + 1)") {
                    TextField("Name", text: $draft.days[d].name, prompt: Text("Theth to Valbona pass"))
                    if let km = draft.dayKm(d) {
                        LabeledContent("Distance", value: String(format: "%.1f km", km))
                    } else {
                        LabeledContent("Distance") {
                            TextField("km", value: $draft.days[d].manualKm, format: .number).frame(width: 70)
                        }
                    }
                    if let c = draft.dayClimb(d) {
                        LabeledContent("Climb", value: "+\(c.up) m / −\(c.down) m")
                    }
                    VStack(alignment: .leading) {
                        Text("Terrain").foregroundStyle(.secondary)
                        TextEditor(text: $draft.days[d].terrain).frame(minHeight: 60).font(.body)
                    }
                }
                if !isLast {
                    Section("Sleep at the end of the day") {
                        TextField("Place", text: $draft.days[d].sleepName, prompt: Text("Wild camp by the lake"))
                        Text(draft.days[d].sleepCoord == nil ? "On the map: end of this day's route (click the map to change)"
                                                             : "On the map: where you clicked")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("Notes", text: $draft.days[d].sleepNotes, prompt: Text("Flat spots, booking, price"), axis: .vertical)
                    }
                }
                Section("Water and notes") {
                    TextEditor(text: $draft.days[d].notes).frame(minHeight: 70).font(.body)
                }
                Section("Links") { LinksEditor(links: $draft.days[d].links) }
            }
            .formStyle(.grouped)
            .frame(width: 420)

            DraftMap(draft: draft, highlightDay: d, sleepOverride: (d, draft.days[d].sleepCoord),
                     tool: isLast ? .select : .pick) { c in
                draft.days[d].sleepCoord = Coord(c)
            }
            .id("day\(d)")
        }
    }

    // 7. Summary
    private var summary: some View {
        let sec = draft.makeSection()
        return Form {
            Section(draft.name.isEmpty ? "Untitled hike" : draft.name) {
                LabeledContent("Days", value: "\(sec.hikeDays)")
                LabeledContent("Distance", value: String(format: "%.1f km", sec.hikeKm))
                let up = sec.steps.compactMap(\.ascent).reduce(0, +)
                if up > 0 { LabeledContent("Total climb", value: "+\(up) m") }
                if !sec.points.isEmpty { LabeledContent("Map points", value: "\(sec.points.count)") }
            }
            Section("The journey") {
                ForEach(sec.steps) { s in
                    HStack {
                        Image(systemName: s.kind == .stop ? s.role.symbol : s.mode.symbol)
                            .frame(width: 20).foregroundStyle(s.isHike ? .green : .secondary)
                        Text(sec.label(of: s))
                        Spacer()
                        if s.isHike, let km = s.distanceKm {
                            Text(String(format: "%.1f km", km) + (s.ascent.map { " · +\($0) m" } ?? ""))
                                .foregroundStyle(.secondary)
                        } else if s.kind == .leg, !s.schedule.isEmpty {
                            Text(s.schedule).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
