import SwiftUI
import Charts

/// The hike summary: per day, the stretches between landmarks with distance, climb, descent and time.
struct SummaryView: View {
    @Binding var section: TripSection
    @AppStorage("paceFactor") private var pace = 1.0
    @State private var fetching = false
    @State private var fetchFailed = false
    @State private var building = false
    @State private var buildError: String?
    @State private var confirmRebuild = false
    @State private var expandedDays: Set<Int> = []   // days whose stretches are open (all closed at first)

    var body: some View {
        let report = TrailSummary.report(section, pace: pace)
        let days = report.days
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                startEnd(report)
                routeBanner
                totals(days)
                if days.contains(where: { !$0.segments.isEmpty }) {
                    HStack {
                        Spacer()
                        Button(expandedDays.count == days.count ? "Hide all stretches" : "Show all stretches") {
                            expandedDays = expandedDays.count == days.count ? [] : Set(days.map(\.number))
                        }
                        .buttonStyle(.link)
                    }
                }
                if missingHeights { heightsBanner }

                ForEach(days) { dayCard($0) }
                Text("Walking time: DIN 33466 (4 km/h on the flat, 300 m/h up, 500 m/h down; the larger part plus half of the smaller). Breaks not included. Landmarks more than 1 km from the trail are left out.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    // MARK: Trailhead → trail finish

    private func startEnd(_ r: TrailSummary.Report) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Label(r.start ?? "Start of route", systemImage: PointKind.trailhead.symbol)
                    .foregroundStyle(r.start == nil ? Color.secondary : Color(nsColor: PointKind.trailhead.color))
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                Label(r.end ?? "End of route", systemImage: PointKind.trailEnd.symbol)
                    .foregroundStyle(r.end == nil ? Color.secondary : Color(nsColor: PointKind.trailEnd.color))
            }
            .font(.headline)
            ForEach(r.notes, id: \.self) { note in
                Text(note).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Build the route from the numbered points

    @ViewBuilder private var routeBanner: some View {
        let dayCount = (try? RouteFromPoints.plan(section).days.count) ?? 0
        if !section.hasTrailLine {
            VStack(alignment: .leading, spacing: 8) {
                Text("No route yet").font(.headline)
                if section.points.count >= 2 {
                    Text("Build it from your numbered points: it follows hiking trails from the trailhead to the trail finish, in your list order. Each campsite, hut or hotel ends a day (\(dayCount) day\(dayCount == 1 ? "" : "s") from your points).")
                        .foregroundStyle(.secondary)
                    buildButton("Build route from points")
                } else {
                    Text("Add points on the map (a trailhead, landmarks, campsites, a trail finish), then build the route from them here.")
                        .foregroundStyle(.secondary)
                }
                if let buildError { Text(buildError).foregroundStyle(.red) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        } else if section.points.count >= 2 {
            HStack {
                Button("Rebuild route from points…") { confirmRebuild = true }.disabled(building)
                if building { ProgressView().controlSize(.small); Text("Finding paths…").foregroundStyle(.secondary) }
                if let buildError { Text(buildError).foregroundStyle(.red) }
            }
            .alert("Rebuild the route?", isPresented: $confirmRebuild) {
                Button("Rebuild") { buildRoute() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The hiking days are replaced by a route through your points (\(dayCount) day\(dayCount == 1 ? "" : "s")). Transport before and after stays.")
            }
        }
    }

    private func buildButton(_ title: String) -> some View {
        HStack {
            Button(title) { buildRoute() }.disabled(building)
            if building { ProgressView().controlSize(.small); Text("Finding paths along the trails…").foregroundStyle(.secondary) }
        }
    }

    private func buildRoute() {
        building = true
        buildError = nil
        RouteFromPoints.build(section) { result in
            building = false
            switch result {
            case .success(let steps): RouteFromPoints.apply(steps, to: &section)
            case .failure(let e): buildError = e.localizedDescription
            }
        }
    }

    // MARK: Totals

    private func totals(_ days: [TrailSummary.Day]) -> some View {
        let km = days.map(\.km).reduce(0, +)
        let up = days.compactMap(\.up).reduce(0, +)
        let down = days.compactMap(\.down).reduce(0, +)
        let h = days.map(\.hours).reduce(0, +)
        return HStack(alignment: .top, spacing: 12) {
            stat("Days", "\(days.count)")
            stat("Distance", String(format: "%.1f km", km))
            stat("Climb", up > 0 ? "+\(Int(up)) m" : "–")
            stat("Descent", down > 0 ? "−\(Int(down)) m" : "–")
            stat("Walking time", TrailSummary.timeText(h))
            VStack(alignment: .leading, spacing: 4) {
                Text("Your pace").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $pace) {
                    Text("Fast (×0.8)").tag(0.8)
                    Text("Standard").tag(1.0)
                    Text("Heavy pack (×1.2)").tag(1.2)
                    Text("Photo stops (×1.4)").tag(1.4)
                    Text("Slow (×1.6)").tag(1.6)
                }
                .labelsHidden().frame(width: 170)
            }
            .padding(10)
            .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .padding(10)
        .frame(minWidth: 100, alignment: .leading)
        .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Missing heights

    private var missingHeights: Bool {
        section.steps.contains { $0.isHike && $0.route.count > 1 && $0.routeEle?.count != $0.route.count }
    }

    private var heightsBanner: some View {
        HStack {
            Image(systemName: "mountain.2").foregroundStyle(.orange)
            Text("Some days have no heights yet, so climb and time are rough.")
            Spacer()
            if fetching { ProgressView().controlSize(.small) }
            if fetchFailed { Text("Couldn't get heights. Try again.").foregroundStyle(.red) }
            Button("Get heights") { fetchHeights() }.disabled(fetching)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func fetchHeights() {
        let todo = section.steps.indices.filter {
            section.steps[$0].isHike && section.steps[$0].route.count > 1
                && section.steps[$0].routeEle?.count != section.steps[$0].route.count
        }
        guard !todo.isEmpty else { return }
        fetching = true
        fetchFailed = false
        var remaining = todo.count
        for i in todo {
            let id = section.steps[i].id
            Elevation.heights(for: section.steps[i].route) { result in
                if let (line, h) = result, let j = section.steps.firstIndex(where: { $0.id == id }) {
                    section.steps[j].route = line
                    section.steps[j].routeEle = h
                    let g = Elevation.gainLoss(h, along: line)
                    section.steps[j].ascent = Int(g.up.rounded())
                    section.steps[j].descent = Int(g.down.rounded())
                } else if result == nil {
                    fetchFailed = true
                }
                remaining -= 1
                if remaining == 0 { fetching = false }
            }
        }
    }

    // MARK: One day

    private func dayCard(_ d: TrailSummary.Day) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Day \(d.number)").font(.headline)
                if d.name != "Day \(d.number)" { Text(d.name).foregroundStyle(.secondary) }
                Spacer()
                Text(dayLine(d)).monospacedDigit().foregroundStyle(.secondary)
            }

            if d.profileEle.count > 1 {
                DayProfile(km: d.profileKm, ele: d.profileEle, markers: d.markers)
                    .frame(height: 120)
            }

            DisclosureGroup(isExpanded: expandedBinding(d.number)) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        Text("Stretch"); Text("km").gridColumnAlignment(.trailing)
                        Text("Up").gridColumnAlignment(.trailing); Text("Down").gridColumnAlignment(.trailing)
                        Text("Time").gridColumnAlignment(.trailing); Text("At km").gridColumnAlignment(.trailing)
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Divider()
                    ForEach(d.segments) { s in
                        GridRow {
                            HStack(spacing: 4) {
                                Text(s.from).foregroundStyle(.secondary)
                                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                                if let k = s.toKind {
                                    Image(systemName: k.symbol).foregroundStyle(Color(nsColor: k.color))
                                }
                                Text(s.to)
                            }
                            .lineLimit(1)
                            Text(String(format: "%.1f", s.km))
                            Text(s.up.map { "+\(Int($0))" } ?? "–")
                            Text(s.down.map { "−\(Int($0))" } ?? "–")
                            Text(TrailSummary.timeText(s.hours))
                            Text(String(format: "%.1f", s.startKm + s.km)).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                    }
                }
            } label: {
                Text("Stretches (\(d.segments.count))")
                    .font(.callout.weight(.medium))
                    .contentShape(Rectangle())
                    .onTapGesture { toggle(d.number) }
            }
        }
        .padding(14)
        .background(Color.gray.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func expandedBinding(_ day: Int) -> Binding<Bool> {
        Binding(get: { expandedDays.contains(day) },
                set: { open in if open { expandedDays.insert(day) } else { expandedDays.remove(day) } })
    }

    private func toggle(_ day: Int) {
        if expandedDays.contains(day) { expandedDays.remove(day) } else { expandedDays.insert(day) }
    }

    private func dayLine(_ d: TrailSummary.Day) -> String {
        var parts = [String(format: "%.1f km", d.km)]
        if let up = d.up, let down = d.down { parts.append("+\(Int(up)) / −\(Int(down)) m") }
        parts.append("≈ " + TrailSummary.timeText(d.hours))
        return parts.joined(separator: " · ")
    }
}

/// Small elevation profile for one day, with the landmarks marked.
struct DayProfile: View {
    var km: [Double]
    var ele: [Double]
    var markers: [(km: Double, name: String, kind: PointKind)]

    private struct Sample: Identifiable { let id: Int; let km: Double; let ele: Double }
    private struct Marker: Identifiable { let id: Int; let km: Double; let ele: Double; let name: String; let kind: PointKind }

    var body: some View {
        let step = max(1, ele.count / 400)
        let samples = stride(from: 0, to: ele.count, by: step).map { Sample(id: $0, km: km[$0], ele: ele[$0]) }
        let lo = ele.min() ?? 0, hi = ele.max() ?? 100
        let marks = markers.enumerated().map { i, m in
            Marker(id: i, km: m.km, ele: height(at: m.km), name: m.name, kind: m.kind)
        }
        Chart {
            ForEach(samples) { s in
                AreaMark(x: .value("km", s.km), yStart: .value("m", lo - 20), yEnd: .value("m", s.ele))
                    .foregroundStyle(Color.green.opacity(0.15))
                LineMark(x: .value("km", s.km), y: .value("m", s.ele)).foregroundStyle(Color.green)
            }
            ForEach(marks) { m in
                PointMark(x: .value("km", m.km), y: .value("m", m.ele))
                    .foregroundStyle(Color(nsColor: m.kind.color))
                    .symbolSize(50)
                    .annotation(position: .top, spacing: 2) {
                        Text(m.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
            }
        }
        .chartYScale(domain: (lo - 20)...(hi + 60))
    }

    private func height(at k: Double) -> Double {
        guard let i = km.firstIndex(where: { $0 >= k }) else { return ele.last ?? 0 }
        return ele[i]
    }
}
