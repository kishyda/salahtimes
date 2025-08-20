//
//  Location.swift
//  salahtimes
//
//  Created by ykp on 4/12/25.
//

import CoreLocation
import Foundation

struct LocationJson: Decodable {
    let features: [Feature]

    struct Feature: Decodable {
        let properties: Properties

        struct Properties: Decodable {
            let geocoding: Geocoding

            struct Geocoding: Decodable {
                let label: String
            }
        }
    }
}

class LocationFetcher: NSObject, CLLocationManagerDelegate {
    let locationManager = CLLocationManager()

    private var continuation: CheckedContinuation<CLLocationCoordinate2D, Error>?
    private var authContinuation: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestAuthorizationIfNeeded() async {
        let status = locationManager.authorizationStatus

        if status == .notDetermined {
            await withCheckedContinuation { continuation in
                self.authContinuation = continuation
                locationManager.requestWhenInUseAuthorization()
            }
        }
    }

    func getLocation() async throws -> CLLocationCoordinate2D {
        if let location = locationManager.location {
            return location.coordinate
        }

        await requestAuthorizationIfNeeded()

        return try await withCheckedThrowingContinuation { continuation in
            guard self.continuation == nil else {
                continuation.resume(
                    throwing: NSError(
                        domain: "LocationFetcher",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Already waiting for location"]
                    ))
                return
            }

            self.continuation = continuation
            locationManager.requestLocation()
        }
    }

    func getCityAndCountry() async -> String {
        do {
            let location = try await getLocation()
            let (data, _) = try await URLSession.shared.data(
                from: URL( string: "https://nominatim.openstreetmap.org/reverse?format=geocodejson&lat=\(location.latitude)&lon=\(location.longitude)&zoom=10" )!)
            print(String(data: data, encoding: .utf8)!)
            let json = try JSONDecoder().decode(LocationJson.self, from: data)
            return json.features[0].properties.geocoding.label
        } catch let e {
            print(e)
            return "SOMETHING WRONG"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.first else {
            self.continuation?.resume(
                throwing: NSError(
                    domain: "LocationFetcher",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "No location found"]
                ))
            self.continuation = nil
            return
        }

        self.continuation?.resume(returning: location.coordinate)
        self.continuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        self.continuation?.resume(throwing: error)
        self.continuation = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedAlways || status == .authorized {
            authContinuation?.resume()
            authContinuation = nil
        }
    }
}
