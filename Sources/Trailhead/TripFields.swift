import SwiftUI

// Reusable pieces for editing a trip: used by the setup pages and the trip page.

// MARK: - Countries (pick several)

struct CountryPicker: View {
    @Binding var selection: [String]
    @State private var search = ""

    private var matches: [String] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Countries.all }
        return Countries.all.filter { Countries.name($0).localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Chosen countries as removable chips
            if !selection.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(selection, id: \.self) { code in
                        HStack(spacing: 4) {
                            Text("\(Countries.flag(code)) \(Countries.name(code))")
                            Button { selection.removeAll { $0 == code } } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove")
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                    }
                }
            }

            TextField("Search countries", text: $search, prompt: Text("Search countries"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { if let first = matches.first { toggle(first); search = "" } }

            List(matches, id: \.self) { code in
                Button { toggle(code) } label: {
                    HStack {
                        Text("\(Countries.flag(code))  \(Countries.name(code))")
                        Spacer()
                        if selection.contains(code) {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
    }

    private func toggle(_ code: String) {
        if let i = selection.firstIndex(of: code) { selection.remove(at: i) } else { selection.append(code) }
    }
}

// MARK: - Date window (earliest start → latest end)

struct DateWindowEditor: View {
    @Binding var trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DatePicker("Earliest start", selection: $trip.earliestStart, displayedComponents: .date)
            DatePicker("Latest return", selection: $trip.latestEnd, in: trip.earliestStart..., displayedComponents: .date)
            Text("A window of \(trip.windowDays) days: \(trip.windowLabel)")
                .font(.callout).foregroundStyle(.secondary)
        }
        .onChange(of: trip.earliestStart) { _, new in
            if trip.latestEnd < new { trip.latestEnd = new }
        }
    }
}

// MARK: - Trip length (12–14 days)

struct DaysRangeEditor: View {
    @Binding var trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(value: $trip.minDays, in: 1...120) {
                LabeledContent("Shortest", value: "\(trip.minDays) days")
            }
            Stepper(value: $trip.maxDays, in: 1...120) {
                LabeledContent("Longest", value: "\(trip.maxDays) days")
            }
            if trip.maxDays > trip.windowDays {
                Label("Longer than the date window (\(trip.windowDays) days)", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
        }
        .onChange(of: trip.minDays) { _, new in if trip.maxDays < new { trip.maxDays = new } }
        .onChange(of: trip.maxDays) { _, new in if trip.minDays > new { trip.minDays = new } }
    }
}

// MARK: - Simple wrapping layout for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

// MARK: - Countries as chips, picked from a pop-up

struct CountryChipsField: View {
    @Binding var selection: [String]
    @State private var open = false

    var body: some View {
        HStack(alignment: .top) {
            if selection.isEmpty {
                Text("No countries yet").foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(selection, id: \.self) { code in
                        Text("\(Countries.flag(code)) \(Countries.name(code))")
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    }
                }
            }
            Spacer()
            Button(selection.isEmpty ? "Choose…" : "Edit…") { open = true }
                .popover(isPresented: $open, arrowEdge: .bottom) {
                    CountryPicker(selection: $selection)
                        .padding(12)
                        .frame(width: 360, height: 440)
                }
        }
    }
}

// MARK: - Season bar: the year in 12 months × 4 parts, with the trip window coloured

/// Each month is split in four (days 1–7, 8–15, 16–23, 24–end). The trip's date window is coloured
/// (the year is ignored, so it can cross New Year). Red dashed lines mark the seasons:
/// spring 1 Mar, summer 1 Jun, autumn 1 Sep, winter 1 Dec. Drag across the bar to set the window.
struct SeasonBar: View {
    @Binding var trip: Trip
    var editable = true
    @State private var dragFrom: Int?
    @State private var dragTo: Int?

    private static let parts = 4
    private static let cells = 12 * parts
    private static let partStartDay = [1, 8, 16, 24]
    private static let monthLengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    private static let seasons: [(cell: Int, name: String)] = [(8, "Spring"), (20, "Summer"), (32, "Autumn"), (44, "Winter")]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width / CGFloat(Self.cells)
                ZStack(alignment: .topLeading) {
                    // Season names, centred between the lines
                    ForEach([(0, 8, "Winter"), (8, 20, "Spring"), (20, 32, "Summer"), (32, 44, "Autumn")], id: \.0) { a, b, name in
                        Text(name).font(.caption2).foregroundStyle(.red.opacity(0.8))
                            .position(x: CGFloat(a + b) / 2 * w, y: 6)
                    }
                    // The 48 blocks
                    ForEach(0..<Self.cells, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isFilled(c) ? Color.accentColor : Color.gray.opacity(0.18))
                            .frame(width: w - (c % Self.parts == Self.parts - 1 ? 4 : 1.5), height: 22)
                            .offset(x: CGFloat(c) * w, y: 14)
                    }
                    // Season lines
                    ForEach(Self.seasons, id: \.cell) { s in
                        Path { p in
                            p.move(to: CGPoint(x: CGFloat(s.cell) * w - 2, y: 10))
                            p.addLine(to: CGPoint(x: CGFloat(s.cell) * w - 2, y: 40))
                        }
                        .stroke(Color.red, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    }
                    // Month names
                    ForEach(0..<12, id: \.self) { m in
                        Text(Calendar.current.shortMonthSymbols[m]).font(.caption2).foregroundStyle(.secondary)
                            .position(x: (CGFloat(m * Self.parts) + 2) * w - 2, y: 46)
                    }
                }
                .contentShape(Rectangle())
                .allowsHitTesting(editable)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let c = cell(at: v.startLocation.x, w), d = cell(at: v.location.x, w)
                        dragFrom = c; dragTo = d
                    }
                    .onEnded { _ in
                        if let a = dragFrom, let b = dragTo { setWindow(from: a, to: b) }
                        dragFrom = nil; dragTo = nil
                    })
            }
            .frame(height: 54)
            if editable {
                Text("Drag across the months to set when the trip fits. Red lines: 1 Mar spring, 1 Jun summer, 1 Sep autumn, 1 Dec winter.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Cells ↔ dates

    private func cell(at x: CGFloat, _ w: CGFloat) -> Int { min(Self.cells - 1, max(0, Int(x / w))) }

    /// First and last day-of-year (1…365) of a block.
    private static func days(of c: Int) -> ClosedRange<Int> {
        let m = c / parts, p = c % parts
        let before = monthLengths.prefix(m).reduce(0, +)
        let first = before + partStartDay[p]
        let last = p == parts - 1 ? before + monthLengths[m] : before + partStartDay[p + 1] - 1
        return first...last
    }

    private func isFilled(_ c: Int) -> Bool {
        if let a = dragFrom, let b = dragTo { // preview while dragging
            return a <= b ? (a...b).contains(c) : (c >= a || c <= b)
        }
        let d = Self.days(of: c)
        return YearView.segments(trip).contains { $0.overlaps(d) }
    }

    private func setWindow(from a: Int, to b: Int) {
        let cal = Calendar.current
        let year = cal.component(.year, from: trip.earliestStart)
        func date(_ dayOfYear: Int, _ y: Int) -> Date {
            var m = 0, d = dayOfYear
            while d > Self.monthLengths[m] { d -= Self.monthLengths[m]; m += 1 }
            return cal.date(from: DateComponents(year: y, month: m + 1, day: d)) ?? .now
        }
        trip.earliestStart = date(Self.days(of: a).lowerBound, year)
        trip.latestEnd = date(Self.days(of: b).upperBound, b < a ? year + 1 : year) // crossing New Year
    }
}
