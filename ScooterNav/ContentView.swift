import SwiftUI
import MapKit

struct ContentView: View {
    @StateObject private var loc = LocationManager()
    @StateObject private var nav = RouteManager()
    @StateObject private var feed = ScooterFeed()
    @StateObject private var recents = RecentDestinations()

    @State private var showSearch = false
    @State private var showScooters = true
    @State private var selectedScooter: ScooterVehicle? = nil
    @State private var lastRefreshCoord: CLLocationCoordinate2D? = nil
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)
    @State private var hasCenteredOnUser = false        // #3: center once, then user pans freely
    @State private var showEndRideConfirm = false       // #1: safe end ride
    @State private var showRouteError = false           // #4: route error alert
    @State private var showingRouteOverview = false     // #10: 3s overview when nav starts

    private var speedText: String {
        loc.speedMPH < 1 ? "--" : String(format: "%.0f", loc.speedMPH)  // #14: hide 0 mph
    }

    private var etaText: String {
        guard let eta = nav.eta else { return "--:--" }
        let f = DateFormatter(); f.timeStyle = .short
        return f.string(from: eta)
    }

    private var remainingText: String {
        let miles = nav.remainingDistance / 1609.34
        return miles < 10 ? String(format: "%.1f mi", miles) : String(format: "%.0f mi", miles)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Map(position: $camera) {
                if let coord = loc.location?.coordinate {
                    Annotation("", coordinate: coord) {
                        ZStack {
                            Circle().fill(.blue.opacity(0.25)).frame(width: 28, height: 28)
                            Circle().fill(.blue).frame(width: 14, height: 14)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                }
                if let route = nav.route {
                    MapPolyline(route.polyline).stroke(.blue, lineWidth: 5)
                }
                if let dest = nav.destination, nav.isNavigating || nav.arrived {
                    Annotation("", coordinate: dest) {
                        ZStack {
                            Circle().fill(.red).frame(width: 18, height: 18).shadow(radius: 3)
                            Circle().fill(.white).frame(width: 7, height: 7)
                        }
                    }
                }
                if showScooters && !nav.isNavigating {
                    ForEach(feed.vehicles) { vehicle in
                        Annotation("", coordinate: vehicle.coordinate) {
                            Button {
                                withAnimation(.spring(duration: 0.3)) { selectedScooter = vehicle }
                            } label: {
                                ZStack {
                                    Circle().fill(vehicle.provider.color).frame(width: 22, height: 22).shadow(radius: 2)
                                    Text(vehicle.provider.initial).font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                                }
                            }
                        }
                    }
                }
            }
            .mapStyle(.standard)
            .ignoresSafeArea()
            .onAppear {
                loc.requestPermission()
                UIApplication.shared.isIdleTimerDisabled = true
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .onChange(of: loc.location) { _, location in
                guard let l = location else { return }
                if nav.isNavigating {
                    nav.updateLocation(l)
                    if !showingRouteOverview {
                        camera = .camera(MapCamera(
                            centerCoordinate: l.coordinate,
                            distance: 600,
                            heading: loc.heading?.trueHeading ?? 0,
                            pitch: 0
                        ))
                    }
                } else {
                    let moved: Double
                    if let last = lastRefreshCoord {
                        moved = CLLocation(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude)
                            .distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude))
                    } else {
                        moved = 999
                    }
                    if moved > 200 {
                        lastRefreshCoord = l.coordinate
                        feed.refresh(near: l.coordinate)
                    }
                    // #3: center on user only on first GPS fix — free panning after that
                    if !hasCenteredOnUser {
                        hasCenteredOnUser = true
                        camera = .region(MKCoordinateRegion(
                            center: l.coordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                        ))
                    }
                }
            }
            .onChange(of: loc.heading) { _, heading in
                guard nav.isNavigating, !showingRouteOverview, let l = loc.location, let h = heading else { return }
                camera = .camera(MapCamera(
                    centerCoordinate: l.coordinate,
                    distance: 600,
                    heading: h.trueHeading,
                    pitch: 0
                ))
            }
            .onChange(of: nav.isNavigating) { _, navigating in
                loc.setNavigationMode(navigating)  // #7: ramp GPS accuracy with nav state
                if navigating, let route = nav.route {
                    // #10: show full route overview for 3s before tracking
                    showingRouteOverview = true
                    let rect = route.polyline.boundingMapRect
                    let pad = max(rect.size.width, rect.size.height) * 0.25
                    camera = .rect(MKMapRect(
                        x: rect.origin.x - pad, y: rect.origin.y - pad,
                        width: rect.size.width + pad * 2, height: rect.size.height + pad * 2
                    ))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        showingRouteOverview = false
                    }
                }
            }
            .onChange(of: nav.routeError) { _, error in  // #4: surface route errors
                if error != nil { showRouteError = true }
            }

            // Top overlay
            VStack(spacing: 0) {
                if nav.isNavigating, let step = nav.currentStep {
                    NavigationHUD(step: step, distance: nav.distanceToNextManeuver)
                        .padding(.top, 8)
                } else {
                    Button { showSearch = true } label: {
                        HStack {
                            Image(systemName: "magnifyingglass")
                            Text("Where to?")
                            Spacer()
                        }
                        .font(.system(size: 17, weight: .medium))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(.regularMaterial)
                        .cornerRadius(14)
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                    }
                    .foregroundColor(.primary)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }
                Spacer()

                // Bottom bar
                VStack(spacing: 0) {
                    if nav.isNavigating {
                        // #11: current step instruction (street you're on / what to do)
                        if let inst = nav.currentStep?.instructions, !inst.isEmpty {
                            Text(inst)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 24)
                                .padding(.top, 12)
                        }
                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("ETA").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                                Text(etaText).font(.system(size: 24, weight: .bold, design: .rounded))
                            }
                            Spacer()
                            VStack(spacing: 0) {
                                Text(speedText).font(.system(size: 56, weight: .bold, design: .rounded))
                                Text("mph").font(.system(size: 13, weight: .medium)).foregroundColor(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("Left").font(.system(size: 11, weight: .medium)).foregroundColor(.secondary)
                                Text(remainingText).font(.system(size: 24, weight: .bold, design: .rounded))
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                        // #1: requires confirmation to end ride
                        Button { showEndRideConfirm = true } label: {
                            Text("End Ride")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.red.opacity(0.85))
                                .cornerRadius(12)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)

                    } else if nav.arrived {
                        VStack(spacing: 12) {
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 30)).foregroundColor(.green)
                                Text("You've arrived!")
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                            }
                            .padding(.top, 8)
                            Button { nav.endNavigation() } label: {
                                Text("Done")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(Color.green.opacity(0.85))
                                    .cornerRadius(12)
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                        }
                    } else {
                        HStack {
                            Spacer()
                            VStack(spacing: 2) {
                                Text(speedText).font(.system(size: 56, weight: .bold, design: .rounded))
                                Text("mph").font(.system(size: 14, weight: .medium)).foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 20)
                    }
                }
                .background(.regularMaterial)
                .clipShape(RoundedCorner(radius: 22, corners: [.topLeft, .topRight]))
            }
            // #1: confirmation dialog — placed here so it covers the full screen
            .confirmationDialog("End navigation?", isPresented: $showEndRideConfirm, titleVisibility: .visible) {
                Button("End Ride", role: .destructive) { nav.endNavigation() }
                Button("Cancel", role: .cancel) {}
            }

            // Top-right controls when not navigating
            if !nav.isNavigating {
                VStack {
                    HStack {
                        Spacer()
                        VStack(spacing: 16) {
                            // #12: scooter icon toggle
                            Button {
                                withAnimation { showScooters.toggle() }
                                if !showScooters { selectedScooter = nil }
                            } label: {
                                Image(systemName: "scooter")
                                    .font(.system(size: 24, weight: .medium))
                                    .foregroundColor(showScooters ? .green : Color(.systemGray3))
                                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                            }
                            // #3: locate-me button so user can re-center after panning
                            Button {
                                if let coord = loc.location?.coordinate {
                                    camera = .region(MKCoordinateRegion(
                                        center: coord,
                                        span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                                    ))
                                }
                            } label: {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 22, weight: .medium))
                                    .foregroundColor(.blue)
                                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                            }
                        }
                        .padding(.trailing, 16)
                        .padding(.top, 68)
                    }
                    Spacer()
                }

                // #13: scooter feed status pill
                if showScooters {
                    VStack {
                        Spacer()
                        HStack {
                            Group {
                                if feed.isLoading {
                                    HStack(spacing: 6) {
                                        ProgressView().tint(.green).scaleEffect(0.75)
                                        Text("Finding scooters…")
                                    }
                                } else if feed.loadFailed {
                                    Text("No scooters in your area")
                                } else if !feed.vehicles.isEmpty {
                                    Text("\(feed.vehicles.count) scooters nearby")
                                }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.regularMaterial)
                            .cornerRadius(20)
                            Spacer()
                        }
                        .padding(.leading, 16)
                        .padding(.bottom, 100)
                    }
                }
            }

            // Scooter detail card
            if let scooter = selectedScooter {
                VStack {
                    Spacer()
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top) {
                            HStack(spacing: 8) {
                                Circle().fill(scooter.provider.color).frame(width: 10, height: 10)
                                Text("\(scooter.provider.label) Scooter")
                                    .font(.system(size: 18, weight: .bold))
                            }
                            Spacer()
                            Button {
                                withAnimation(.spring(duration: 0.3)) { selectedScooter = nil }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 24)).foregroundColor(.secondary)
                            }
                        }
                        HStack(spacing: 28) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Range").font(.caption).foregroundColor(.secondary)
                                Text(scooter.rangeText).font(.system(size: 24, weight: .bold, design: .rounded))
                            }
                            if let battery = scooter.batteryText {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Battery").font(.caption).foregroundColor(.secondary)
                                    Text(battery).font(.system(size: 24, weight: .bold, design: .rounded))
                                }
                            }
                        }
                        // #8: navigate to scooter + open in app side by side
                        HStack(spacing: 10) {
                            Button {
                                guard let l = loc.location else { return }
                                let item = MKMapItem(placemark: MKPlacemark(coordinate: scooter.coordinate))
                                item.name = "\(scooter.provider.label) Scooter"
                                selectedScooter = nil
                                nav.calculateRoute(to: item, from: l)
                            } label: {
                                Text("Navigate Here")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(Color.blue)
                                    .cornerRadius(12)
                            }
                            Button { scooter.openInApp() } label: {
                                Text("Open in \(scooter.provider.label)")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(scooter.provider.color)
                                    .cornerRadius(12)
                            }
                        }
                    }
                    .padding(20)
                    .background(.regularMaterial)
                    .clipShape(RoundedCorner(radius: 22, corners: [.topLeft, .topRight]))
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showSearch) {
            SearchView(isPresented: $showSearch, userLocation: loc.location?.coordinate, recents: recents) { item in
                guard let l = loc.location else { return }
                recents.add(item)
                nav.calculateRoute(to: item, from: l)
            }
        }
        .overlay {
            if nav.isCalculating {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().tint(.white).scaleEffect(1.4)
                        Text(nav.isRerouting ? "Recalculating…" : "Calculating route…")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white)
                    }
                    .padding(28)
                    .background(.ultraThinMaterial)
                    .cornerRadius(16)
                }
                .transition(.opacity)
            }
        }
        // #4: route failure alert
        .alert("Route Unavailable", isPresented: $showRouteError) {
            Button("OK") { nav.routeError = nil; showRouteError = false }
        } message: {
            Text(nav.routeError ?? "Could not calculate a route. Please try again.")
        }
        .preferredColorScheme(.dark)
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat; var corners: UIRectCorner
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: corners,
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}
