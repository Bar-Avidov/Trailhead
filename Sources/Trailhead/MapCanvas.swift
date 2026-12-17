import SwiftUI
import MapKit

// MARK: - What the map can be doing when you click it

enum MapTool: Hashable {
    case select
    case addPoint(PointKind)
    case placeStop      // put the selected stop on the map
    case drawRoute      // add route points to the selected leg
    case pick           // just report the clicked spot (used by the hike pages)
}

/// Something selectable on the map or in the strip.
enum MapRef: Hashable {
    case step(UUID)
    case point(UUID)
    case search(Int)
    case trails         // marked trails found where you clicked
}

// MARK: - OpenStreetMap tile layers

/// The base map you look at. Everything except Apple is drawn from OpenStreetMap data.
enum MapStyle: String, CaseIterable, Identifiable {
    case apple, osm, outdoor, topo, humanitarian, clean
    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: "Apple Maps"
        case .osm: "OpenStreetMap"
        case .outdoor: "Outdoor (CyclOSM)"
        case .topo: "Topographic"
        case .humanitarian: "Humanitarian"
        case .clean: "Clean (Voyager)"
        }
    }

    var detail: String {
        switch self {
        case .apple: "Apple's own map"
        case .osm: "Classic OSM look: green forests, paths, huts"
        case .outdoor: "Paths, springs, shelters and hill shading"
        case .topo: "Contour lines and peaks"
        case .humanitarian: "Strong colours, clear villages and tracks"
        case .clean: "Soft, calm colours"
        }
    }

    /// Tile address, or nil for Apple's own map.
    var template: String? {
        switch self {
        case .apple: nil
        case .osm: "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
        case .outdoor: "https://a.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png"
        case .topo: "https://tile.opentopomap.org/{z}/{x}/{y}.png"
        case .humanitarian: "https://a.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png"
        case .clean: "https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}@2x.png"
        }
    }

    var maxZoom: Int { self == .topo ? 17 : 19 }
}

/// Loads OpenStreetMap tiles with a polite User-Agent and on-disk caching.
final class OSMTileOverlay: MKTileOverlay {
    /// See-through marked hiking routes (Waymarked Trails), drawn on top of any base map.
    static func trails() -> OSMTileOverlay {
        let o = OSMTileOverlay(urlTemplate: "https://tile.waymarkedtrails.org/hiking/{z}/{x}/{y}.png")
        o.canReplaceMapContent = false
        o.maximumZ = 17
        return o
    }

    /// A full base map that replaces Apple's.
    static func base(_ style: MapStyle) -> OSMTileOverlay? {
        guard let t = style.template else { return nil }
        let o = OSMTileOverlay(urlTemplate: t)
        o.canReplaceMapContent = true
        o.maximumZ = style.maxZoom
        if t.contains("@2x") { o.tileSize = CGSize(width: 512, height: 512) }
        return o
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        var req = URLRequest(url: url(forTilePath: path))
        req.setValue("Trailhead/1.0 (personal trip planner, macOS)", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .returnCacheDataElseLoad
        URLSession.shared.dataTask(with: req) { data, _, error in result(data, error) }.resume()
    }
}

// MARK: - Map items

final class PinAnnotation: NSObject, MKAnnotation {
    let ref: MapRef
    dynamic var coordinate: CLLocationCoordinate2D
    let title: String?
    let color: NSColor
    let symbol: String
    var number: Int?          // order along the trail, shown on the pin

