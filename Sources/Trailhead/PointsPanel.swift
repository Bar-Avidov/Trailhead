import SwiftUI

/// All map points of a hike in your order (drag rows to reorder), with group filters.
/// The filter also decides which pins the map shows.
struct PointsPanel: View {
    @Binding var section: TripSection
    @Binding var filter: Set<PointGroup>    // empty = all
    @Binding var selected: MapRef?
    var allowKind: (PointKind, UUID?) -> Bool = { _, _ in true }
    @State private var listSelection: UUID?

    var body: some View {
        let all = section.orderedPoints()
        let shown = all.filter { filter.isEmpty || filter.contains($0.point.kind.group) }
        let groupsPresent = PointGroup.allCases.filter { g in all.contains { $0.point.kind.group == g } }

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Points").font(.headline)
                Text("\(shown.count)\(filter.isEmpty ? "" : " of \(all.count)")").foregroundStyle(.secondary)
                Spacer()
                if section.hasTrailLine && all.count > 1 {
                    Button { section.sortPointsAlongTrail() } label: {
                        Label("Sort along trail", systemImage: "arrow.down.to.line")
                    }
                    .controlSize(.small)
                    .help("Put the points in walking order, by km from the start")
                }
            }

            if !groupsPresent.isEmpty {
                FlowLayout(spacing: 5) {
                    chip(title: "All", count: all.count, color: .secondary, active: filter.isEmpty) { filter = [] }
                    ForEach(groupsPresent) { g in
                        chip(title: g.title, symbol: g.symbol, count: all.filter { $0.point.kind.group == g }.count,
                             color: Color(nsColor: g.color), active: filter.contains(g)) {
                            if filter.contains(g) { filter.remove(g) } else { filter.insert(g) }
                        }
                    }
                }
            }

            if all.isEmpty {
                Text("Right-click the map to add a point.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    List(selection: $listSelection) {
                        ForEach(shown) { p in row(p).tag(p.id).id(p.id) }
                            .onMove { from, to in move(shown.map(\.id), from, to) }
                    }
                    .listStyle(.plain)
                    .onChange(of: listSelection) { _, id in
                        if let id, selected != .point(id) { selected = .point(id) }
                    }
                    .onChange(of: selected) { _, new in
                        if case .point(let id) = new {
                            listSelection = id
                            withAnimation { proxy.scrollTo(id) }
                        } else {
                            listSelection = nil
                        }
                    }
                }
                Text("Drag a row to change its place.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
    }

    // MARK: Pieces

    private func chip(title: String, symbol: String? = nil, count: Int, color: Color, active: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
                Text("\(count)").foregroundStyle(active ? .white.opacity(0.8) : .secondary)
            }
            .font(.caption)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .foregroundStyle(active ? .white : color)
            .background(active ? color : color.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func row(_ p: PlacedPoint) -> some View {
        HStack(alignment: .top, spacing: 8) {
                Text("\(p.number)")
                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Color(nsColor: p.point.kind.color), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: p.point.kind.symbol).foregroundStyle(Color(nsColor: p.point.kind.color))
                        Text(p.point.displayName)
                    }
                    if !p.whereText.isEmpty {
                        Text(p.whereText).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if !p.point.notes.isEmpty {
                        Text(p.point.notes).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).padding(.top, 3)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .contextMenu {
            Menu("Change type") {
                ForEach(PointGroup.allCases) { g in
                    Section(g.title) {
                        ForEach(g.kinds) { k in
                            Button { setKind(p.id, k) } label: { Label(k.title, systemImage: k.symbol) }
                        }
                    }
                }
            }
            Button("Delete", role: .destructive) {
                if selected == .point(p.id) { selected = nil }
                section.points.removeAll { $0.id == p.id }
            }
        }
    }

    /// Moves rows within what's shown, then writes that order back into the full list
    /// (points hidden by the filter keep their places).
    private func move(_ shownIDs: [UUID], _ from: IndexSet, _ to: Int) {
        var reordered = shownIDs
        reordered.move(fromOffsets: from, toOffset: to)
        let shownSet = Set(shownIDs)
        let slots = section.points.indices.filter { shownSet.contains(section.points[$0].id) }
        let byID = Dictionary(uniqueKeysWithValues: section.points.map { ($0.id, $0) })
        var points = section.points
        for (slot, id) in zip(slots, reordered) { points[slot] = byID[id]! }
        section.points = points
    }

    private func setKind(_ id: UUID, _ k: PointKind) {
        guard allowKind(k, id), let i = section.points.firstIndex(where: { $0.id == id }) else { return }
        section.points[i].kind = k
    }
}
