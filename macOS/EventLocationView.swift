import MapKit
import SwiftUI

/// Kaartje bij het adres van een afspraak, met een schatting van de reistijd per auto vanaf kantoor of thuis.
struct EventLocationView: View {
    let location: String
    /// Aankomst: het begin van de afspraak.
    let arrival: Date
    /// In de editor: kaart links, de reistijd vanaf kantoor én thuis ernaast (geen keuze).
    var sideBySide = false

    private enum Origin: String, CaseIterable, Identifiable {
        case office = "Kantoor", home = "Thuis"
        var id: String { rawValue }
    }

    @AppStorage(SettingsKey.officeAddress) private var officeAddress = AppSettings.defaultOfficeAddress
    @AppStorage(SettingsKey.homeAddress) private var homeAddress = ""

    @State private var origin: Origin = .office
    @State private var destination: MKMapItem?
    @State private var position: MapCameraPosition = .automatic
    @State private var travel: (time: TimeInterval, distance: CLLocationDistance)?
    /// Naast elkaar: beide vertrekpunten.
    @State private var travels: [String: (time: TimeInterval, distance: CLLocationDistance)] = [:]
    @State private var note: String?
    @State private var isWorking = true

    private struct TravelKey: Equatable {
        var origin: String
        var address: String
        var destinationFound: Bool
    }

    private var originAddress: String { origin == .office ? officeAddress : homeAddress }

