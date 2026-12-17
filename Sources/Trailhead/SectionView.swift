import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// One hike / park: header, then the map with points and details, or the summary.
struct SectionView: View {
    @Binding var section: TripSection

    @State private var selected: MapRef?
    @State private var tool: MapTool = .select
    @AppStorage("showTrails") private var showTrails = true
    @AppStorage("mapStyle") private var mapStyle: MapStyle = .osm
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var visible = VisibleRegion()
    @State private var trails: [TrailInfo] = []
    @State private var trailsLoading = false
    @State private var groupFilter: Set<PointGroup> = []   // empty = all groups
    @State private var showSummary = false
    @State private var onlyOneWarning: (title: String, message: String)?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if showSummary {
                SummaryView(section: $section)
            } else {
            HSplitView {
                VStack(spacing: 0) {
                    mapBar
                    MapCanvas(section: section, selected: selected, tool: tool,
                              showTrails: showTrails, style: mapStyle, searchResults: results,
                              pointFilter: Set(groupFilter.flatMap(\.kinds)),
                              onMovePoint: movePoint, onQuickAdd: addPoint,
                              onTap: mapTapped, onSelect: { sel in
                                  selected = sel
                                  if case .addPoint = tool {} else { tool = .select }
                              },
                              onRegion: { visible.region = $0 },
                              onTrailClick: lookUpTrails)
                        .overlay(alignment: .bottomLeading) { if showTrails { TrailLegend() } }
                }
                .frame(minWidth: 420)

                VSplitView {
                    PointsPanel(section: $section, filter: $groupFilter, selected: $selected, allowKind: allowKind)
                        .frame(minHeight: 160, idealHeight: 300)
                    Inspector(section: $section, selected: $selected, tool: $tool, results: $results,
                              trails: trails, trailsLoading: trailsLoading, allowKind: allowKind)
                        .frame(minHeight: 200)
                }
                .frame(minWidth: 300, idealWidth: 340, maxWidth: 440)
            }
            }
        }
        .navigationTitle(section.displayName)
        .background {
            // Esc stops dropping pins / drawing
            Button("") { tool = .select }.keyboardShortcut(.escape, modifiers: []).opacity(0)
        }
        .alert(onlyOneWarning?.title ?? "", isPresented: Binding(
            get: { onlyOneWarning != nil }, set: { if !$0 { onlyOneWarning = nil } })) {
            Button("OK") { onlyOneWarning = nil }
        } message: {
            Text(onlyOneWarning?.message ?? "")
        }
        .onDeleteCommand {
            if case .point(let id) = selected {
                section.points.removeAll { $0.id == id }
                selected = nil
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: section.kind.symbol).foregroundStyle(.secondary)
            TextField("Name", text: $section.name, prompt: Text("Hike or park name"))
                .textFieldStyle(.plain).font(.title2.weight(.semibold))
            Picker("", selection: $section.kind) {
                ForEach(SectionKind.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 140)
            if section.hikeDays > 0 {
                Text("\(section.hikeDays) days · \(section.hikeKm, specifier: "%.1f") km")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            Picker("", selection: $showSummary) {
                Label("Map", systemImage: "map").tag(false)
                Label("Summary", systemImage: "list.number").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: Map toolbar

    private var mapBar: some View {
        HStack(spacing: 8) {
            if tool == .placeStop {
                toolBadge("Click the map to place this stop")
            } else if tool == .drawRoute {
                toolBadge("Click the map to add route points")
            }

            Spacer()

            TextField("Search places, hotels…", text: $query)
                .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                .onSubmit(search)
            if searching { ProgressView().controlSize(.small) }
            if !results.isEmpty {
                Button { results = []; if case .search = selected { selected = nil } } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless).help("Clear search results")
            }

            Toggle("Trails", isOn: $showTrails).toggleStyle(.button).help("OpenStreetMap hiking routes")
            MapStyleMenu(style: $mapStyle)
        }
        .controlSize(.small)
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    /// Only one trailhead and one trail finish per hike: warns and says no to a second one.
    private func allowKind(_ kind: PointKind, for id: UUID?) -> Bool {
        guard let other = section.conflict(for: kind, excluding: id) else { return true }
        onlyOneWarning = (
            "Only one \(kind.title.lowercased()) per hike",
            "This hike already has one: “\(other.displayName)”. Drag that pin to the new place, change its type, or delete it first.")
        return false
    }

    private func addPoint(_ kind: PointKind, _ c: CLLocationCoordinate2D) {
        guard allowKind(kind, for: nil) else { return }
        let pt = MapPoint(kind: kind, coord: Coord(c))
        section.points.append(pt)
        selected = .point(pt.id)
        if !groupFilter.isEmpty { groupFilter.insert(kind.group) } // keep the new pin visible
    }

    private func movePoint(_ id: UUID, _ c: Coord) {
        guard let i = section.points.firstIndex(where: { $0.id == id }) else { return }
        section.points[i].coord = c
    }

    private func toolBadge(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text)
            Button("Done") { tool = .select }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Color.accentColor.opacity(0.15), in: Capsule())
    }

    // MARK: Map clicks

    private func mapTapped(_ c: CLLocationCoordinate2D) {
        switch tool {
        case .select, .pick:
            break
        case .addPoint(let kind):
            addPoint(kind, c) // stays in drop mode for the next pin
        case .placeStop:
            guard case .step(let id) = selected, let i = section.steps.firstIndex(where: { $0.id == id }) else { return }
            section.steps[i].coord = Coord(c)
            tool = .select
        case .drawRoute:
            guard case .step(let id) = selected, let i = section.steps.firstIndex(where: { $0.id == id }) else { return }
            // Start the route at the previous stop, if it's on the map
            if section.steps[i].route.isEmpty, i > 0, let start = section.steps[i - 1].coord {
                section.steps[i].route.append(start)
            }
            section.steps[i].route.append(Coord(c))
            section.steps[i].routeEle = nil // drawn by hand: heights unknown
        }
    }

    // MARK: Trail details

    private func lookUpTrails(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) {
        trailsLoading = true
        trails = []
        selected = .trails
        TrailLookup.routes(near: a, b) { found in
            trails = found
            trailsLoading = false
        }
    }

    // MARK: Search (OpenStreetMap)

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        PlaceSearch.run(q, near: visible.region) { items in
            searching = false
            results = items
            if !results.isEmpty { selected = nil }
        }
    }
}

/// Remembers what the map shows, without redrawing the page every time it moves.
final class VisibleRegion {
    var region: MKCoordinateRegion?
}
