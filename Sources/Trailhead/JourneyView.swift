import SwiftUI
import MapKit
import CoreLocation

/// The trip's journey: a timeline of places, transport and hikes on the left, the trip map on the right.
struct JourneyView: View {
    @Binding var trip: Trip
    var onOpenSection: (UUID) -> Void

    @State private var selectedID: UUID?
    enum PlaceTarget { case place, from, to }
    @State private var placeTarget: PlaceTarget?   // next map click sets this position of the selected line
    private var placing: Bool { placeTarget != nil }
    @AppStorage("showTrails") private var showTrails = true
    @AppStorage("mapStyle") private var mapStyle: MapStyle = .osm

    var body: some View {
        HSplitView {
            VSplitView {
                timeline.frame(minHeight: 220, idealHeight: 420)
                editor.frame(minHeight: 180)
            }
            .frame(minWidth: 320, idealWidth: 360, maxWidth: 460)

            MapCanvas(section: preview, selected: mapSelection, tool: placing ? .placeStop : .select,
                      showTrails: showTrails, style: mapStyle, searchResults: [],
                      onQuickAdd: { kind, c in addPlace(kind == .airport ? .airport : .town, at: Coord(c), name: kind == .town || kind == .airport ? "" : kind.title) },
                      onTap: { c in
                          guard placing, let i = index(of: selectedID) else { return }
                          var items = trip.fullJourney
                          switch placeTarget {
                          case .from: items[i].fromCoord = Coord(c)
                          case .to: items[i].toCoord = Coord(c)
                          default: items[i].coord = Coord(c)
                          }
                          trip.journey = items
                          placeTarget = nil
                      },
                      onSelect: { ref in
                          switch ref {
                          case .point(let id), .step(let id): selectedID = itemID(forMapID: id)
                          default: break
                          }
                      })
                .overlay(alignment: .topTrailing) {
                    HStack {
                        if placing {
                            Text("Click the map to place it").padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.regularMaterial, in: Capsule())
                            Button("Cancel") { placeTarget = nil }
                        }
                        Toggle("Trails", isOn: $showTrails).toggleStyle(.button)
                        MapStyleMenu(style: $mapStyle)
                    }
                    .controlSize(.small).padding(8)
                }
                .frame(minWidth: 420)
        }
        .background {
            Button("") { placeTarget = nil }.keyboardShortcut(.escape, modifiers: []).opacity(0)
        }
    }

    // MARK: Timeline

    private var timeline: some View {
        let items = trip.fullJourney
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Journey").font(.headline)
                Spacer()
                Menu {
                    Section("Place") {
                        ForEach(JourneyPlaceKind.allCases) { k in
                            Button { addPlace(k) } label: { Label(k.title, systemImage: k.symbol) }
                        }
                    }
                    Section("Transport") {
                        ForEach(LegMode.allCases.filter { $0 != .hike }) { m in
                            Button { addTransport(m) } label: { Label(m.title, systemImage: m.symbol) }
                        }
                    }
                } label: { Label("Add", systemImage: "plus") }
                    .fixedSize()
            }
            .padding(10)

            if items.isEmpty {
                Text("Start with the airport you fly into: Add → Airport. Hikes of this trip appear here by themselves.")
                    .foregroundStyle(.secondary).padding(10)
                Spacer()
            } else {
                List(selection: $selectedID) {
                    ForEach(items) { item in row(item).tag(item.id) }
                        .onMove { from, to in
                            var all = trip.fullJourney
                            all.move(fromOffsets: from, toOffset: to)
                            trip.journey = all
                        }
                }
                .listStyle(.plain)
                Text("Drag rows to change the order. Right-click the map to add a place there.")
                    .font(.caption).foregroundStyle(.secondary).padding(8)
            }
        }
    }

    @ViewBuilder private func row(_ item: JourneyItem) -> some View {
        switch item.kind {
        case .place:
            HStack(spacing: 8) {
                Image(systemName: item.placeKind.symbol)
                    .foregroundStyle(Color(nsColor: item.placeKind.pointKind.color)).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.placeLabel).fontWeight(.medium)
                    if item.coord == nil {
                        Text("Not on the map yet").font(.caption).foregroundStyle(.orange)
                    } else if !item.notes.isEmpty {
                        Text(item.notes).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.vertical, 2)
            .contextMenu { deleteButton(item) }
        case .transport:
            HStack(spacing: 8) {
                Image(systemName: item.mode.symbol)
                    .foregroundStyle(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(item.mode.title).fontWeight(.medium)
                        Text([item.name, item.duration, item.price].filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let ft = item.fromToLabel { Text(ft).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            .padding(.vertical, 2)
            .contextMenu { deleteButton(item) }
        case .section:
            if let sec = trip.sections.first(where: { $0.id == item.sectionID }) {
                HStack(spacing: 8) {
                    Image(systemName: sec.kind.symbol)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(sec.displayName).fontWeight(.semibold)
                        Text(sectionLine(sec)).font(.caption)
                    }
                    Spacer()
                    Button("Open") { onOpenSection(sec.id) }.controlSize(.small)
                }
                .padding(8)
                .foregroundStyle(Color(nsColor: NSColor.systemGreen.blended(withFraction: 0.45, of: .black) ?? .systemGreen))
                .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func sectionLine(_ sec: TripSection) -> String {
        var parts: [String] = []
        let head = sec.points.first { $0.kind == .trailhead }?.displayName
        let end = sec.points.first { $0.kind == .trailEnd }?.displayName
        if let head, let end { parts.append("\(head) → \(end)") }
        if sec.hikeDays > 0 { parts.append("\(sec.hikeDays) days") }
        if sec.hikeKm > 0 { parts.append(String(format: "%.1f km", sec.hikeKm)) }
        return parts.isEmpty ? sec.kind.title : parts.joined(separator: " · ")
    }

    private func deleteButton(_ item: JourneyItem) -> some View {
        Button("Delete", role: .destructive) {
            trip.journey = trip.fullJourney.filter { $0.id != item.id }
            if selectedID == item.id { selectedID = nil }
        }
    }

    // MARK: Editor for the selected line

    @ViewBuilder private var editor: some View {
        if let i = index(of: selectedID) {
            let binding = Binding<JourneyItem>(
                get: { trip.fullJourney.indices.contains(i) ? trip.fullJourney[i] : JourneyItem(kind: .place) },
                set: { new in
                    var all = trip.fullJourney
                    guard all.indices.contains(i) else { return }
                    all[i] = new
                    trip.journey = all
                })
            switch binding.wrappedValue.kind {
            case .place: placeEditor(binding)
            case .transport: transportEditor(binding)
            case .section: sectionInfo(binding.wrappedValue)
            }
        } else {
            Text("Select a line to edit it.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func placeEditor(_ item: Binding<JourneyItem>) -> some View {
        Form {
            Section("Place") {
                Picker("Type", selection: item.placeKind) {
                    ForEach(JourneyPlaceKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                PlaceFinder(name: item.name, coord: item.coord, prompt: item.wrappedValue.placeKind == .airport ? "Tirana airport" : "Shkodër")
                Button(item.wrappedValue.coord == nil ? "Click on the map instead" : "Move on the map") { placeTarget = .place }
                    .buttonStyle(.link)
            }
            Section("Notes") { TextEditor(text: item.notes).frame(minHeight: 60).font(.body) }
            Section("Links") { LinksEditor(links: item.links) }
        }
        .formStyle(.grouped)
    }

    private func transportEditor(_ item: Binding<JourneyItem>) -> some View {
        Form {
            Section("Transport") {
                Picker("How", selection: item.mode) {
                    ForEach(LegMode.allCases.filter { $0 != .hike }) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                TextField("Name", text: item.name, prompt: Text("Furgon to Theth"))
            }
            Section("From") { endField(item, from: true) }
            Section("To") { endField(item, from: false) }
            Section("Details") {
                TextField("Duration", text: item.duration, prompt: Text("3 h"))
                TextField("Price", text: item.price, prompt: Text("15 €"))
                TextField("Timetable", text: item.schedule, prompt: Text("Daily 07:00 from Hotel Rozafa"), axis: .vertical)
            }
            Section("Notes") { TextEditor(text: item.notes).frame(minHeight: 60).font(.body) }
            Section("Links") { LinksEditor(links: item.links) }
        }
        .formStyle(.grouped)
    }

    /// Name + "Find on map" + "Click on the map" for one end of a transport line.
    private func endField(_ item: Binding<JourneyItem>, from: Bool) -> some View {
        let name = Binding<String>(
            get: { (from ? item.wrappedValue.fromName : item.wrappedValue.toName) ?? "" },
            set: { if from { item.wrappedValue.fromName = $0 } else { item.wrappedValue.toName = $0 } })
        let coord = Binding<Coord?>(
            get: { from ? item.wrappedValue.fromCoord : item.wrappedValue.toCoord },
            set: { if from { item.wrappedValue.fromCoord = $0 } else { item.wrappedValue.toCoord = $0 } })
        return VStack(alignment: .leading, spacing: 4) {
            PlaceFinder(name: name, coord: coord, prompt: from ? "Shkodër bus station" : "Theth")
            HStack {
                Button(coord.wrappedValue == nil ? "Click on the map instead" : "Move on the map") {
                    placeTarget = from ? .from : .to
                }
                .buttonStyle(.link)
                if coord.wrappedValue == nil {
                    Text("Empty: the line starts at the \(from ? "place before" : "place after") it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func sectionInfo(_ item: JourneyItem) -> some View {
        VStack(spacing: 10) {
            if let sec = trip.sections.first(where: { $0.id == item.sectionID }) {
                Text(sec.displayName).font(.headline)
                Text(sectionLine(sec)).foregroundStyle(.secondary)
                Button("Open \(sec.kind.title.lowercased())") { onOpenSection(sec.id) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Adding

    private func insertIndex() -> Int {
        let items = trip.fullJourney
        if let i = index(of: selectedID) { return i + 1 }
        return items.count
    }

    private func addPlace(_ kind: JourneyPlaceKind, at coord: Coord? = nil, name: String = "") {
        var all = trip.fullJourney
        var item = JourneyItem(kind: .place, name: name)
        item.placeKind = kind
        item.coord = coord
        all.insert(item, at: insertIndex())
        trip.journey = all
        selectedID = item.id
    }

    private func addTransport(_ mode: LegMode) {
        var all = trip.fullJourney
        var item = JourneyItem(kind: .transport)
        item.mode = mode
        all.insert(item, at: insertIndex())
        trip.journey = all
        selectedID = item.id
    }

    private func index(of id: UUID?) -> Int? {
        guard let id else { return nil }
        return trip.fullJourney.firstIndex { $0.id == id }
    }

    // MARK: Map

    /// Map ids: places use their own id; transport uses its id; hike routes use the hike leg ids.
    private func itemID(forMapID id: UUID) -> UUID? {
        let items = trip.fullJourney
        if items.contains(where: { $0.id == id }) { return id }
        if let t = items.first(where: { $0.kind == .transport && ($0.fromPinID == id || $0.toPinID == id) }) { return t.id }
        for item in items where item.kind == .section {
            if let sec = trip.sections.first(where: { $0.id == item.sectionID }),
               sec.steps.contains(where: { $0.id == id }) { return item.id }
        }
        return nil
    }

    private var mapSelection: MapRef? {
        guard let i = index(of: selectedID) else { return nil }
        let item = trip.fullJourney[i]
        switch item.kind {
        case .place: return .point(item.id)
        case .transport: return .step(item.id)
        case .section:
            let sec = trip.sections.first { $0.id == item.sectionID }
            return sec?.steps.first(where: \.isHike).map { .step($0.id) }
        }
    }

    /// Where a line of the journey begins and ends on the map.
    private func ends(_ item: JourneyItem) -> (start: Coord?, end: Coord?) {
        switch item.kind {
        case .place: return (item.coord, item.coord)
        case .transport: return (item.fromCoord, item.toCoord)
        case .section:
            guard let sec = trip.sections.first(where: { $0.id == item.sectionID }) else { return (nil, nil) }
            let route = sec.steps.filter(\.isHike).flatMap(\.route)
            let head = sec.points.first { $0.kind == .trailhead }?.coord
            let fin = sec.points.first { $0.kind == .trailEnd }?.coord
            return (head ?? route.first ?? sec.points.first?.coord, fin ?? route.last ?? sec.points.last?.coord)
        }
    }

    /// The whole trip as one map layer: places as pins, transport as dashed lines, hikes as green routes.
    private var preview: TripSection {
        let items = trip.fullJourney
        var sec = TripSection()
        // Pins in journey order (that's how they're numbered); a transport stop on top of a pin
        // that's already there (e.g. "From" = the airport above it) doesn't get a second pin.
        func add(_ id: UUID, _ kind: PointKind, _ name: String, _ c: Coord?) {
            guard let c else { return }
            if sec.points.contains(where: { CLLocation(latitude: $0.coord.lat, longitude: $0.coord.lon).distance(from: CLLocation(latitude: c.lat, longitude: c.lon)) < 150 }) { return }
            sec.points.append(MapPoint(id: id, kind: kind, name: name, coord: c))
        }
        for item in items {
            switch item.kind {
            case .place: add(item.id, item.placeKind.pointKind, item.placeLabel, item.coord)
            case .transport:
                add(item.fromPinID, item.mode.stopKind, item.fromName ?? "", item.fromCoord)
                add(item.toPinID, item.mode.stopKind, item.toName ?? "", item.toCoord)
            case .section: break
            }
        }
        for (i, item) in items.enumerated() {
            switch item.kind {
            case .transport:
                // Its own From / To, else the end of the line before and the start of the line after
                let from = item.fromCoord ?? items[..<i].reversed().lazy.compactMap { ends($0).end }.first
                let to = item.toCoord ?? items[(i + 1)...].lazy.compactMap { ends($0).start }.first
                var leg = Step(kind: .leg, mode: item.mode)
                leg.id = item.id
                leg.name = item.transportLabel
                if let from, let to { leg.route = [from, to] }
                sec.steps.append(leg)
            case .section:
                if let s = trip.sections.first(where: { $0.id == item.sectionID }) {
                    sec.steps += s.steps.filter { $0.isHike && $0.route.count > 1 }
                }
            case .place:
                break
            }
        }
        return sec
    }
}
