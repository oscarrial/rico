import Foundation
import SwiftData
import Modelos
import RicoCore

@MainActor
public protocol BuscadorPuntosCercanos {
    func buscar(cerca: Coordenada, radioMetros: Double) async throws -> [LugarEncontrado]
}

@MainActor
public final class ProcesadorEstancias {
    private let contexto: ModelContext
    private let buscador: any BuscadorPuntosCercanos
    private let notificador: (any Notificador)?
    private let evaluador: EvaluadorEstancia
    private let historial: HistorialEstancias
    private let sigueActivo: @MainActor () -> Bool

    public init(
        contexto: ModelContext,
        buscador: any BuscadorPuntosCercanos,
        notificador: (any Notificador)? = nil,
        evaluador: EvaluadorEstancia = EvaluadorEstancia(),
        historial: HistorialEstancias = HistorialEstancias(),
        sigueActivo: @escaping @MainActor () -> Bool = { true }
    ) {
        self.contexto = contexto
        self.buscador = buscador
        self.notificador = notificador
        self.evaluador = evaluador
        self.historial = historial
        self.sigueActivo = sigueActivo
    }

    /// Solo una estancia completa y plausible merece una consulta a MapKit.
    @discardableResult
    public func procesar(_ estancia: Estancia, silenciados: Set<String> = []) async -> UUID? {
        guard sigueActivo(), !Task.isCancelled, estancia.salida != .distantFuture,
              (-90...90).contains(estancia.latitud), (-180...180).contains(estancia.longitud),
              (0...evaluador.precisionMaxima).contains(estancia.precisionMetros) else { return nil }
        if evaluador.esNoche(estancia) {
            historial.anotarNoche(LugarDormido(latitud: estancia.latitud, longitud: estancia.longitud, fecha: estancia.salida))
            return nil
        }
        let noches = historial.noches(ahora: estancia.salida)
        guard evaluador.decidir(estancia, candidatos: [], noches: noches) == .ignorar(.sinCandidatos) else { return nil }

        let centro = Coordenada(latitud: estancia.latitud, longitud: estancia.longitud)
        guard let encontrados = try? await buscador.buscar(cerca: centro, radioMetros: evaluador.radioMetros * 2),
              sigueActivo(), !Task.isCancelled else { return nil }
        do {
            try AccionesBandeja.purgarPistasCaducadas(en: contexto, ahora: estancia.salida)

            let excluidos = silenciados.union(historial.silenciados)
            let unicos = Dictionary(encontrados.map { ($0.id, $0) }, uniquingKeysWith: { primero, _ in primero })
            let candidatos = unicos.values.map {
                CandidatoEstancia(id: $0.id, nombre: $0.nombre, categoria: $0.categoria, latitud: $0.latitud, longitud: $0.longitud)
            }
            let decision = evaluador.decidir(estancia, candidatos: candidatos, silenciados: excluidos, noches: noches)
            let opciones: [LugarEncontrado]
            switch decision {
            case let .preguntar(id, _):
                guard let lugar = unicos[id] else { return nil }
                opciones = [lugar]
            case .ignorar(.ambigua):
                opciones = evaluador.cercanos(estancia, candidatos: candidatos, silenciados: excluidos)
                    .prefix(3).compactMap { unicos[$0.0.id] }
            default:
                return nil
            }
            return try await unir(estancia, opciones: opciones)
        } catch {
            if sigueActivo() { contexto.rollback() }
            Registro.captura.notice("No se pudo resolver una estancia")
            return nil
        }
    }

    private func unir(_ estancia: Estancia, opciones: [LugarEncontrado]) async throws -> UUID? {
        guard !opciones.isEmpty else { return nil }
        let desde = estancia.llegada.addingTimeInterval(-15 * 60)
        let hasta = estancia.salida.addingTimeInterval(15 * 60)
        let claves = Set(opciones.flatMap { [$0.id, LimpiadorComercio.limpiar($0.nombre)] })
        if historial.yaDescartado(claves, desde: desde, hasta: hasta) { return nil }
        let visitas = try contexto.fetch(FetchDescriptor<Visita>(predicate: #Predicate {
            $0.fecha >= desde && $0.fecha <= hasta
        }))
        let compatibles = visitas.filter { visita in
            if let sitio = visita.restaurante?.lugarCaptura {
                return opciones.contains { $0.coincide(con: sitio) }
            }
            let detalle = visita.detalleCaptura
            if !detalle.lugares.isEmpty {
                return opciones.contains { opcion in detalle.lugares.contains { $0.coincide(con: opcion) } }
            }
            if let nombre = visita.restaurante?.nombre {
                return claves.contains(LimpiadorComercio.limpiar(nombre))
            }
            if let comercio = detalle.comercio {
                return opciones.contains { Emparejador.similitudTexto(comercio, LimpiadorComercio.limpiar($0.nombre)) >= 0.85 }
            }
            return false
        }
        // El precio nunca se copia sobre una visita manual ni se crea otro aviso
        // por una comida ya revisada o que ya tiene una sede asignada.
        guard compatibles.count <= 1 else { return nil }
        if let existente = compatibles.first {
            guard existente.estado == .borrador, existente.origen == .pago,
                  existente.restaurante == nil, !existente.detalleCaptura.elegido else { return nil }
        }
        let visita = compatibles.first ?? Visita(fecha: estancia.llegada, origen: .ubicacion)
        if compatibles.isEmpty { contexto.insert(visita) }
        var detalle = visita.detalleCaptura
        detalle.llegada = estancia.llegada
        detalle.salida = estancia.salida
        let comunes = opciones.filter { opcion in detalle.lugares.contains { $0.coincide(con: opcion) } }
        var posibles = comunes.isEmpty ? opciones : comunes
        if let comercio = detalle.comercio, posibles.count > 1 {
            let afines = posibles.filter {
                Emparejador.similitudTexto(comercio, LimpiadorComercio.limpiar($0.nombre)) >= 0.85
            }
            if !afines.isEmpty { posibles = afines }
        }
        let claro = posibles.count == 1 ? posibles.first : nil
        if let claro {
            visita.restaurante = try contexto.restaurante(para: claro)
            visita.pago?.estado = .asignado
            detalle.lugares = []
        } else {
            detalle.lugares = posibles
            visita.pago?.estado = .propuesto
        }
        let avisar = claro != nil && !detalle.avisoSolicitado
        if avisar { detalle.avisoSolicitado = true }
        visita.detalleCaptura = detalle
        try contexto.save()
        let id = visita.id
        if avisar, let claro, sigueActivo() {
            await notificador?.programarEstancia(visitaID: id, sitio: claro.nombre, desde: estancia.llegada, hasta: estancia.salida)
            if !sigueActivo() { notificador?.cancelar(visitaID: id) }
        }
        return id
    }
}
