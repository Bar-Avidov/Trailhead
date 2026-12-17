import Foundation
import SwiftUI

/// Holds all trips and saves them to
/// ~/Library/Application Support/Trailhead/data.json after every change.
@MainActor
final class Store: ObservableObject {
    @Published var trips: [Trip] = [] {
        didSet { if loaded { save() } }
    }

    private var loaded = false

    static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Trailhead", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("data.json")
    }()

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode([Trip].self, from: data) {
            trips = decoded
        }
        loaded = true
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(trips) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    // MARK: Lookups that give SwiftUI editable bindings

    func tripIndex(_ id: UUID) -> Int? { trips.firstIndex { $0.id == id } }

    func sectionIndex(trip: UUID, section: UUID) -> (Int, Int)? {
        guard let t = tripIndex(trip),
              let s = trips[t].sections.firstIndex(where: { $0.id == section }) else { return nil }
        return (t, s)
    }

    func tripBinding(_ id: UUID) -> Binding<Trip>? {
        guard tripIndex(id) != nil else { return nil }
        return Binding(
            get: { [weak self] in self?.trips.first { $0.id == id } ?? Trip() },
            set: { [weak self] new in
                guard let self, let i = self.tripIndex(id) else { return }
                self.trips[i] = new
            })
    }

    func sectionBinding(trip: UUID, section: UUID) -> Binding<TripSection>? {
        guard sectionIndex(trip: trip, section: section) != nil else { return nil }
        return Binding(
            get: { [weak self] in
                guard let self, let (t, s) = self.sectionIndex(trip: trip, section: section) else { return TripSection() }
                return self.trips[t].sections[s]
            },
            set: { [weak self] new in
                guard let self, let (t, s) = self.sectionIndex(trip: trip, section: section) else { return }
                self.trips[t].sections[s] = new
            })
    }
}