    var body: some View {
        Group {
            if sideBySide {
                VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 18) {
                    map.frame(maxWidth: .infinity)
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                        ForEach(Origin.allCases) { origin in
                            GridRow {
                                Text(origin.rawValue)
                                    .font(.werk(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.fieldLabel)
                                if let travel = travels[origin.rawValue] {
                                    Text(Self.duration(travel.time))
                                        .font(.werk(size: 15, weight: .semibold))
                                        .foregroundStyle(ThingsColor.textPrimary)
                                    Text("\(Int((travel.distance / 1000).rounded())) km")
                                        .font(.werk(size: 12))
                                        .foregroundStyle(ThingsColor.textSecondary)
                                } else {
                                    Text("–").foregroundStyle(ThingsColor.textTertiary)
                                }
                            }
                        }
                    }
                    .monospacedDigit()
                    .fixedSize()
                }
                if let note { Text(note).thingsFont(.metadata).foregroundStyle(ThingsColor.textTertiary) }
                }
            } else {
                stacked
            }
        }
        .task(id: location) {
            isWorking = true
            // Het vertrekpunt tegelijk alvast opzoeken (komt in het geheugen), zodat de reistijd niet daarop wacht.
            let originText = originAddress
            Task { await Self.warm(originText) }
            let found = await Self.mapItem(for: location)
            // De kaart pas na het openen van de editor: Kaarten tekent zijn eerste beeld op de hoofddraad, en dat
            // hield het openen een kwart seconde op.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            destination = found
            if let destination {
                position = .region(MKCoordinateRegion(center: destination.placemark.coordinate,
                                                      latitudinalMeters: 2500, longitudinalMeters: 2500))
            } else {
                note = "Dit adres is niet gevonden in Kaarten."
            }
            isWorking = false
        }
        .task(id: TravelKey(origin: sideBySide ? "beide" : origin.rawValue,
                            address: sideBySide ? officeAddress + "|" + homeAddress : originAddress,
                            destinationFound: destination != nil)) {
            if sideBySide {
                travels = [:]
                for each in Origin.allCases {
                    let address = each == .office ? officeAddress : homeAddress
                    if let found = await Self.eta(from: address, to: destination, arrival: arrival) {
                        travels[each.rawValue] = found
                    }
                }
            } else {
                await estimate()
            }
        }
    }

    @ViewBuilder private var map: some View {
        let radius: CGFloat = ThemeStore.shared.look == .etiket ? 0 : (ThemeStore.shared.look == .glas ? 14 : 8)
        if let destination {
            Map(position: $position) {
                Marker(location, coordinate: destination.placemark.coordinate)
            }
            .frame(height: sideBySide ? 130 : 150)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button {
                    destination.openInMaps()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .padding(6)
                .help("Open in Kaarten")
            }
        } else if isWorking {
            ProgressView().controlSize(.small)
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 8) {
            map

            WerkSegmented(title: "Vanaf", selection: $origin, options: Origin.allCases.map { ($0, $0.rawValue) },
                          hidesLabel: true)
                .frame(maxWidth: ThemeStore.shared.look == .glas ? nil : 200, alignment: .leading)

            if let travel {
                let departure = arrival.addingTimeInterval(-travel.time)
                Text("Per auto \(Self.duration(travel.time)) (\(Int((travel.distance / 1000).rounded())) km) vanaf \(origin.rawValue.lowercased()) · vertrek rond \(DutchDate.time(departure))")
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textSecondary)
            } else if let note {
                Text(note).thingsFont(.metadata).foregroundStyle(ThingsColor.textTertiary)
            }
        }
    }

    /// Reistijd per auto naar het adres; nil als iets niet gevonden of berekend kon worden.
    private static func eta(from address: String, to destination: MKMapItem?,
                            arrival: Date) async -> (time: TimeInterval, distance: CLLocationDistance)? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let destination, !trimmed.isEmpty, let source = await mapItem(for: trimmed) else { return nil }
        var request = MKDirections.Request()
        request.source = source
        request.destination = destination
        request.transportType = .automobile
        if arrival > .now { request.arrivalDate = arrival }
        if let response = try? await MKDirections(request: request).calculateETA() {
            return (response.expectedTravelTime, response.distance)
        }
        // Verkeer voor een tijdstip dat Kaarten (nog) niet kent: opnieuw zonder tijdstip.
        request = MKDirections.Request()
        request.source = source
        request.destination = destination
        request.transportType = .automobile
        guard let response = try? await MKDirections(request: request).calculateETA() else { return nil }
        return (response.expectedTravelTime, response.distance)
    }

    private func estimate() async {
        travel = nil
        guard let destination else { return }
        let address = originAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else {
            note = "Vul het adres van \(origin.rawValue.lowercased()) in bij Voorkeuren › Agenda's."
            return
        }
        guard let source = await Self.mapItem(for: address) else {
            note = "Het adres van \(origin.rawValue.lowercased()) is niet gevonden."
            return
        }
        note = nil
        var request = MKDirections.Request()
        request.source = source
        request.destination = destination
        request.transportType = .automobile
        if arrival > .now { request.arrivalDate = arrival }
        do {
            let response = try await MKDirections(request: request).calculateETA()
            travel = (response.expectedTravelTime, response.distance)
        } catch {
            // Verkeer voor een tijdstip dat Kaarten (nog) niet kent: opnieuw zonder tijdstip.
            request = MKDirections.Request()
            request.source = source
            request.destination = destination
            request.transportType = .automobile
            if let response = try? await MKDirections(request: request).calculateETA() {
                travel = (response.expectedTravelTime, response.distance)
            } else {
                note = "Reistijd kon niet worden berekend."
            }
        }
    }

    /// Gevonden adressen (kantoor en thuis komen bij elke afspraak terug), zolang de app draait.
    @MainActor private static var found: [String: MKMapItem] = [:]

    @MainActor private static func warm(_ address: String) async {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = await mapItem(for: trimmed)
    }

    @MainActor private static func mapItem(for address: String) async -> MKMapItem? {
        let key = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let known = found[key] { return known }
        let item = await search(address)
        if let item { found[key] = item }   // niet gevonden of geen verbinding: later opnieuw proberen
        return item
    }

    private static func search(_ address: String) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = address
        // Voorkeur voor Nederland.
        request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 52.1, longitude: 5.3),
                                            span: MKCoordinateSpan(latitudeDelta: 4, longitudeDelta: 4))
        return try? await MKLocalSearch(request: request).start().mapItems.first
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) uur" : "\(minutes / 60) u \(minutes % 60) min"
    }
}
