import Foundation
import Observation
import UserNotifications
import Modelos
import RicoCore

/// Enlaces `rico://visita/<uuid>`: abren la ficha para valorar esa visita.
public enum EnlaceVisita {
    public static func url(_ id: UUID) -> URL {
        URL(string: "rico://visita/\(id.uuidString.lowercased())")!
    }

    /// El id de la visita si el enlace es `rico://visita/<uuid>`; `nil` para cualquier otro.
    public static func visita(de url: URL) -> UUID? {
        guard url.scheme?.lowercased() == "rico", url.host()?.lowercased() == "visita" else { return nil }
        let partes = url.pathComponents.filter { $0 != "/" }
        guard partes.count == 1 else { return nil }
        return UUID(uuidString: partes[0])
    }
}

/// Visita que hay que abrir porque se tocó un aviso o un enlace. La raíz de la app la observa.
@MainActor
@Observable
public final class AperturaVisita {
    public static let compartida = AperturaVisita()

    public var pendiente: UUID?
    public var nueva = false

    public init() {}

    /// Atiende el enlace si es de una visita. Devuelve `false` si es de otra cosa.
    @discardableResult
    public func abrir(_ url: URL) -> Bool {
        guard let id = EnlaceVisita.visita(de: url) else { return false }
        pendiente = id
        return true
    }
}

/// Avisos locales con `UNUserNotificationCenter`.
@MainActor
public final class NotificadorLocal: Notificador {
    nonisolated static let categoria = "RICO_VALORAR"
    nonisolated static let accionValorar = "RICO_VALORAR_ACCION"
    nonisolated static let claveEnlace = "enlace"

    nonisolated static let accionAplazar = "RICO_MAS_TARDE"
    nonisolated static let categoriaFinal = "RICO_RECORDATORIO"
    private static var generacion = UUID()
    private let perfil = NotificadorLocal.generacion

    public init() {}

    public static func cerrarPerfil() {
        generacion = UUID()
        let centro = UNUserNotificationCenter.current()
        centro.removeAllPendingNotificationRequests()
        centro.removeAllDeliveredNotifications()
        AperturaVisita.compartida.nueva = false
        DiagnosticoAtajo.limpiar()
    }

    public static func registrarCategorias() {
        let valorar = UNNotificationAction(
            identifier: accionValorar,
            title: String(localized: "Valorar", bundle: .module),
            options: [.foreground, .authenticationRequired]
        )
        let aplazar = UNNotificationAction(
            identifier: accionAplazar,
            title: String(localized: "Más tarde", bundle: .module),
            options: [.authenticationRequired]
        )
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: categoria, actions: [valorar, aplazar], intentIdentifiers: []),
            UNNotificationCategory(identifier: categoriaFinal, actions: [valorar], intentIdentifiers: [])
        ])
    }

    public func programarValoracion(visitaID: UUID, sitio: String?, importe: Importe?, retraso: TimeInterval) async {
        await programar(visitaID, retraso: retraso)
    }

    public func programarEstancia(visitaID: UUID, sitio: String, desde: Date, hasta: Date) async {
        await programar(visitaID, retraso: 5 * 60)
    }

    /// El detalle se consulta en SwiftData después de desbloquear el teléfono.
    public static func contenidoVisita(_ id: UUID, aplazada: Bool = false) -> UNMutableNotificationContent {
        let contenido = UNMutableNotificationContent()
        contenido.title = String(localized: "¿Qué tal la comida?", bundle: .module)
        contenido.body = String(localized: "Toca para puntuar tu visita.", bundle: .module)
        contenido.sound = .default
        contenido.categoryIdentifier = aplazada ? categoriaFinal : categoria
        contenido.threadIdentifier = "rico.valorar"
        contenido.userInfo = [claveEnlace: EnlaceVisita.url(id).absoluteString]
        return contenido
    }

    func programar(_ id: UUID, retraso: TimeInterval, aplazada: Bool = false) async {
        guard await PermisoNotificaciones.estadoActual().permiteAvisos, perfil == Self.generacion else { return }
        let peticion = UNNotificationRequest(
            identifier: id.uuidString,
            content: Self.contenidoVisita(id, aplazada: aplazada),
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, retraso), repeats: false)
        )
        do {
            try await UNUserNotificationCenter.current().add(peticion)
            if perfil != Self.generacion { cancelar(visitaID: id) }
        } catch {
            Registro.captura.error("No se pudo programar el aviso de visita")
        }
    }

    /// Aviso de muestra para comprobar que llegan, desde la guía de captura.
    public func probar() async {
        let contenido = UNMutableNotificationContent()
        contenido.title = String(localized: "Así te avisará Rico", bundle: .module)
        contenido.body = String(localized: "Un rato después de pagar o de comer fuera, te llegará un aviso como este para valorar el sitio.", bundle: .module)
        contenido.sound = .default
        let peticion = UNNotificationRequest(
            identifier: "rico.prueba",
            content: contenido,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        )
        try? await UNUserNotificationCenter.current().add(peticion)
    }

    public func cancelar(visitaID: UUID) {
        let centro = UNUserNotificationCenter.current()
        centro.removePendingNotificationRequests(withIdentifiers: [visitaID.uuidString])
        centro.removeDeliveredNotifications(withIdentifiers: [visitaID.uuidString])
    }
}

