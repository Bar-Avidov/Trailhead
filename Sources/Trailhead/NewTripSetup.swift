import SwiftUI

/// Step-by-step setup for a new trip: countries → when → length → name.
struct NewTripSetup: View {
    var onCreate: (Trip) -> Void
    @Environment(\.dismiss) private var dismiss

    enum Page: Int, CaseIterable {
        case countries, dates, length, name

        var title: String {
            switch self {
            case .countries: "Where are you going?"
            case .dates: "When could you go?"
            case .length: "How long is the trip?"
            case .name: "Name your trip"
            }
        }

        var subtitle: String {
            switch self {
            case .countries: "Pick one or more countries."
            case .dates: "The earliest day you could leave and the latest day you could be back."
            case .length: "A range is fine, so the plan can stretch or shrink to fit a flight."
            case .name: "Leave it empty to use the country names."
            }
        }
    }

    @State private var page: Page = .countries
    @State private var trip = Trip()

    var body: some View {
        VStack(spacing: 0) {
            // Progress
            HStack(spacing: 6) {
                ForEach(Page.allCases, id: \.self) { p in
                    Capsule()
                        .fill(p.rawValue <= page.rawValue ? Color.accentColor : Color.gray.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .padding([.horizontal, .top], 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(page.title).font(.title2.weight(.semibold))
                Text(page.subtitle).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 12)

            Group {
                switch page {
                case .countries:
                    CountryPicker(selection: $trip.countries)
                case .dates:
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 28) {
                            calendar("Earliest start", $trip.earliestStart, from: nil)
                            calendar("Latest return", $trip.latestEnd, from: trip.earliestStart)
                        }
                        Text("A window of \(trip.windowDays) days: \(trip.windowLabel)")
                            .foregroundStyle(.secondary)
                    }
                    .onChange(of: trip.earliestStart) { _, new in
                        if trip.latestEnd < new { trip.latestEnd = new }
                    }
                case .length:
                    DaysRangeEditor(trip: $trip)
                        .frame(maxWidth: 320, maxHeight: .infinity, alignment: .topLeading)
                case .name:
                    nameAndSummary
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 24)

            Divider().padding(.top, 12)

            // Navigation
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
                if page != .countries {
                    Button("Back") { page = Page(rawValue: page.rawValue - 1)! }
                }
                if page == .name {
                    Button("Create trip") {
                        onCreate(trip)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Next") { page = Page(rawValue: page.rawValue + 1)! }
                        .keyboardShortcut(.defaultAction)
                        .disabled(problem != nil)
                }
            }
            .padding(16)
        }
        .frame(width: 560, height: 600)
    }

    /// Why the Next button can't be used yet, if anything.
    private var problem: String? {
        switch page {
        case .countries: trip.countries.isEmpty ? "Choose at least one country" : nil
        default: nil
        }
    }

    private var nameAndSummary: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Trip name", text: $trip.name, prompt: Text(Countries.list(trip.countries)))
                .textFieldStyle(.roundedBorder)
                .font(.title3)

            VStack(alignment: .leading, spacing: 8) {
                summaryRow("globe.europe.africa", trip.countries.map { "\(Countries.flag($0)) \(Countries.name($0))" }.joined(separator: "  "))
                summaryRow("calendar", trip.windowLabel)
                summaryRow("clock", trip.daysLabel)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))

            Text("Next you'll add the hikes, parks and wildlife spots.")
                .foregroundStyle(.secondary)
        }
    }

    private func calendar(_ title: String, _ date: Binding<Date>, from: Date?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).fontWeight(.medium)
            if let from {
                DatePicker(title, selection: date, in: from..., displayedComponents: .date)
            } else {
                DatePicker(title, selection: date, displayedComponents: .date)
            }
        }
        .datePickerStyle(.graphical)
        .labelsHidden()
    }

    private func summaryRow(_ icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(.secondary) }
    }
}
