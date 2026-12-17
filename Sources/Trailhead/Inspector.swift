import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// The right-hand panel: details of whatever is selected.
struct Inspector: View {
    @Binding var section: TripSection
    @Binding var selected: MapRef?
    @Binding var tool: MapTool
    @Binding var results: [MKMapItem]
    var trails: [TrailInfo] = []
    var trailsLoading = false
    /// Asks whether a point may get this type (only one trailhead / trail finish per hike).
    var allowKind: (PointKind, UUID?) -> Bool = { _, _ in true }

    var body: some View {
        Group {
            switch selected {
            case .step(let id):
                if let i = section.steps.firstIndex(where: { $0.id == id }) {
                    if section.steps[i].kind == .stop {
                        StopInspector(step: $section.steps[i], title: section.label(of: section.steps[i]), tool: $tool)
                    } else {
                        LegInspector(step: $section.steps[i], title: section.label(of: section.steps[i]), tool: $tool)
                    }
                } else { sectionNotes }
            case .point(let id):
                if let i = section.points.firstIndex(where: { $0.id == id }) {
                    PointInspector(point: $section.points[i], allowKind: allowKind) {
                        selected = nil
                        section.points.remove(at: i)
                    }
                } else { sectionNotes }
            case .search(let i):
                if i < results.count { searchResult(results[i]) } else { sectionNotes }
            case .trails:
                TrailsInspector(trails: trails, loading: trailsLoading)
            case nil:
                sectionNotes
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // Nothing selected: notes and links for the whole hike / park
    private var sectionNotes: some View {
        Form {
            Section("About this \(section.kind.title.lowercased())") {
                TextEditor(text: $section.notes).frame(minHeight: 140).font(.body)
            }
            Section("Links") { LinksEditor(links: $section.links) }
        }
        .formStyle(.grouped)
    }

    private func searchResult(_ item: MKMapItem) -> some View {
        Form {
            Section("Search result") {
                Text(item.name ?? "Place").font(.headline)
                if let address = item.placemark.title { Text(address).foregroundStyle(.secondary) }
                if let url = item.url { Link(url.host() ?? "Website", destination: url) }
                if let phone = item.phoneNumber { Text(phone) }
            }
            Section("Save to this \(section.kind.title.lowercased())") {
                Menu("Save as map point") {
                    ForEach(PointGroup.allCases) { g in
                        Section(g.title) {
                            ForEach(g.kinds) { kind in
                                Button { save(item, as: kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func save(_ item: MKMapItem, as kind: PointKind) {
        guard allowKind(kind, nil) else { return }
        var pt = MapPoint(kind: kind, name: item.name ?? "", coord: Coord(item.placemark.coordinate))
        if let addr = item.placemark.title { pt.notes = addr }
        if let url = item.url { pt.links = [WebLink(title: "Website", url: url.absoluteString)] }
        section.points.append(pt)
        selected = .point(pt.id)
    }
}

// MARK: - Stop

struct StopInspector: View {
    @Binding var step: Step
    var title: String
    @Binding var tool: MapTool

    var body: some View {
        Form {
            Section("Stop") {
                TextField("Name", text: $step.name, prompt: Text(title))
                Picker("Type", selection: $step.role) {
                    ForEach(StopRole.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                HStack {
                    if let c = step.coord {
                        Text(c.text).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    } else {
                        Text("Not on the map yet").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(step.coord == nil ? "Place on map" : "Move") { tool = .placeStop }
                }
            }
            Section("Notes") {
                TextEditor(text: $step.notes).frame(minHeight: 90).font(.body)
            }
            Section("Links") { LinksEditor(links: $step.links) }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Leg (hiking day or transport)

struct LegInspector: View {
    @Binding var step: Step
    var title: String
    @Binding var tool: MapTool
    @State private var gpxError: String?

    var body: some View {
        Form {
            Section(step.isHike ? title : "Getting there") {
                Picker("How", selection: $step.mode) {
                    ForEach(LegMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                TextField("Name", text: $step.name, prompt: Text(step.isHike ? title : "Bus 930"))
            }

            if step.isHike {
                Section("The day") {
                    LabeledContent("Distance") {
                        HStack {
                            TextField("km", value: $step.distanceOverride, format: .number.precision(.fractionLength(0...1)),
                                      prompt: Text(step.route.count > 1 ? String(format: "%.1f", step.routeKm) : "km"))
                                .frame(width: 70).multilineTextAlignment(.trailing)
                            Text("km").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Ascent") { metres($step.ascent) }
                    LabeledContent("Descent") { metres($step.descent) }
                    VStack(alignment: .leading) {
                        Text("Terrain").foregroundStyle(.secondary)
                        TextEditor(text: $step.terrain).frame(minHeight: 70).font(.body)
                    }
                }
            } else {
                Section("Timetable and price") {
                    TextField("Schedule", text: $step.schedule, prompt: Text("2× daily, 07:40 and 15:10 · 2 h · 25 €"), axis: .vertical)
                }
            }

            Section("Route on map") {
                if step.route.count > 1 {
                    Text("\(step.route.count) points · \(step.routeKm, specifier: "%.1f") km drawn").foregroundStyle(.secondary)
                }
                HStack {
                    Button(tool == .drawRoute ? "Drawing…" : (step.route.isEmpty ? "Draw route" : "Continue route")) {
                        tool = .drawRoute
                    }
                    .disabled(tool == .drawRoute)
                    Button("Undo point") { _ = step.route.popLast(); step.routeEle = nil }.disabled(step.route.isEmpty)
                    Button("Clear") { step.route = []; step.routeEle = nil }.disabled(step.route.isEmpty)
                }
                Button("Import GPX…") { importGPX() }
                if let gpxError { Text(gpxError).foregroundStyle(.red).font(.caption) }
            }

            Section("Notes") {
                TextEditor(text: $step.notes).frame(minHeight: 70).font(.body)
            }
            Section("Links") { LinksEditor(links: $step.links) }
        }
        .formStyle(.grouped)
    }

    private func metres(_ value: Binding<Int?>) -> some View {
        HStack {
            TextField("m", value: value, format: .number).frame(width: 70).multilineTextAlignment(.trailing)
            Text("m").foregroundStyle(.secondary)
        }
    }

    private func importGPX() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let track = GPX.read(url), track.points.count > 1 else {
            gpxError = "Couldn't read any route points from that file."
            return
        }
        gpxError = nil
        step.route = track.points
        step.routeEle = track.ele.isEmpty ? nil : track.ele
        if let up = track.ascent { step.ascent = up }
        if let down = track.descent { step.descent = down }
    }
}

// MARK: - Map point

struct PointInspector: View {
    @Binding var point: MapPoint
    var allowKind: (PointKind, UUID?) -> Bool = { _, _ in true }
    var onDelete: () -> Void

    var body: some View {
        Form {
            Section("Map point") {
                Picker("Type", selection: Binding(
                    get: { point.kind },
                    set: { new in if allowKind(new, point.id) { point.kind = new } })) {
                    ForEach(PointGroup.allCases) { g in Section(g.title) { ForEach(g.kinds) { Label($0.title, systemImage: $0.symbol).tag($0) } } }
                }
                TextField("Name", text: $point.name, prompt: Text(point.kind.title))
                Text(point.coord.text).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section("Notes") {
                TextEditor(text: $point.notes).frame(minHeight: 90).font(.body)
            }
            Section("Links") { LinksEditor(links: $point.links) }
            Section {
                Button("Delete point", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
    }
}
