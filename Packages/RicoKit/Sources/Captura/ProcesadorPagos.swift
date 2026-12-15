import Foundation
import SwiftData
import Modelos
import RicoCore

public enum ResultadoCaptura: Sendable, Equatable {
    case asignado(visita: UUID)
    case propuesto(visita: UUID)
    case pendiente(visita: UUID)
    case descartado
    case duplicado
    case ignorado
    case fallido

    public var visita: UUID? {
        switch self {
        case let .asignado(id), let .propuesto(id), let .pendiente(id): id
        case .descartado, .duplicado, .ignorado, .fallido: nil
        }
    }
}

/// Las dos rutas vuelven a consultar SwiftData tras la última suspensión. La decisión
/// y el guardado se ejecutan juntos en el actor principal, sin esperas intermedias.
@MainActor
public final class ProcesadorPagos {
    private let contexto: ModelContext
    private let buscador: (any BuscadorLugaresCercanos)?
    private let ubicacion: (any ProveedorUbicacion)?
    private let notificador: (any Notificador)?
    private let filtro: FiltroPagos
    private let emparejador: Emparejador
    private let ahora: () -> Date
    private let historial: HistorialEstancias
    private let sigueActivo: @MainActor () -> Bool

    public var retrasoAviso: TimeInterval = 3 * 60
    public var radioBusqueda: Double = 150

    public init(
        contexto: ModelContext,
        buscador: (any BuscadorLugaresCercanos)? = nil,
        ubicacion: (any ProveedorUbicacion)? = nil,
        notificador: (any Notificador)? = nil,
        filtro: FiltroPagos = FiltroPagos(),
        emparejador: Emparejador = Emparejador(),
        ahora: @escaping () -> Date = { .now },
        historial: HistorialEstancias = HistorialEstancias(),
        sigueActivo: @escaping @MainActor () -> Bool = { true }
    ) {
        self.contexto = contexto
        self.buscador = buscador
        self.ubicacion = ubicacion
        self.notificador = notificador
        self.filtro = filtro
        self.emparejador = emparejador
        self.ahora = ahora
        self.historial = historial
        self.sigueActivo = sigueActivo
    }

    @discardableResult
    public func procesar(comercio: String?, importe texto: String?, tarjeta: String? = nil) async -> ResultadoCaptura {
        guard sigueActivo(), let comercio, comercio.count <= 200 else { return .ignorado }
        let limpio = LimpiadorComercio.limpiar(comercio)
        guard !FiltroSitios.pareceTienda(comercio) else { return .descartado }
        guard ClasificadorComercio.tieneNombreDistintivo(limpio) else { return .ignorado }

        let fecha = ahora()
        let bruto = texto?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !bruto.contains("-"), !bruto.contains("−"), !bruto.contains("(") else { return .ignorado }
        let importe = Self.leerImporte(bruto)
        if let importe {
            let pago = PagoEntrante(comercio: limpio, importe: importe, fecha: fecha, tarjeta: tarjeta)
            guard importe.centimos > 0, filtro.evaluar(pago, recientes: []) == .aceptar else { return .ignorado }
        }

        let lectura = await ubicacion?.ubicacionActual()
        guard sigueActivo(), !Task.isCancelled else { return .ignorado }
        let posicion = lectura?.valida(en: ahora()) == true ? lectura : nil
        var encontrados: [LugarEncontrado] = []
        if let posicion, let buscador {
            encontrados = (try? await buscador.buscar(limpio, cerca: posicion, radioMetros: radioBusqueda)) ?? []
        }
        guard sigueActivo(), !Task.isCancelled else { return .ignorado }
        do {
            try AccionesBandeja.purgarPistasCaducadas(en: contexto, ahora: fecha)
            let coincidencia = try candidatos(limpio, posicion: posicion, mapa: encontrados)
            return try await guardar(limpio, importe: importe, fecha: fecha, posicion: posicion,
                                     opciones: coincidencia, gastronomico: ClasificadorComercio.pareceComida(comercio))
        } catch {
            contexto.rollback()
            Registro.captura.error("No se pudo guardar una sugerencia de pago")
            return .fallido
        }
    }

    private struct Opciones {
        var asignado: LugarEncontrado?
        var sugerencias: [LugarEncontrado] = []
        var conocido = false
    }

