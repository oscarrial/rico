import Foundation

/// Estado de diagnóstico sin comercio, importe, hora ni identificador de tarjeta.
@MainActor
public enum DiagnosticoAtajo {
    static let clavePrueba = "rico.atajo.prueba"
    static let claveEntrada = "rico.atajo.entrada"

    public static func anotarPrueba() {
        UserDefaults.standard.set(true, forKey: clavePrueba)
    }

    public static func anotar(_ resultado: ResultadoCaptura) {
        let estado: String
        switch resultado {
        case .fallido: estado = "error"
        case .asignado, .propuesto, .pendiente: estado = "visita"
        default: estado = "filtrado"
        }
        UserDefaults.standard.set(estado, forKey: claveEntrada)
    }

    static func limpiar() {
        UserDefaults.standard.removeObject(forKey: clavePrueba)
        UserDefaults.standard.removeObject(forKey: claveEntrada)
    }

    /// Solo enlaces públicos de Atajos emitidos por iCloud. Una configuración vacía
    /// mantiene la guía local, incluida la ruta manual de iOS 27.
    public static func plantilla(_ valor: String?) -> URL? {
        guard let valor, let url = URL(string: valor),
              url.scheme == "https", url.host == "www.icloud.com",
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              url.pathComponents.count == 3, url.pathComponents[1] == "shortcuts",
              url.lastPathComponent.count == 32, url.lastPathComponent.allSatisfy(\.isHexDigit)
        else { return nil }
        return url
    }
}
