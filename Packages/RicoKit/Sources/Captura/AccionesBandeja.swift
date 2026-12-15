import Foundation
import SwiftData
import Modelos
import RicoCore

/// Solo se codifica en el borrador local. Sirve para reconciliar las dos fuentes en
/// cualquier orden sin confundir la hora del cobro con la de llegada.
struct DetalleCaptura: Codable {
    var lugares: [LugarEncontrado] = []
    var comercio: String?
    var recepcion: Date?
    var llegada: Date?
    var salida: Date?
    var avisoSolicitado = false
    var elegido = false
}

extension Visita {
    var detalleCaptura: DetalleCaptura {
        get {
            if let sugerenciasLocales, let detalle = try? JSONDecoder().decode(DetalleCaptura.self, from: sugerenciasLocales) {
                return detalle
            }
            return DetalleCaptura(comercio: pago?.comercioLimpio, recepcion: pago?.fecha)
        }
        set { sugerenciasLocales = try? JSONEncoder().encode(newValue) }
    }
}

/// Lo que el usuario hace con las visitas que esperan en la bandeja.
@MainActor
public enum AccionesBandeja {
    public static func propuestas(_ visita: Visita) -> [LugarEncontrado] {
        visita.detalleCaptura.lugares
    }

    /// Una pista sin sede, sin alternativas y sin cambios del usuario no se conserva
    /// más allá de un día. Los borradores de versiones anteriores no llevan este detalle.
    public static func purgarPistasCaducadas(en contexto: ModelContext, ahora: Date = .now) throws {
        let limite = ahora.addingTimeInterval(-86400)
        let borrador = EstadoVisita.borrador.rawValue
        let candidatas = try contexto.fetch(FetchDescriptor<Visita>(predicate: #Predicate {
            $0.estadoRaw == borrador && $0.fecha < limite
        }))
        var cambios = false
        for visita in candidatas {
            guard visita.origen == .pago, visita.sugerenciasLocales != nil, visita.restaurante == nil,
                  visita.estrellas == nil, visita.resena == nil, visita.volveriaRaw == nil,
                  visita.ocasion == nil, visita.comensales == 1, visita.pagueTodo,
                  (visita.platos ?? []).isEmpty, (visita.fotos ?? []).isEmpty,
                  visita.importe == visita.pago?.importe else { continue }
            let detalle = visita.detalleCaptura
            guard !detalle.elegido, detalle.lugares.isEmpty, let fecha = detalle.recepcion, fecha < limite else { continue }
            eliminarPago(visita, en: contexto)
            contexto.delete(visita)
            cambios = true
        }
        if cambios { try contexto.save() }
    }

    /// Visitas en borrador, la más reciente primero.
    public static func pendientes(en contexto: ModelContext) throws -> [Visita] {
        let borrador = EstadoVisita.borrador.rawValue
        let descriptor = FetchDescriptor<Visita>(
            predicate: #Predicate { $0.estadoRaw == borrador },
            sortBy: [SortDescriptor(\.fecha, order: .reverse)]
        )
        return try contexto.fetch(descriptor)
    }

    /// «Elegir sitio»: asocia la sede. El alias solo se aprende al confirmar la visita.
    @discardableResult
    public static func asignar(_ visita: Visita, lugar: LugarEncontrado, en contexto: ModelContext) throws -> Restaurante {
        let restaurante = try contexto.restaurante(para: lugar)
        try asignar(visita, restaurante: restaurante, en: contexto)
        return restaurante
    }

    /// «Elegir sitio» con un restaurante que ya está en el diario.
    public static func asignar(_ visita: Visita, restaurante: Restaurante, en contexto: ModelContext) throws {
        let anterior = visita.restaurante
        visita.restaurante = restaurante
        visita.pago?.estado = .asignado
        visita.detalleCaptura.elegido = true
        visita.detalleCaptura.lugares = []
        if let anterior, anterior !== restaurante {
            borrarSiHuerfano(anterior, en: contexto)
        }
        try contexto.save()
    }

    /// Tras valorar una visita que venía de un pago: el sitio era el bueno.
    public static func confirmar(_ visita: Visita, en contexto: ModelContext) throws {
        guard let restaurante = visita.restaurante else { return }
        if let comercio = visita.detalleCaptura.comercio {
            aprender(comercio, restaurante: restaurante, en: contexto)
        }
        eliminarPago(visita, en: contexto)
        visita.sugerenciasLocales = nil
        try contexto.save()
    }

    private static func eliminarPago(_ visita: Visita, en contexto: ModelContext) {
        if let pago = visita.pago {
            visita.pago = nil
            contexto.delete(pago)
        }
    }

    /// El descarte solo afecta a esta comida. El silencio permanente requiere otra acción expresa.
    public static func descartar(_ visita: Visita, en contexto: ModelContext, silenciar: Bool = false,
                                 historial: HistorialEstancias = HistorialEstancias()) throws {
        guard visita.estado == .borrador else { return }
        let restaurante = visita.restaurante
        let id = restaurante.flatMap { HistorialEstancias.idLugar(de: $0) }
        let detalle = visita.detalleCaptura
        let fecha = detalle.recepcion ?? detalle.salida ?? visita.fecha
        var claves = Set(detalle.lugares.map(\.id))
        if let id { claves.insert(id) }
        if let nombre = restaurante?.nombre { claves.insert(LimpiadorComercio.limpiar(nombre)) }
        if let nombre = detalle.comercio { claves.insert(nombre) }
        eliminarPago(visita, en: contexto)
        visita.restaurante = nil
        contexto.delete(visita)
        if let restaurante {
            borrarSiHuerfano(restaurante, en: contexto, ignorando: visita)
        }
        try contexto.save()
        historial.descartar(claves, fecha: fecha)
        if silenciar, let id { historial.silenciar(id) }
    }

    // MARK: Ayudas

    static func aprender(_ comercioLimpio: String, restaurante: Restaurante, en contexto: ModelContext) {
        guard ClasificadorComercio.tieneNombreDistintivo(comercioLimpio) else { return }
        let descriptor = FetchDescriptor<AliasComercio>(predicate: #Predicate { $0.comercioLimpio == comercioLimpio })
        let existentes = (try? contexto.fetch(descriptor)) ?? []
        if let mismo = existentes.first(where: { $0.restaurante === restaurante }) {
            mismo.vecesConfirmado += 1
        } else {
            // Una misma razón social puede servir a varias sucursales.
            let alias = AliasComercio(comercioLimpio: comercioLimpio, restaurante: restaurante)
            contexto.insert(alias)
            alias.restaurante = restaurante
        }
    }

    /// Un restaurante creado solo para proponerlo y que se ha quedado sin visitas ni listas sobra.
    static func borrarSiHuerfano(_ restaurante: Restaurante, en contexto: ModelContext, ignorando: Visita? = nil) {
        let visitas = (restaurante.visitas ?? []).filter { $0 !== ignorando }
        guard visitas.isEmpty, (restaurante.listas ?? []).isEmpty else { return }
        contexto.delete(restaurante)
    }
}