    private func candidatos(_ limpio: String, posicion: Coordenada?, mapa: [LugarEncontrado]) throws -> Opciones {
        var lugares: [String: LugarEncontrado] = [:]
        var candidatos: [CandidatoLugar] = []
        var alias: Set<String> = []
        var opciones = Opciones()
        let silenciados = historial.silenciados

        func incorporar(_ lugar: LugarEncontrado, aprendido: Bool, visitado: Bool) {
            guard lugares[lugar.id] == nil, !silenciados.contains(lugar.id),
                  FiltroSitios.esValido(nombre: lugar.nombre, categoria: lugar.categoria, permitidas: FiltroSitios.restauracion)
            else { return }
            let metros = posicion?.metros(hasta: lugar.latitud, lugar.longitud)
            if let metros, !(0...radioBusqueda).contains(metros) { return }
            let similitud = Emparejador.similitudTexto(limpio, LimpiadorComercio.limpiar(lugar.nombre))
            guard aprendido || similitud >= 0.75 else { return }
            if aprendido { alias.insert(lugar.id) }
            lugares[lugar.id] = lugar
            candidatos.append(CandidatoLugar(id: lugar.id, nombre: lugar.nombre, distanciaMetros: metros, visitadoAntes: visitado))
        }

        for restaurante in try contexto.fetch(FetchDescriptor<Restaurante>()) {
            let aprendido = restaurante.alias?.contains { $0.comercioLimpio == limpio } == true
            guard let lugar = restaurante.lugarCaptura else {
                if aprendido || LimpiadorComercio.limpiar(restaurante.nombre) == limpio { opciones.conocido = true }
                continue
            }
            incorporar(lugar, aprendido: aprendido, visitado: restaurante.visitas?.contains { $0.estado == .valorada } == true)
        }
        for lugar in mapa {
            incorporar(lugar, aprendido: false, visitado: false)
        }
        switch emparejador.decidir(comercio: limpio, candidatos: candidatos, alias: alias) {
        case let .asignado(id, _, _):
            opciones.asignado = lugares[id]
        case let .proponer(propuestas), let .bandeja(propuestas):
            opciones.sugerencias = propuestas.compactMap { lugares[$0.candidato.id] }
        case .noRestauracion:
            break
        }
        return opciones
    }

    private func guardar(_ limpio: String, importe: Importe?, fecha: Date, posicion: Coordenada?,
                         opciones: Opciones, gastronomico: Bool) async throws -> ResultadoCaptura {
        let desde = fecha.addingTimeInterval(-4 * 3600 - 15 * 60)
        let hasta = fecha.addingTimeInterval(15 * 60)
        let recientes = try contexto.fetch(FetchDescriptor<Visita>(predicate: #Predicate {
            $0.fecha >= desde && $0.fecha <= hasta
        }))
        var claves: Set<String> = [limpio]
        if let lugar = opciones.asignado { claves.insert(lugar.id) }
        if historial.yaDescartado(claves, desde: fecha.addingTimeInterval(-45 * 60), hasta: hasta) { return .ignorado }

        // El UUID y los datos editados de la visita previa mandan sobre la nueva señal.
        let compatibles = recientes.filter { visita in
            let detalle = visita.detalleCaptura
            let fin = detalle.salida ?? visita.fecha
            let margen: TimeInterval = detalle.salida == nil && visita.origen != .pago ? 4 * 3600 : 45 * 60
            guard fecha <= fin.addingTimeInterval(margen) else { return false }
            if let anterior = visita.restaurante?.lugarCaptura {
                if let claro = opciones.asignado { return anterior.coincide(con: claro) }
                if let posicion, posicion.metros(hasta: anterior.latitud, anterior.longitud) > radioBusqueda { return false }
            }
            if let claro = opciones.asignado, !detalle.lugares.isEmpty {
                return detalle.lugares.contains { $0.coincide(con: claro) }
            }
            if !detalle.lugares.isEmpty, !opciones.sugerencias.isEmpty {
                return opciones.sugerencias.contains { opcion in
                    detalle.lugares.contains { $0.coincide(con: opcion) }
                }
            }
            if detalle.comercio == limpio { return true }
            guard let restaurante = visita.restaurante else { return false }
            return LimpiadorComercio.limpiar(restaurante.nombre) == limpio
                || restaurante.alias?.contains { $0.comercioLimpio == limpio } == true
        }
        guard compatibles.count <= 1 else { return .ignorado }
        if let existente = compatibles.first {
            let detalle = existente.detalleCaptura
            if let anterior = detalle.recepcion, abs(fecha.timeIntervalSince(anterior)) < filtro.ventanaDuplicado,
               existente.importe == importe { return .duplicado }
            guard existente.estado == .borrador, existente.origen != .manual, !detalle.elegido,
                  existente.importe == nil, existente.pago == nil else { return .ignorado }
        } else if opciones.asignado == nil && opciones.sugerencias.isEmpty && !gastronomico && !opciones.conocido {
            // No convertir compras desconocidas en un historial. Una estancia posterior
            // sigue pudiendo iniciar una sugerencia de manera independiente.
            return .ignorado
        }