    init(ref: MapRef, coord: CLLocationCoordinate2D, title: String, color: NSColor, symbol: String) {
        self.ref = ref; self.coordinate = coord; self.title = title; self.color = color; self.symbol = symbol
    }
}

final class LegLine: MKPolyline {
    var isHike = false
    var isSelected = false
    var isHighlight = false   // a found trail, drawn bright on top
}

// MARK: - The map view (AppKit MKMapView, because SwiftUI's Map can't show tile layers)

struct MapCanvas: NSViewRepresentable {
    var section: TripSection
    var selected: MapRef?
    var tool: MapTool
    var showTrails: Bool
    var style: MapStyle
    var searchResults: [MKMapItem]
    var highlight: [Coord] = []
    var pointFilter: Set<PointKind> = []   // empty = show every kind
    var onMovePoint: (UUID, Coord) -> Void = { _, _ in }
    var onQuickAdd: (PointKind, CLLocationCoordinate2D) -> Void = { _, _ in }
    var onTap: (CLLocationCoordinate2D) -> Void
    var onSelect: (MapRef) -> Void
    var onRegion: (MKCoordinateRegion) -> Void = { _ in }
    var onTrailClick: (CLLocationCoordinate2D, CLLocationCoordinate2D) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = true
        map.showsScale = true
        map.showsZoomControls = true
        map.pointOfInterestFilter = .includingAll
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        click.delaysPrimaryMouseButtonEvents = false
        click.delegate = context.coordinator
        map.addGestureRecognizer(click)
        let right = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.rightClicked(_:)))
        right.buttonMask = 0x2
        map.addGestureRecognizer(right)
        context.coordinator.map = map
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        context.coordinator.update(self)
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate, NSGestureRecognizerDelegate {
        var parent: MapCanvas
        weak var map: MKMapView?

        private var lastSection: TripSection?
        private var lastSelected: MapRef?
        private var lastLayers: (Bool, MapStyle)?
        private var lastResultCount = -1
        private var lastHighlight: [Coord] = []
        private var lastFilter: Set<PointKind> = []
        private var didFitOnce = false
        private var updating = false

        init(_ parent: MapCanvas) { self.parent = parent }

        func update(_ new: MapCanvas) {
            parent = new
            guard let map else { return }
            updating = true
            defer { updating = false }

            // Tile layers
            if lastLayers == nil || lastLayers! != (new.showTrails, new.style) {
                map.removeOverlays(map.overlays.filter { $0 is MKTileOverlay })
                if let base = OSMTileOverlay.base(new.style) { map.insertOverlay(base, at: 0, level: .aboveRoads) }
                if new.showTrails { map.addOverlay(OSMTileOverlay.trails(), level: .aboveRoads) }
                lastLayers = (new.showTrails, new.style)
            }

            // Pins and route lines: rebuild only when something changed
            let searchChanged = new.searchResults.count != lastResultCount
            let highlightChanged = new.highlight != lastHighlight || new.pointFilter != lastFilter
            if new.section != lastSection || new.selected != lastSelected || searchChanged || highlightChanged {
                rebuild(map, new)
            }

            // Move the camera
            if !didFitOnce {
                didFitOnce = true
                fit(map, rects: allRects(new))
            } else if highlightChanged && new.highlight.count > 1 && new.highlight != lastHighlight {
                fit(map, rects: new.highlight.map { pointRect($0.cl) })
            } else if searchChanged && !new.searchResults.isEmpty {
                fit(map, rects: new.searchResults.map { pointRect($0.placemark.coordinate) })
            } else if new.selected != lastSelected, let sel = new.selected {
                let rects = rects(for: sel, in: new)
                if !rects.isEmpty, !isVisible(map, rects) { fit(map, rects: rects) }
            }

            lastSection = new.section
            lastSelected = new.selected
            lastResultCount = new.searchResults.count
            lastHighlight = new.highlight
            lastFilter = new.pointFilter
        }

        private func rebuild(_ map: MKMapView, _ p: MapCanvas) {
            map.removeAnnotations(map.annotations)
            map.removeOverlays(map.overlays.filter { $0 is LegLine })
            if p.highlight.count > 1 {
                var coords = p.highlight.map(\.cl)
                let line = LegLine(coordinates: &coords, count: coords.count)
                line.isHighlight = true
                map.addOverlay(line, level: .aboveLabels)
            }

            var pins: [PinAnnotation] = []
            for placed in p.section.orderedPoints() {
                let pt = placed.point
                guard p.pointFilter.isEmpty || p.pointFilter.contains(pt.kind) else { continue }
                let pin = PinAnnotation(ref: .point(pt.id), coord: pt.coord.cl, title: pt.displayName,
                                        color: pt.kind.color, symbol: pt.kind.symbol)
                pin.number = placed.number
                pins.append(pin)
            }
            for step in p.section.steps {
                if step.kind == .stop, let c = step.coord {
                    pins.append(PinAnnotation(ref: .step(step.id), coord: c.cl, title: p.section.label(of: step),
                                              color: .darkGray, symbol: step.role.symbol))
                }
                if step.kind == .leg, step.route.count > 1 {
                    var coords = step.route.map(\.cl)
                    let line = LegLine(coordinates: &coords, count: coords.count)
                    line.isHike = step.isHike
                    line.isSelected = p.selected == .step(step.id)
                    line.title = p.section.label(of: step)
                    map.addOverlay(line, level: .aboveLabels)
                }
                // While drawing, show the selected leg's route points as small dots
                if step.kind == .leg, p.selected == .step(step.id), p.tool == .drawRoute {
                    for (i, c) in step.route.enumerated() {
                        pins.append(PinAnnotation(ref: .step(step.id), coord: c.cl, title: "\(i + 1)",
                                                  color: .systemRed, symbol: "circle.fill"))
                    }
                }
            }
            for (i, item) in p.searchResults.enumerated() {
                pins.append(PinAnnotation(ref: .search(i), coord: item.placemark.coordinate, title: item.name ?? "Result",
                                          color: .systemYellow, symbol: "magnifyingglass"))
            }
            map.addAnnotations(pins)

            if let sel = p.selected, let pin = pins.first(where: { $0.ref == sel && $0.symbol != "circle.fill" }) {
                map.selectAnnotation(pin, animated: false)
            }
        }

        // MARK: Camera helpers

        private func pointRect(_ c: CLLocationCoordinate2D) -> MKMapRect {
            let p = MKMapPoint(c)
            return MKMapRect(x: p.x, y: p.y, width: 0, height: 0)
        }

        private func rects(for ref: MapRef, in p: MapCanvas) -> [MKMapRect] {
            switch ref {
            case .point(let id):
                return p.section.points.filter { $0.id == id }.map { pointRect($0.coord.cl) }
            case .step(let id):
                guard let s = p.section.steps.first(where: { $0.id == id }) else { return [] }
                if let c = s.coord { return [pointRect(c.cl)] }
                return s.route.map { pointRect($0.cl) }
            case .search(let i):
                return i < p.searchResults.count ? [pointRect(p.searchResults[i].placemark.coordinate)] : []
            case .trails:
                return []
            }
        }

        private func allRects(_ p: MapCanvas) -> [MKMapRect] {
            var r = p.section.points.map { pointRect($0.coord.cl) }
            for s in p.section.steps {
                if let c = s.coord { r.append(pointRect(c.cl)) }
                r += s.route.map { pointRect($0.cl) }
            }
            return r
        }

        private func fit(_ map: MKMapView, rects: [MKMapRect]) {
            guard var u = rects.first else { return }
            for r in rects.dropFirst() { u = u.union(r) }
            let minSize = 4000.0 // map points; keeps single pins from zooming in too far
            if u.width < minSize { u = u.insetBy(dx: -(minSize - u.width) / 2, dy: 0) }
            if u.height < minSize { u = u.insetBy(dx: 0, dy: -(minSize - u.height) / 2) }
            map.setVisibleMapRect(u, edgePadding: NSEdgeInsets(top: 60, left: 60, bottom: 60, right: 60), animated: true)
        }

        private func isVisible(_ map: MKMapView, _ rects: [MKMapRect]) -> Bool {
            rects.allSatisfy { map.visibleMapRect.contains(MKMapPoint(x: $0.midX, y: $0.midY)) }
        }

        // MARK: Clicks

        @objc func clicked(_ g: NSClickGestureRecognizer) {
            guard let map else { return }
            let pt = g.location(in: map)
            if parent.tool != .select {
                if case .addPoint = parent.tool, isOnPin(map, pt) { return } // clicking a pin selects it
                parent.onTap(map.convert(pt, toCoordinateFrom: map))
                return
            }
            // Select mode: a click on empty map (not a pin) looks up marked trails there
            guard parent.showTrails, !isOnPin(map, pt) else { return }
            let r: CGFloat = 8 // pixels around the click
            let a = map.convert(CGPoint(x: pt.x - r, y: pt.y - r), toCoordinateFrom: map)
            let b = map.convert(CGPoint(x: pt.x + r, y: pt.y + r), toCoordinateFrom: map)
            parent.onTrailClick(a, b)
        }

        private func isOnPin(_ map: MKMapView, _ pt: CGPoint) -> Bool {
            var v = map.hitTest(map.convert(pt, to: map.superview))
            while let view = v {
                if view is MKAnnotationView { return true }
                if view === map { return false }
                v = view.superview
            }
            return false
        }

        func gestureRecognizer(_ g: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer) -> Bool { true }

        // MARK: MKMapViewDelegate

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tiles)
            }
            if let line = overlay as? LegLine, line.isHighlight {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = NSColor.systemYellow.withAlphaComponent(0.9)
                r.lineWidth = 9
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            if let line = overlay as? LegLine {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = line.isHike ? NSColor.systemGreen.blended(withFraction: 0.25, of: .black) : .systemGray
                r.lineWidth = line.isSelected ? 6 : 4
                if !line.isHike { r.lineDashPattern = [8, 6] }
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? PinAnnotation else { return nil }
            if pin.symbol == "circle.fill" { // route-point dot
                let v = MKAnnotationView(annotation: pin, reuseIdentifier: "dot")
                v.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 9, weight: .regular).applying(.init(paletteColors: [.systemRed])))
                v.canShowCallout = false
                return v
            }
            let v = (mapView.dequeueReusableAnnotationView(withIdentifier: "pin") as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: pin, reuseIdentifier: "pin")
            v.annotation = pin
            v.markerTintColor = pin.color
            if let n = pin.number {
                v.glyphImage = nil
                v.glyphText = "\(n)"
            } else {
                v.glyphText = nil
                v.glyphImage = NSImage(systemSymbolName: pin.symbol, accessibilityDescription: nil)
            }
            // Map points can be dragged to a better spot
            if case .point = pin.ref { v.isDraggable = true } else { v.isDraggable = false }
            v.titleVisibility = .adaptive
            v.displayPriority = .required
            v.canShowCallout = false
            return v
        }

        func mapView(_ mapView: MKMapView, annotationView view: MKAnnotationView,
                     didChange newState: MKAnnotationView.DragState, fromOldState oldState: MKAnnotationView.DragState) {
            guard newState == .ending || newState == .canceling else { return }
            view.dragState = .none
            if newState == .ending, let pin = view.annotation as? PinAnnotation, case .point(let id) = pin.ref {
                parent.onMovePoint(id, Coord(pin.coordinate))
            }
        }

        // MARK: Right-click: quick "add a point here" menu

        private var quickAddSpot: CLLocationCoordinate2D?

        @objc func rightClicked(_ g: NSClickGestureRecognizer) {
            guard let map else { return }
            let pt = g.location(in: map)
            quickAddSpot = map.convert(pt, toCoordinateFrom: map)
            let menu = NSMenu()
            let header = NSMenuItem(title: "Add point here", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            func item(_ kind: PointKind) -> NSMenuItem {
                let item = NSMenuItem(title: kind.title, action: #selector(quickAdd(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = kind.rawValue
                item.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(paletteColors: [kind.color]))
                return item
            }
            for group in PointGroup.allCases {
                let sub = NSMenu()
                group.kinds.forEach { sub.addItem(item($0)) }
                let groupItem = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
                groupItem.image = NSImage(systemSymbolName: group.symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(paletteColors: [group.color]))
                groupItem.submenu = sub
                menu.addItem(groupItem)
            }
            menu.popUp(positioning: nil, at: pt, in: map)
        }

        @objc private func quickAdd(_ item: NSMenuItem) {
            guard let raw = item.representedObject as? String, let kind = PointKind(rawValue: raw),
                  let spot = quickAddSpot else { return }
            parent.onQuickAdd(kind, spot)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            parent.onRegion(mapView.region)
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard !updating, let pin = view.annotation as? PinAnnotation, pin.symbol != "circle.fill" else { return }
            parent.onSelect(pin.ref)
        }
    }
}

// MARK: - Style menu

struct MapStyleMenu: View {
    @Binding var style: MapStyle

    var body: some View {
        Menu {
            Picker("Map style", selection: $style) {
                ForEach(MapStyle.allCases) { s in
                    Text("\(s.title) — \(s.detail)").tag(s)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(style.title, systemImage: "map")
        }
        .fixedSize()
        .help("Map style")
    }
}
