import Foundation
import CoreLocation
import MapKit
import RicoCore

/// Busca restaurantes por nombre. Protocolo para poder probar con datos falsos.
@MainActor
public protocol BuscadorLugares {
    func buscar(_ texto: String) async throws -> [LugarEncontrado]
}

@MainActor
public protocol BuscadorAlrededor {
    func cercaDeMi() async throws -> [LugarEncontrado]
}

extension BuscadorMapKit: BuscadorAlrededor {
    private enum ErrorUbicacion: Error { case noDisponible }

    /// Una sola lectura a petición del usuario, después de pulsar LocationButton.
    public func cercaDeMi() async throws -> [LugarEncontrado] {
        guard let centro = await Self.ubicacionPuntual() else { throw ErrorUbicacion.noDisponible }
        try Task.checkCancellation()
        let peticion = MKLocalPointsOfInterestRequest(center: centro, radius: 400)
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(
            including: FiltroSitios.restauracion.map(MKPointOfInterestCategory.init(rawValue:))
        )
        let busqueda = MKLocalSearch(request: peticion)
        return try await withCheckedThrowingContinuation { continuacion in
            busqueda.start { respuesta, error in
                if let error {
                    continuacion.resume(throwing: error)
                } else {
                    let lugares = (respuesta?.mapItems ?? []).compactMap(Self.lugar).filter {
                        FiltroSitios.esValido(nombre: $0.nombre, categoria: $0.categoria, permitidas: FiltroSitios.restauracion)
                    }
                    continuacion.resume(returning: lugares)
                }
            }
        }
    }

    nonisolated private static func ubicacionPuntual() async -> CLLocationCoordinate2D? {
        await withTaskGroup(of: CLLocationCoordinate2D?.self) { grupo in
            grupo.addTask {
                do {
                    for try await lectura in CLLocationUpdate.liveUpdates() {
                        if let lugar = lectura.location, lugar.horizontalAccuracy >= 0,
                           abs(lugar.timestamp.timeIntervalSinceNow) < 60 {
                            return lugar.coordinate
                        }
                    }
                } catch { return nil }
                return nil
            }
            grupo.addTask {
                try? await Task.sleep(for: .seconds(6))
                return nil
            }
            let resultado = await grupo.next() ?? nil
            grupo.cancelAll()
            return resultado
        }
    }
}

/// Búsqueda con Apple Maps (`MKLocalSearch`): sin coste por consulta.
@MainActor
public final class BuscadorMapKit: BuscadorLugares {
    private var busquedaActual: MKLocalSearch?

    public init() {}

    public func buscar(_ texto: String) async throws -> [LugarEncontrado] {
        let consulta = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard consulta.count >= 2 else { return [] }

        let peticion = MKLocalSearch.Request()
        peticion.naturalLanguageQuery = consulta
        peticion.resultTypes = .pointOfInterest
        // Todo lo que es comer o beber, sin las tiendas de comida (supermercados, ultramarinos).
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(
            including: FiltroSitios.restauracion.map(MKPointOfInterestCategory.init(rawValue:))
        )

        busquedaActual?.cancel()
        let busqueda = MKLocalSearch(request: peticion)
        busquedaActual = busqueda

        return try await withCheckedThrowingContinuation { continuacion in
            busqueda.start { respuesta, error in
                if let error {
                    continuacion.resume(throwing: error)
                } else {
                    let lugares = (respuesta?.mapItems ?? []).compactMap(Self.lugar).filter {
                        FiltroSitios.esValido(nombre: $0.nombre, categoria: $0.categoria, permitidas: FiltroSitios.restauracion)
                    }
                    continuacion.resume(returning: lugares)
                }
            }
        }
    }

    public nonisolated static func lugar(_ item: MKMapItem) -> LugarEncontrado? {
        guard let nombre = item.name else { return nil }
        let marca = item.placemark
        var identificador: String?
        if #available(iOS 18.0, *) {
            identificador = item.identifier?.rawValue
        }
        let calle = [marca.thoroughfare, marca.subThoroughfare].compactMap { $0 }.joined(separator: " ")
        return LugarEncontrado(
            mapItemID: identificador,
            nombre: nombre,
            direccion: calle.isEmpty ? nil : calle,
            ciudad: marca.locality,
            pais: marca.country,
            latitud: marca.coordinate.latitude,
            longitud: marca.coordinate.longitude,
            telefono: item.phoneNumber,
            web: item.url,
            categoria: item.pointOfInterestCategory?.rawValue
        )
    }
}
