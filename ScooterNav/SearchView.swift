import SwiftUI
import MapKit
import CoreLocation

// MARK: - Recent Destinations

struct RecentDestination: Codable, Identifiable {
    let id: UUID
    let name: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
}

class RecentDestinations: ObservableObject {
    @Published var items: [RecentDestination] = []
    private let key = "recentDestinations"

    init() { load() }

    func add(_ item: MKMapItem) {
        let name = item.name ?? "Unknown"
        let subtitle = item.placemark.title ?? ""
        guard let coord = item.placemark.location?.coordinate else { return }
        let new = RecentDestination(id: UUID(), name: name, subtitle: subtitle,
                                    latitude: coord.latitude, longitude: coord.longitude)
        items.removeAll { $0.name == name && $0.subtitle == subtitle }
        items.insert(new, at: 0)
        if items.count > 8 { items = Array(items.prefix(8)) }
        save()
    }

    func toMapItem(_ dest: RecentDestination) -> MKMapItem {
        let coord = CLLocationCoordinate2D(latitude: dest.latitude, longitude: dest.longitude)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coord))
        item.name = dest.name
        return item
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([RecentDestination].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - Search View

struct SearchView: View {
    @Binding var isPresented: Bool
    var userLocation: CLLocationCoordinate2D?
    var recents: RecentDestinations
    var onSelect: (MKMapItem) -> Void

    @State private var query = ""
    @StateObject private var completer = SearchCompleter()
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search field
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField("Search destination…", text: $query)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .focused($isSearchFocused)
                        .onChange(of: query) { _, new in completer.update(new) }
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }
                    }
                }
                .padding(12)
                .background(Color(.systemGray6))
                .cornerRadius(12)
                .padding()
                .onAppear {
                    isSearchFocused = true
                    if let coord = userLocation {
                        completer.setRegion(MKCoordinateRegion(
                            center: coord,
                            span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
                        ))
                    }
                }

                if query.isEmpty {
                    // Recents
                    if recents.items.isEmpty {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary)
                            Text("Search for a destination")
                                .font(.system(size: 16))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    } else {
                        List {
                            Section(header: Text("Recent").font(.caption).foregroundColor(.secondary)) {
                                ForEach(recents.items) { dest in
                                    Button { onSelect(recents.toMapItem(dest)); isPresented = false } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "clock")
                                                .foregroundColor(.secondary)
                                                .frame(width: 20)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dest.name).foregroundColor(.primary)
                                                if !dest.subtitle.isEmpty {
                                                    Text(dest.subtitle).font(.caption).foregroundColor(.secondary)
                                                }
                                            }
                                        }
                                        .padding(.vertical, 4)
                                    }
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                } else if completer.results.isEmpty {
                    // No results state
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.magnifyingglass")
                            .font(.system(size: 36))
                            .foregroundColor(.secondary)
                        Text("No results for \"\(query)\"")
                            .font(.system(size: 16))
                            .foregroundColor(.secondary)
                        Text("Try a different search or check the spelling")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    Spacer()
                } else {
                    // Results list
                    List(completer.results, id: \.self) { result in
                        Button { resolve(result) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title).foregroundColor(.primary)
                                if !result.subtitle.isEmpty {
                                    Text(result.subtitle).font(.caption).foregroundColor(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Where to?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isPresented = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func resolve(_ completion: MKLocalSearchCompletion) {
        MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start { response, _ in
            guard let item = response?.mapItems.first else { return }
            DispatchQueue.main.async {
                isPresented = false
                onSelect(item)
            }
        }
    }
}

// MARK: - Search Completer

class SearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    private let completer = MKLocalSearchCompleter()
    @Published var results: [MKLocalSearchCompletion] = []

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ query: String) { completer.queryFragment = query }
    func setRegion(_ region: MKCoordinateRegion) { completer.region = region }
    func completerDidUpdateResults(_ c: MKLocalSearchCompleter) { results = c.results }
    func completer(_ c: MKLocalSearchCompleter, didFailWithError _: Error) {}
}
