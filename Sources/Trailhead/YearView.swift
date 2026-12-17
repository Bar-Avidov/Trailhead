import SwiftUI

/// All trips on one calendar year, January 1 → December 31, sorted by start date.
/// The year itself is ignored, so a trip for any year sits in its season.
struct YearView: View {
    @EnvironmentObject var store: Store
    var onOpen: (UUID) -> Void

    private let nameWidth: CGFloat = 240
    private let months = Calendar.current.shortMonthSymbols

    private var sorted: [Trip] {
        store.trips.sorted { YearView.dayOfYear($0.earliestStart) < YearView.dayOfYear($1.earliestStart) }
    }

    var body: some View {
        if store.trips.isEmpty {
            Text("Your trips will show here along the year.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    monthHeader
                    Divider()
                    ForEach(sorted) { trip in
                        row(trip)
                        Divider()
                    }
                }
                .padding(20)
            }
        }
    }

    // MARK: Month header (Jan … Dec)

    private var monthHeader: some View {
        HStack(spacing: 0) {
            Text("Trip").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: nameWidth, alignment: .leading)
            GeometryReader { geo in
                ForEach(0..<12, id: \.self) { m in
                    Text(months[m])
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .position(x: geo.size.width * (CGFloat(Self.monthStart(m)) + 15) / 365, y: 8)
                }
            }
            .frame(height: 16)
        }
        .padding(.bottom, 6)
    }

    // MARK: One trip

    private func row(_ trip: Trip) -> some View {
        Button { onOpen(trip.id) } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.displayName).fontWeight(.medium).lineLimit(1)
                    Text("\(trip.windowLabel) · \(trip.daysLabel)")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(trip.sections) { sec in
                        Label(sec.displayName, systemImage: sec.kind.symbol)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(width: nameWidth, alignment: .leading)

                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        // Month grid lines
                        ForEach(1..<12, id: \.self) { m in
                            Rectangle().fill(Color.gray.opacity(0.15))
                                .frame(width: 1)
                                .offset(x: geo.size.width * CGFloat(Self.monthStart(m)) / 365)
                        }
                        // Today
                        Rectangle().fill(Color.red.opacity(0.6))
                            .frame(width: 1.5)
                            .offset(x: geo.size.width * CGFloat(Self.dayOfYear(.now) - 1) / 365)
                        // The trip's date window (split in two if it crosses New Year)
                        ForEach(Array(Self.segments(trip).enumerated()), id: \.offset) { _, seg in
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color.accentColor.opacity(0.75))
                                .frame(width: max(6, geo.size.width * CGFloat(seg.upperBound - seg.lowerBound + 1) / 365), height: 18)
                                .offset(x: geo.size.width * CGFloat(seg.lowerBound - 1) / 365, y: 2)
                        }
                    }
                }
                .frame(minHeight: 22)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(trip.displayName)")
    }

    // MARK: Date maths (year ignored)

    /// Day 1…365 within its year (Feb 29 counts as Feb 28).
    static func dayOfYear(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        let m = (c.month ?? 1) - 1
        return monthStart(m) + min(c.day ?? 1, m == 1 ? 28 : 31)
    }

    /// Days before the given month (0 = January) in a non-leap year.
    static func monthStart(_ m: Int) -> Int {
        let lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return lengths.prefix(m).reduce(0, +)
    }

    static func segments(_ trip: Trip) -> [ClosedRange<Int>] {
        let a = dayOfYear(trip.earliestStart)
        if trip.windowDays >= 365 { return [1...365] }
        let b = dayOfYear(trip.latestEnd)
        return b >= a ? [a...b] : [a...365, 1...b]
    }
}
