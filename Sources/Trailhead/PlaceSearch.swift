import Foundation
import MapKit

/// Searches places with OpenStreetMap (Nominatim): it knows small villages, huts and guesthouses.
enum PlaceSearch {
    static func run(_ query: String, near region: MKCoordinateRegion?, done: @escaping ([MKMapItem]) -> Void) {
        nominatim(query, near: region) { items in
            DispatchQueue.main.async { done(items) }
        }
    }

    // MARK: OpenStreetMap Nominatim

    private struct Hit: Decodable {
        let lat: String
        let lon: String
        let name: String?
        let display_name: String
        let type: String?
    }

    private static func nominatim(_ query: String, near region: MKCoordinateRegion?, done: @escaping ([MKMapItem]) -> Void) {
        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "accept-language", value: "en"),
        ]
        if let r = region { // prefer, but don't limit to, what's on screen
            let c = r.center, s = r.span
            items.append(URLQueryItem(name: "viewbox", value: String(format: "%.4f,%.4f,%.4f,%.4f",
                c.longitude - s.longitudeDelta / 2, c.latitude + s.latitudeDelta / 2,
                c.longitude + s.longitudeDelta / 2, c.latitude - s.latitudeDelta / 2)))
        }
        comps.queryItems = items
        var req = URLRequest(url: comps.url!)
        req.setValue("Trailhead/1.0 (personal trip planner, macOS)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let hits = (try? JSONDecoder().decode([Hit].self, from: data ?? Data())) ?? []
            let mapItems: [MKMapItem] = hits.compactMap { h in
                guard let lat = Double(h.lat), let lon = Double(h.lon) else { return nil }
                let place = MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                        addressDictionary: ["Street": h.display_name])
                let item = MKMapItem(placemark: place)
                let short = h.name?.isEmpty == false ? h.name! : String(h.display_name.split(separator: ",").first ?? "")
                item.name = short
                return item
            }
            done(mapItems)
        }.resume()
    }
}
