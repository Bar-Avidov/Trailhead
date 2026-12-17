import SwiftUI

/// The trip page: name, countries, dates, length, notes, and its sections.
struct TripView: View {
    @Binding var trip: Trip
    var onOpenSection: (UUID) -> Void
    @State private var showHikeWizard = false
    @AppStorage("tripTab") private var tab = "overview"
    @State private var showEdit = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if tab == "journey" {
                    Text(trip.displayName).font(.title2.weight(.semibold))
                    Text("\(trip.windowLabel) · \(trip.daysLabel)").foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $tab) {
                    Label("Overview", systemImage: "list.bullet.rectangle").tag("overview")
                    Label("Journey", systemImage: "point.topleft.down.to.point.bottomright.curvepath").tag("journey")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            if tab == "journey" {
                JourneyView(trip: $trip, onOpenSection: onOpenSection)
            } else {
                overview
            }
        }
        .navigationTitle(trip.displayName)
        .sheet(isPresented: $showHikeWizard) {
            HikeWizard { sec in
                trip.sections.append(sec)
                onOpenSection(sec.id)
            }
        }
    }

    // MARK: Overview (read only; "Edit" opens the edit sheet)

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Title block
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(trip.displayName).font(.system(size: 34, weight: .bold))
                        if !trip.countries.isEmpty {
                            Text(trip.countries.map { "\(Countries.flag($0)) \(Countries.name($0))" }.joined(separator: "   "))
                                .font(.title2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { showEdit = true } label: { Label("Edit", systemImage: "pencil") }
                        .controlSize(.large)
                }
                .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 20)

                // When: full width band
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        Text("When").font(.title3.weight(.semibold))
                        Label(trip.windowLabel, systemImage: "calendar").foregroundStyle(.secondary)
                        Label(trip.daysLabel, systemImage: "clock").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 28)
                    SeasonBar(trip: .constant(trip), editable: false)
                        .padding(.horizontal, 28)
                }
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04))
                .overlay(alignment: .top) { Divider() }
                .overlay(alignment: .bottom) { Divider() }

                // Hikes and parks
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Hikes and parks").font(.title3.weight(.semibold))
                        Spacer()
                        Menu {
                            ForEach(SectionKind.allCases) { kind in
                                Button { add(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                            }
                        } label: { Label("Add", systemImage: "plus") }
                            .fixedSize()
                    }
                    if trip.sections.isEmpty {
                        Text("No hikes or parks yet.").foregroundStyle(.secondary)
                    }
                    ForEach(trip.sections) { sec in sectionCard(sec) }
                }
                .padding(.horizontal, 28).padding(.top, 22)

                // Notes
                if !trip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes").font(.title3.weight(.semibold))
                        Text(trip.notes).textSelection(.enabled)
                    }
                    .padding(.horizontal, 28).padding(.top, 22)
                }

                // Links
                let links = trip.links.filter { !$0.url.isEmpty }
                if !links.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Links").font(.title3.weight(.semibold))
                        ForEach(links) { link in
                            if let u = URL(string: link.url.hasPrefix("http") ? link.url : "https://\(link.url)") {
                                Link(destination: u) {
                                    Label(link.title.isEmpty ? link.url : link.title, systemImage: "link")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 28).padding(.top, 22)
                }
            }
            .padding(.bottom, 28)
        }
        .sheet(isPresented: $showEdit) { TripEditSheet(trip: $trip) }
    }

    private func sectionCard(_ sec: TripSection) -> some View {
        Button { onOpenSection(sec.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: sec.kind.symbol).font(.title2).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sec.displayName).font(.headline)
                    if sec.hikeDays > 0 {
                        Text("\(sec.hikeDays) days · \(sec.hikeKm, specifier: "%.1f") km").foregroundStyle(.secondary)
                    } else {
                        Text(sec.kind.title).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func add(_ kind: SectionKind) {
        if kind == .hike { showHikeWizard = true; return }
        let sec = TripSection(kind: kind)
        trip.sections.append(sec)
        onOpenSection(sec.id)
    }
}

/// A list of editable web links with an "open" button for each.
struct LinksEditor: View {
    @Binding var links: [WebLink]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach($links) { $link in
                HStack(spacing: 6) {
                    TextField("Title", text: $link.title, prompt: Text("Booking"))
                        .frame(maxWidth: 140)
                    TextField("URL", text: $link.url, prompt: Text("https://…"))
                    Button {
                        if let u = URL(string: link.url.hasPrefix("http") ? link.url : "https://\(link.url)") {
                            NSWorkspace.shared.open(u)
                        }
                    } label: { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(.borderless)
                        .disabled(link.url.isEmpty)
                        .help("Open in browser")
                    Button { links.removeAll { $0.id == link.id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove link")
                }
                .textFieldStyle(.roundedBorder)
            }
            Button { links.append(WebLink()) } label: { Label("Add link", systemImage: "plus") }
                .buttonStyle(.borderless)
        }
    }
}


/// Everything about the trip that can be changed, in one sheet.
struct TripEditSheet: View {
    @Binding var trip: Trip
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Trip") {
                    TextField("Name", text: $trip.name, prompt: Text(Countries.list(trip.countries)))
                    LabeledContent("Countries") { CountryChipsField(selection: $trip.countries) }
                }
                Section("When") {
                    SeasonBar(trip: $trip)
                    HStack(spacing: 16) {
                        DatePicker("From", selection: $trip.earliestStart, displayedComponents: .date)
                        DatePicker("to", selection: $trip.latestEnd, in: trip.earliestStart..., displayedComponents: .date)
                        Spacer()
                        Text("\(trip.windowDays)-day window").foregroundStyle(.secondary)
                    }
                    .datePickerStyle(.field)
                    HStack(spacing: 10) {
                        Text("Trip length")
                        Stepper("\(trip.minDays)", value: $trip.minDays, in: 1...120)
                        Text("to")
                        Stepper("\(trip.maxDays) days", value: $trip.maxDays, in: 1...120)
                        Spacer()
                        if trip.maxDays > trip.windowDays {
                            Label("Longer than the window", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange).font(.callout)
                        }
                    }
                    .monospacedDigit()
                    .onChange(of: trip.minDays) { _, new in if trip.maxDays < new { trip.maxDays = new } }
                    .onChange(of: trip.maxDays) { _, new in if trip.minDays > new { trip.minDays = new } }
                    .onChange(of: trip.earliestStart) { _, new in if trip.latestEnd < new { trip.latestEnd = new } }
                }
                Section("Notes") { TextEditor(text: $trip.notes).frame(minHeight: 100).font(.body) }
                Section("Links") { LinksEditor(links: $trip.links) }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 720, height: 680)
    }
}