/// Recibe los toques en los avisos y abre la visita.
@MainActor
public final class DelegadoNotificaciones: NSObject, UNUserNotificationCenterDelegate {
    public static let compartido = DelegadoNotificaciones()

    private var siguePendiente: @MainActor (UUID) -> Bool = { _ in false }

    /// Pone el delegado y registra las acciones. Llamar al arrancar la app.
    public static func activar(siguePendiente: @escaping @MainActor (UUID) -> Bool) {
        compartido.siguePendiente = siguePendiente
        UNUserNotificationCenter.current().delegate = compartido
        NotificadorLocal.registrarCategorias()
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let contenido = response.notification.request.content
        guard let texto = contenido.userInfo[NotificadorLocal.claveEnlace] as? String,
              let url = URL(string: texto), let id = EnlaceVisita.visita(de: url)
        else { return }
        if response.actionIdentifier == NotificadorLocal.accionAplazar {
            await aplazar(id)
        } else if response.actionIdentifier == NotificadorLocal.accionValorar
                    || response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            await MainActor.run { AperturaVisita.compartida.pendiente = id }
        }
    }

    private func aplazar(_ id: UUID) async {
        guard siguePendiente(id) else { return }
        let avisos = NotificadorLocal()
        await avisos.programar(id, retraso: 60 * 60, aplazada: true)
        if !siguePendiente(id) { avisos.cancelar(visitaID: id) }
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

/// Estado del permiso de notificaciones.
public enum EstadoPermiso: Sendable, Equatable {
    case sinPreguntar
    case concedido
    case denegado

    public var permiteAvisos: Bool { self == .concedido }
}

/// Permiso de notificaciones, para la guía del atajo.
@MainActor
@Observable
public final class PermisoNotificaciones {
    public private(set) var estado: EstadoPermiso = .sinPreguntar

    public init() {}

    public func actualizar() async {
        estado = await Self.estadoActual()
    }

    public func pedir() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            Registro.captura.error("No se pudo pedir permiso de notificaciones: \(String(describing: error), privacy: .public)")
        }
        await actualizar()
    }

    nonisolated static func estadoActual() async -> EstadoPermiso {
        await withCheckedContinuation { continuacion in
            UNUserNotificationCenter.current().getNotificationSettings { ajustes in
                let estado: EstadoPermiso = switch ajustes.authorizationStatus {
                case .authorized, .provisional, .ephemeral: .concedido
                case .denied: .denegado
                case .notDetermined: .sinPreguntar
                @unknown default: .sinPreguntar
                }
                continuacion.resume(returning: estado)
            }
        }
    }
}

extension Importe {
    /// «48,00 €» según el idioma del usuario.
    var textoMoneda: String {
        decimal.formatted(.currency(code: divisa))
    }
}