        let visita = compatibles.first ?? Visita(fecha: fecha, origen: .pago)
        if compatibles.isEmpty { contexto.insert(visita) }
        var detalle = visita.detalleCaptura
        detalle.comercio = limpio
        detalle.recepcion = fecha
        if let claro = opciones.asignado, visita.restaurante == nil {
            visita.restaurante = try contexto.restaurante(para: claro)
        }
        if visita.restaurante != nil { detalle.lugares = [] }
        else if !opciones.sugerencias.isEmpty {
            let comunes = opciones.sugerencias.filter { opcion in
                detalle.lugares.contains { $0.coincide(con: opcion) }
            }
            detalle.lugares = comunes.isEmpty ? opciones.sugerencias : comunes
        }
        visita.origen = .pago
        let estado: EstadoPago = visita.restaurante != nil ? .asignado : (detalle.lugares.isEmpty ? .pendiente : .propuesto)
        if let importe {
            let pago = PagoCapturado(comercioBruto: limpio, importe: importe, fecha: fecha)
            pago.estado = estado
            contexto.insert(pago)
            visita.pago = pago
            visita.importe = importe
        }
        let avisar = estado == .asignado && !detalle.avisoSolicitado
        if avisar { detalle.avisoSolicitado = true }
        visita.detalleCaptura = detalle
        try contexto.save()
        let id = visita.id
        if avisar, sigueActivo() {
            await notificador?.programarValoracion(visitaID: id, sitio: visita.restaurante?.nombre,
                                                   importe: importe, retraso: retrasoAviso)
            if !sigueActivo() { notificador?.cancelar(visitaID: id) }
        }
        switch estado {
        case .asignado: return .asignado(visita: id)
        case .propuesto: return .propuesto(visita: id)
        default: return .pendiente(visita: id)
        }
    }

    /// Solo símbolos inequívocos o códigos explícitos. «$» sin contexto no significa USD.
    public static func leerImporte(_ texto: String) -> Importe? {
        guard texto.count <= 40 else { return nil }
        var valor = texto.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let monedas = ["€": "EUR", "EUR": "EUR", "USD": "USD", "US$": "USD", "GBP": "GBP", "£": "GBP"]
        guard let (marca, divisa) = monedas.first(where: { valor.hasPrefix($0.key) || valor.hasSuffix($0.key) }) else { return nil }
        if valor.hasPrefix(marca) { valor.removeFirst(marca.count) }
        else { valor.removeLast(marca.count) }
        valor = valor.trimmingCharacters(in: .whitespacesAndNewlines)
        let formato = #"^(?:[0-9]{1,9}(?:[.,][0-9]{1,2})?|[0-9]{1,3}(?:\.[0-9]{3}){1,2},[0-9]{1,2}|[0-9]{1,3}(?:,[0-9]{3}){1,2}\.[0-9]{1,2}|[0-9]{1,3}(?:\s[0-9]{3}){1,2}(?:[.,][0-9]{1,2})?)$"#
        guard valor.range(of: formato, options: .regularExpression) != nil else { return nil }
        return Importe(texto: valor, divisa: divisa)
    }
}

extension Restaurante {
    var lugarCaptura: LugarEncontrado? {
        guard let latitud, let longitud else { return nil }
        return LugarEncontrado(mapItemID: mapItemID, nombre: nombre, direccion: direccion,
                               ciudad: ciudad, pais: pais, latitud: latitud, longitud: longitud)
    }
}

extension LugarEncontrado {
    func coincide(con otro: LugarEncontrado) -> Bool {
        if let mapItemID, let otroID = otro.mapItemID { return mapItemID == otroID }
        return LimpiadorComercio.limpiar(nombre) == LimpiadorComercio.limpiar(otro.nombre)
            && DistanciaGeo.metros(latitud, longitud, otro.latitud, otro.longitud) < 30
    }
}

extension String {
    var nilSiVacio: String? {
        let recortado = trimmingCharacters(in: .whitespacesAndNewlines)
        return recortado.isEmpty ? nil : recortado
    }
}
