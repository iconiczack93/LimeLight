import MapKit
import CoreLocation
import AVFoundation
import UIKit

class RouteManager: NSObject, ObservableObject {
    @Published var route: MKRoute?
    @Published var currentStepIndex: Int = 0
    @Published var distanceToNextManeuver: Double = 0
    @Published var remainingDistance: Double = 0
    @Published var eta: Date?
    @Published var isNavigating: Bool = false
    @Published var arrived: Bool = false
    @Published var isCalculating: Bool = false
    @Published var destination: CLLocationCoordinate2D?
    @Published var isRerouting = false
    @Published var routeError: String? = nil

    private let speech = AVSpeechSynthesizer()
    private var didHapticAt150 = false
    private var didHapticAt50 = false
    private var didAnnounce200 = false
    private var didAnnounce50 = false
    private var didArrive = false
    private var storedDestination: MKMapItem?
    private var lastRerouteTime: Date = .distantPast
    private let rerouteCooldown: TimeInterval = 10
    private let offRouteThreshold: Double = 50 // meters from step polyline

    var currentStep: MKRoute.Step? {
        guard let route, currentStepIndex < route.steps.count else { return nil }
        return route.steps[currentStepIndex]
    }

    func calculateRoute(to destinationItem: MKMapItem, from location: CLLocation) {
        isCalculating = true
        routeError = nil
        storedDestination = destinationItem
        destination = destinationItem.placemark.location?.coordinate ?? destinationItem.placemark.coordinate

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: location.coordinate))
        request.destination = destinationItem
        request.transportType = .automobile

        MKDirections(request: request).calculate { [weak self] response, _ in
            guard let self, let route = response?.routes.first else {
                DispatchQueue.main.async {
                    self?.isCalculating = false
                    self?.isRerouting = false
                    self?.routeError = "Could not find a route to that destination."
                }
                return
            }
            DispatchQueue.main.async {
                self.route = route
                self.currentStepIndex = 0
                self.isNavigating = true
                self.isCalculating = false
                self.isRerouting = false
                self.remainingDistance = route.distance
                self.eta = Date().addingTimeInterval(route.expectedTravelTime)
                self.didHapticAt150 = false
                self.didHapticAt50 = false
                self.didAnnounce200 = true
                self.didAnnounce50 = false
                self.didArrive = false
                self.arrived = false
                if let first = route.steps.first {
                    self.speak(first.instructions)
                }
            }
        }
    }

    func updateLocation(_ location: CLLocation) {
        guard let route, isNavigating, currentStepIndex < route.steps.count else { return }

        let step = route.steps[currentStepIndex]
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: step.polyline.pointCount)
        step.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: step.polyline.pointCount))

        guard let last = coords.last else { return }
        let dist = location.distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude))
        distanceToNextManeuver = dist

        // Off-route detection: if too far from the current step's polyline, reroute
        if !isRerouting && !didArrive {
            let minDist = minDistanceFromCoords(location, coords)
            if minDist > offRouteThreshold && Date().timeIntervalSince(lastRerouteTime) > rerouteCooldown {
                reroute(from: location)
                return
            }
        }

        // Early warning ~200m out — "In 200 meters, turn left on Market Street"
        if dist < 200 && !didAnnounce200 {
            didAnnounce200 = true
            let nextIdx = currentStepIndex + 1
            if nextIdx < route.steps.count {
                let nextInst = route.steps[nextIdx].instructions
                if !nextInst.isEmpty {
                    let m = Int((dist / 10).rounded() * 10)
                    speak("In \(m) meters, \(nextInst)")
                }
            }
        }

        // Final call ~50m out — "Turn left on Market Street"
        if dist < 50 && !didAnnounce50 {
            didAnnounce50 = true
            haptic(.heavy)
            let nextIdx = currentStepIndex + 1
            if nextIdx < route.steps.count {
                let nextInst = route.steps[nextIdx].instructions
                if !nextInst.isEmpty { speak(nextInst) }
            }
        }

        if dist < 150 && !didHapticAt150 {
            didHapticAt150 = true
            haptic(.medium)
        }

        // Advance step silently at 30m
        if dist < 30 && currentStepIndex < route.steps.count - 1 {
            currentStepIndex += 1
            didHapticAt150 = false
            didHapticAt50 = false
            didAnnounce200 = false
            didAnnounce50 = false
        }

        // Arrival: within 25m of the last step's endpoint
        if !didArrive && currentStepIndex == route.steps.count - 1 && dist < 25 {
            didArrive = true
            arrived = true
            isNavigating = false
            haptic(.heavy)
            speak("You have arrived.")
            return
        }

        // Update remaining distance from steps ahead
        var rem = dist
        for i in (currentStepIndex + 1)..<route.steps.count {
            rem += route.steps[i].distance
        }
        remainingDistance = rem
        // Use actual speed when moving (> ~2 mph), otherwise assume 15 mph (Lime SF speed limit)
        let avgSpeed = location.speed > 0.9 ? location.speed : 6.7
        eta = Date().addingTimeInterval(rem / avgSpeed)
    }

    func endNavigation() {
        isNavigating = false
        arrived = false
        didArrive = false
        isCalculating = false
        isRerouting = false
        storedDestination = nil
        destination = nil
        route = nil
        currentStepIndex = 0
        didAnnounce200 = false
        didAnnounce50 = false
        speech.stopSpeaking(at: .immediate)
    }

    private func reroute(from location: CLLocation) {
        guard let dest = storedDestination else { return }
        isRerouting = true
        lastRerouteTime = Date()
        speak("Recalculating.")
        calculateRoute(to: dest, from: location)
    }

    private func minDistanceFromCoords(_ location: CLLocation, _ coords: [CLLocationCoordinate2D]) -> CLLocationDistance {
        coords
            .filter { $0.latitude != kCLLocationCoordinate2DInvalid.latitude }
            .map { location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) }
            .min() ?? .infinity
    }

    private func speak(_ text: String) {
        guard !text.isEmpty else { return }
        speech.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.52
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .allowBluetooth, .allowAirPlay])
        try? AVAudioSession.sharedInstance().setActive(true)
        speech.speak(utterance)
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        g.impactOccurred()
    }
}
