import CryptoKit
import Foundation
import Modelos
import RicoCore

/// Datos de corta duración privados del dispositivo, aislados por perfil.
public struct HistorialEstancias {
    private let preferencias: UserDefaults
    private let base: String

    public init(preferencias: UserDefaults = .standard, perfil: String? = nil) {
        self.preferencias = preferencias
        base = "estancias.\(perfil ?? preferencias.string(forKey: "estancias.perfil") ?? "local")."
    }

    private func leer<T: Codable>(_ tipo: T.Type, _ clave: String) -> [T] {
        guard let datos = preferencias.data(forKey: base + clave) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: datos)) ?? []
    }

    private func guardar<T: Codable>(_ datos: [T], _ clave: String) {
        preferencias.set(try? JSONEncoder().encode(datos), forKey: base + clave)
    }

    public func borrar() {
        for clave in ["noches", "silenciados", "descartes", "clave"] {
            preferencias.removeObject(forKey: base + clave)
        }
    }

    public func noches(ahora: Date = .now) -> [LugarDormido] {
        let todas = leer(LugarDormido.self, "noches")
        let recientes = todas.filter { ahora.timeIntervalSince($0.fecha) < 30 * 86400 }
        if recientes.count != todas.count { guardar(recientes, "noches") }
        return recientes
    }

    /// Basta con una zona aproximada de unos cien metros.
    public func anotarNoche(_ lugar: LugarDormido) {
        var todas = noches(ahora: lugar.fecha)
        todas.append(LugarDormido(
            latitud: (lugar.latitud * 1000).rounded() / 1000,
            longitud: (lugar.longitud * 1000).rounded() / 1000,
            fecha: Calendar.current.startOfDay(for: lugar.fecha)
        ))
        guardar(Array(todas.suffix(30)), "noches")
    }

    public var silenciados: Set<String> {
        Set(preferencias.stringArray(forKey: base + "silenciados") ?? [])
    }

    public func silenciar(_ id: String) {
        preferencias.set(Array(silenciados.union([id])), forKey: base + "silenciados")
    }

    public static func idLugar(de restaurante: Restaurante) -> String? {
        if let mapItemID = restaurante.mapItemID { return mapItemID }
        guard let latitud = restaurante.latitud, let longitud = restaurante.longitud else { return nil }
        return "\(restaurante.nombre)|\(latitud)|\(longitud)"
    }

    private struct Descarte: Codable {
        let huella: Data
        let fecha: Date
        let creado: Date
    }

    /// La segunda señal puede llegar tras haber descartado la primera. No retenemos el pago.
    private func huella(_ texto: String) -> Data {
        let clave: Data
        if let guardada = preferencias.data(forKey: base + "clave") {
            clave = guardada
        } else {
            clave = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            preferencias.set(clave, forKey: base + "clave")
        }
        return Data(HMAC<SHA256>.authenticationCode(for: Data(texto.utf8), using: SymmetricKey(data: clave)))
    }

    private func descartes() -> [Descarte] {
        let todos = leer(Descarte.self, "descartes")
        let recientes = todos.filter { Date().timeIntervalSince($0.creado) < 86400 }
        if todos.count != recientes.count { guardar(recientes, "descartes") }
        return recientes
    }

    func descartar(_ claves: Set<String>, fecha: Date) {
        let nuevos = claves.map { Descarte(huella: huella($0), fecha: fecha, creado: .now) }
        guardar(Array((descartes() + nuevos).suffix(64)), "descartes")
    }

    func yaDescartado(_ claves: Set<String>, desde: Date, hasta: Date) -> Bool {
        let registros = descartes()
        guard !registros.isEmpty else { return false }
        let huellas = Set(claves.map { huella($0) })
        return registros.contains { desde <= $0.fecha && $0.fecha <= hasta && huellas.contains($0.huella) }
    }
}
