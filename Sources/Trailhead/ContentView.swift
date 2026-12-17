import SwiftUI

/// What's chosen in the sidebar: a whole trip, or one section of it.
enum SidebarItem: Hashable {
    case trip(UUID)
    case section(trip: UUID, section: UUID)
}

/// The main pages, switched from the icon bar at the top of the window.
enum AppPage: String, CaseIterable, Identifiable {
    case trips, year
    var id: String { rawValue }

    var title: String {
        switch self {
        case .trips: "Trips"
        case .year: "Year"
        }
    }

    var symbol: String {
        switch self {
        case .trips: "list.bullet.rectangle"
        case .year: "calendar"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @State private var page: AppPage = .trips
    @State private var selection: SidebarItem?
    @State private var showSetup = false

    var body: some View {
        Group {
            switch page {
            case .trips:
                NavigationSplitView {
                    sidebar
                        .navigationSplitViewColumnWidth(min: 200, ideal: 240)
                } detail: {
                    detail
                }
            case .year:
                YearView { tripID in
                    selection = .trip(tripID)
                    page = .trips
                }
            }
        }
        .toolbar {
            // The icon bar in the middle of the title bar
            ToolbarItem(placement: .principal) {
                Picker("Page", selection: $page) {
                    ForEach(AppPage.allCases) { p in
                        Label(p.title, systemImage: p.symbol).help(p.title).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.iconOnly)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { addTrip() } label: { Label("New trip", systemImage: "plus") }
                    .help("New trip")
            }
        }
        .sheet(isPresented: $showSetup) {
            NewTripSetup { trip in
                store.trips.append(trip)
                selection = .trip(trip.id)
                page = .trips
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            ForEach(store.trips) { trip in
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(trip.displayName).fontWeight(.medium)
                            Text("\(trip.windowLabel) · \(trip.daysLabel)").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "map") }
                    .tag(SidebarItem.trip(trip.id))
                    .contextMenu { Button("Delete trip", role: .destructive) { delete(trip) } }

                    ForEach(trip.sections) { sec in
                        Label(sec.displayName, systemImage: sec.kind.symbol)
                            .padding(.leading, 14)
                            .tag(SidebarItem.section(trip: trip.id, section: sec.id))
                            .contextMenu {
                                Button("Delete \(sec.kind.title.lowercased())", role: .destructive) {
                                    delete(sec, in: trip)
                                }
                            }
                    }
                }
            }
        }
        .overlay {
            if store.trips.isEmpty {
                VStack(spacing: 10) {
                    Text("Start your first trip").font(.headline)
                    Button("New trip") { addTrip() }
                }
            }
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        switch selection {
        case .trip(let id):
            if let binding = store.tripBinding(id) {
                TripView(trip: binding) { newSection in
                    selection = .section(trip: id, section: newSection)
                }
                .id(id)
            } else { placeholder }
        case .section(let t, let s):
            if let binding = store.sectionBinding(trip: t, section: s) {
                SectionView(section: binding).id(s)
            } else { placeholder }
        case nil:
            placeholder
        }
    }

    private var placeholder: some View {
        Text("Choose a trip or one of its hikes")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Actions

    private func addTrip() { showSetup = true }

    private func delete(_ trip: Trip) {
        if case .trip(let id) = selection, id == trip.id { selection = nil }
        if case .section(let id, _) = selection, id == trip.id { selection = nil }
        store.trips.removeAll { $0.id == trip.id }
    }

    private func delete(_ sec: TripSection, in trip: Trip) {
        if case .section(_, let id) = selection, id == sec.id { selection = .trip(trip.id) }
        guard let t = store.tripIndex(trip.id) else { return }
        store.trips[t].sections.removeAll { $0.id == sec.id }
    }
}
