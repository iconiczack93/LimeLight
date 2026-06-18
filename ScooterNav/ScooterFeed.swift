import SwiftUI
import MapKit
import CoreLocation
import UIKit

struct ScooterVehicle: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let rangeMeters: Double
    let batteryPercent: Double?
    let provider: Provider

    enum Provider {
        case lime
        var label: String { "Lime" }
        var color: Color { .green }
        var initial: String { "L" }
    }

    var rangeText: String {
        let miles = rangeMeters / 1609.34
        return miles < 1 ? String(format: "%.1f mi", miles) : String(format: "%.0f mi", miles)
    }

    var batteryText: String? {
        guard let b = batteryPercent else { return nil }
        return "\(Int(b * 100))%"
    }

    func openInApp() {
        if provider == .lime,
           let url = URL(string: "limebike://map?selected_vehicle_id=\(id)") {
            UIApplication.shared.open(url)
        }
    }
}

@MainActor
class ScooterFeed: ObservableObject {
    @Published var vehicles: [ScooterVehicle] = []
    @Published var isLoading = false
    @Published var loadFailed = false

    private let filterRadius: Double = 800  // meters shown on map
    private let maxResults = 60

    // (slug, centerLat, centerLon)
    private static let cityTable: [(slug: String, lat: Double, lon: Double)] = [
        ("san_francisco",  37.77,  -122.42),
        ("los_angeles",    34.05,  -118.24),
        ("new_york",       40.71,   -74.01),
        ("seattle",        47.61,  -122.33),
        ("chicago",        41.88,   -87.63),
        ("miami",          25.77,   -80.19),
        ("washington_dc",  38.91,   -77.04),
        ("austin",         30.27,   -97.74),
        ("denver",         39.74,  -104.98),
        ("portland",       45.52,  -122.68),
        ("boston",         42.36,   -71.06),
        ("san_diego",      32.72,  -117.16),
    ]

    private static let maxCityDistanceMeters: Double = 80_000  // 80 km

    /// Returns the Lime GBFS slug for the city nearest to `coord`, or nil if
    /// no city center is within 80 km.
    private func nearestCitySlug(for coord: CLLocationCoordinate2D) -> String? {
        let here = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        var bestSlug: String?
        var bestDistance = Double.greatestFiniteMagnitude

        for entry in Self.cityTable {
            let cityCenter = CLLocation(latitude: entry.lat, longitude: entry.lon)
            let dist = here.distance(from: cityCenter)
            if dist < bestDistance {
                bestDistance = dist
                bestSlug = entry.slug
            }
        }

        guard bestDistance <= Self.maxCityDistanceMeters else { return nil }
        return bestSlug
    }

    func refresh(near center: CLLocationCoordinate2D) {
        Task {
            isLoading = true
            loadFailed = false

            guard let slug = nearestCitySlug(for: center) else {
                vehicles = []
                loadFailed = true
                isLoading = false
                return
            }

            let fetched = await fetchLime(slug: slug)

            if fetched.isEmpty {
                // fetchLime returns [] only on error; genuine zero-scooter areas
                // would still return an empty parsed list — treat empty-after-slug
                // as a fetch failure.
                loadFailed = true
                vehicles = []
            } else {
                vehicles = filter(fetched, near: center)
            }

            isLoading = false
        }
    }

    private func filter(_ list: [ScooterVehicle], near center: CLLocationCoordinate2D) -> [ScooterVehicle] {
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        return list
            .filter { v in
                let there = CLLocation(latitude: v.coordinate.latitude, longitude: v.coordinate.longitude)
                return there.distance(from: here) <= filterRadius
            }
            .sorted {
                let a = CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
                let b = CLLocation(latitude: $1.coordinate.latitude, longitude: $1.coordinate.longitude)
                return a.distance(from: here) < b.distance(from: here)
            }
            .prefix(maxResults)
            .map { $0 }
    }

    private func fetchLime(slug: String) async -> [ScooterVehicle] {
        let urlString = "https://data.lime.bike/api/partners/v2/gbfs/\(slug)/free_bike_status"
        guard let url = URL(string: urlString) else { return [] }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = json["data"] as? [String: Any],
              let bikes = dataObj["bikes"] as? [[String: Any]] else { return [] }

        return bikes.compactMap { bike -> ScooterVehicle? in
            guard let id = bike["bike_id"] as? String,
                  let lat = bike["lat"] as? Double,
                  let lon = bike["lon"] as? Double,
                  (bike["is_reserved"] as? Bool) == false,
                  (bike["is_disabled"] as? Bool) == false else { return nil }
            let range = (bike["current_range_meters"] as? Double) ?? 8000
            return ScooterVehicle(
                id: id,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                rangeMeters: range,
                batteryPercent: nil,
                provider: .lime
            )
        }
    }
}
