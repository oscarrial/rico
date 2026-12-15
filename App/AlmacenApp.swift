import Foundation
import SwiftData
import Modelos
import Cuenta
import Captura

/// Bases locales abiertas por la app, una por cuenta. La app y la acción de Atajos
/// («Registrar pago») usan el mismo contenedor, así lo que guarda el atajo aparece al momento.
@MainActor
enum AlmacenApp {
    private static var abiertos: [String: ModelContainer] = [:]
    static let servicio = ConfiguracionSupabase.desdeInfoPlist().map {
        ServicioCuentaSupabase(cliente: ClienteRico.crear($0))
    }

    /// En modo con cuenta, no basta con recordar el UUID de la última sesión.
    static var perfilCaptura: String? {
        guard let servicio else { return "local" }
        guard let id = servicio.sesionActual?.id.uuidString,
              UserDefaults.standard.string(forKey: EstadoCuenta.claveBorradoLocalPendiente) != id
        else { return nil }
        return id
    }

    static func cambiarPerfil(_ perfil: String?) {
        let anterior = UserDefaults.standard.string(forKey: "usuarioActivo")
        // Al actualizar, retira una sola vez los avisos antiguos con importes visibles.
        let clave = "rico.avisosPrivados.v1"
        if anterior != perfil || !UserDefaults.standard.bool(forKey: clave) {
            UserDefaults.standard.set(true, forKey: clave)
            NotificadorLocal.cerrarPerfil()
            AperturaVisita.compartida.pendiente = nil
            UserDefaults.standard.set(perfil, forKey: "usuarioActivo")
        }
        DetectorEstancias.compartido.cambiarPerfil(perfil)
    }

    /// Abre (o reutiliza) la base local de esa cuenta.
    static func contenedor(usuario: UUID?) -> ModelContainer {
        let clave = ContenedorRico.nombreAlmacen(usuario: usuario)
        if let abierto = abiertos[clave] { return abierto }
        let nuevo = abrir(usuario: usuario)
        abiertos[clave] = nuevo
        return nuevo
    }

    private static func abrir(usuario: UUID?) -> ModelContainer {
        do {
            return try ContenedorRico.crear(usuario: usuario)
        } catch {
            // Sin firma (simulador de CI) no hay App Group: base local de la app.
            Registro.datos.notice("Sin App Group (\(String(describing: error), privacy: .public)); se usa el almacenamiento de la app.")
            do {
                return try ContenedorRico.crear(usuario: usuario, usarGrupo: false)
            } catch {
                fatalError("No se pudo abrir la base de datos: \(error)")
            }
        }
    }
}
