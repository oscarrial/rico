import CoreLocation
import Foundation
import MapKit
import Modelos
import RicoCore
import Visitas

/// Búsqueda con Apple Maps limitada a una zona alrededor del pago.
@MainActor
public final class BuscadorCercanoMapKit: BuscadorLugaresCercanos {
    public init() {}

    public func buscar(_ texto: String, cerca: Coordenada, radioMetros: Double) async throws -> [LugarEncontrado] {
        let consulta = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard consulta.count >= 2 else { return [] }

        let peticion = MKLocalSearch.Request()
        peticion.naturalLanguageQuery = consulta
        peticion.resultTypes = .pointOfInterest
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(
            including: FiltroSitios.restauracion.map(MKPointOfInterestCategory.init(rawValue:))
        )
        peticion.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: cerca.latitud, longitude: cerca.longitud),
            latitudinalMeters: radioMetros * 2,
            longitudinalMeters: radioMetros * 2
        )

        let busqueda = MKLocalSearch(request: peticion)
        return try await withCheckedThrowingContinuation { continuacion in
            busqueda.start { respuesta, error in
                if let error {
                    continuacion.resume(throwing: error)
                } else {
                    // Un pago en el súper de al lado no debe proponerse como restaurante.
                    let lugares = (respuesta?.mapItems ?? []).compactMap(BuscadorMapKit.lugar).filter {
                        FiltroSitios.esValido(nombre: $0.nombre, categoria: $0.categoria, permitidas: FiltroSitios.restauracion)
                    }
                    continuacion.resume(returning: lugares)
                }
            }
        }
    }
}

/// Ubicación actual con CoreLocation. Nunca pide permiso: si no lo hay, devuelve `nil`.
@MainActor
public final class UbicacionCoreLocation: ProveedorUbicacion {
    private let limite: Duration
    private let antiguedadMaxima: TimeInterval

    /// - Parameters:
    ///   - limite: tiempo máximo esperando una lectura nueva.
    ///   - antiguedadMaxima: una lectura guardada más reciente que esto se usa sin esperar.
    public init(limite: Duration = .seconds(4), antiguedadMaxima: TimeInterval = 60) {
        self.limite = limite
        self.antiguedadMaxima = antiguedadMaxima
    }

    public func ubicacionActual() async -> Coordenada? {
        let gestor = CLLocationManager()
        switch gestor.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default: return nil
        }
        if let ultima = gestor.location, let posicion = Self.validar(ultima, antiguedad: antiguedadMaxima) {
            return posicion
        }
        return await Self.primeraLectura(limite: limite, antiguedad: antiguedadMaxima)
    }

    nonisolated private static func validar(_ lectura: CLLocation, antiguedad: TimeInterval) -> Coordenada? {
        let posicion = Coordenada(latitud: lectura.coordinate.latitude, longitud: lectura.coordinate.longitude,
                                  fecha: lectura.timestamp, precisionMetros: lectura.horizontalAccuracy)
        return posicion.valida(en: .now, antiguedadMaxima: antiguedad) ? posicion : nil
    }

    nonisolated private static func primeraLectura(limite: Duration, antiguedad: TimeInterval) async -> Coordenada? {
        await withTaskGroup(of: Coordenada?.self) { grupo in
            grupo.addTask {
                do {
                    for try await lectura in CLLocationUpdate.liveUpdates() {
                        if let lugar = lectura.location, let posicion = validar(lugar, antiguedad: antiguedad) {
                            return posicion
                        }
                    }
                } catch {
                    Registro.captura.notice("No se pudo obtener una ubicación reciente")
                }
                return nil
            }
            grupo.addTask {
                try? await Task.sleep(for: limite)
                return nil
            }
            let primera = await grupo.next() ?? nil
            grupo.cancelAll()
            return primera
        }
    }
}
