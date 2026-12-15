import Foundation
import SwiftData
import Testing
import Captura
import Modelos
import RicoCore

// MARK: Dobles

@MainActor
final class BuscadorCercanoFalso: BuscadorLugaresCercanos {
    var lugares: [LugarEncontrado] = []
    private(set) var consultas: [String] = []

    func buscar(_ texto: String, cerca: Coordenada, radioMetros: Double) async throws -> [LugarEncontrado] {
        consultas.append(texto)
        return lugares
    }
}

@MainActor
struct UbicacionFija: ProveedorUbicacion {
    var coordenada: Coordenada?

    func ubicacionActual() async -> Coordenada? { coordenada }
}

@MainActor
final class NotificadorFalso: Notificador {
    struct Aviso: Equatable {
        var visitaID: UUID
        var sitio: String?
    }

    private(set) var avisos: [Aviso] = []
    private(set) var cancelados: [UUID] = []

    func programarValoracion(visitaID: UUID, sitio: String?, importe: Importe?, retraso: TimeInterval) async {
        avisos.append(Aviso(visitaID: visitaID, sitio: sitio))
    }

    func cancelar(visitaID: UUID) {
        cancelados.append(visitaID)
    }
}

// MARK: Pruebas

@MainActor
@Suite("Captura de pagos")
struct CapturaTests {
    let contenedor: ModelContainer
    let contexto: ModelContext
    let buscador = BuscadorCercanoFalso()
    let notificador = NotificadorFalso()
    let historial = HistorialEstancias(preferencias: UserDefaults(suiteName: "rico.tests.\(UUID().uuidString)")!)
    let ahora = Date(timeIntervalSince1970: 1_790_000_000)
    let vigo = Coordenada(latitud: 42.2406, longitud: -8.7207)

    init() throws {
        contenedor = try ContenedorRico.crear(enMemoria: true)
        contexto = contenedor.mainContext
    }

    private func procesador(ubicacion: Coordenada? = nil, ahora: Date? = nil) -> ProcesadorPagos {
        let momento = ahora ?? self.ahora
        return ProcesadorPagos(
            contexto: contexto,
            buscador: buscador,
            ubicacion: UbicacionFija(coordenada: ubicacion),
            notificador: notificador,
            ahora: { momento }, historial: historial
        )
    }

    private func visita(_ id: UUID?) throws -> Visita {
        let id = try #require(id)
        let descriptor = FetchDescriptor<Visita>(predicate: #Predicate { $0.id == id })
        return try #require(try contexto.fetch(descriptor).first)
    }

    @Test func aliasConocidoAsignaDirecto() async throws {
        let restaurante = Restaurante(nombre: "Casa Pepe")
        restaurante.latitud = vigo.latitud
        restaurante.longitud = vigo.longitud
        contexto.insert(restaurante)
        let alias = AliasComercio(comercioLimpio: LimpiadorComercio.limpiar("REST CASA PEPE SL"), restaurante: restaurante)
        contexto.insert(alias)
        try contexto.save()

        let resultado = await procesador(ubicacion: vigo).procesar(comercio: "REST CASA PEPE SL", importe: "48,00 €", tarjeta: "Visa")

        guard case .asignado = resultado else {
            Issue.record("Esperaba asignado y llegó \(resultado)")
            return
        }
        let borrador = try visita(resultado.visita)
        #expect(borrador.restaurante === restaurante)
        #expect(borrador.estado == .borrador)
        #expect(borrador.origen == .pago)
        #expect(borrador.importeCentimos == 4800)
        #expect(borrador.pago?.estado == .asignado)
        #expect(borrador.pago?.tarjeta == nil)
        #expect(borrador.pago?.comercioBruto == "casa pepe")
        #expect(notificador.avisos == [.init(visitaID: borrador.id, sitio: "Casa Pepe")])
    }

    @Test func comercioQueNoEsRestauracionSeDescarta() async throws {
        let resultado = await procesador().procesar(comercio: "MERCADONA VIGO", importe: "63,20 €")

        #expect(resultado == .descartado)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
        let pagos = try contexto.fetch(FetchDescriptor<PagoCapturado>())
        #expect(pagos.isEmpty)
        #expect(notificador.avisos.isEmpty)
    }

    @Test func mismoPagoDosVecesEsDuplicado() async throws {
        let primero = await procesador().procesar(comercio: "SUMUP *CAFE ALAMEDA", importe: "12,50 €")
        let segundo = await procesador(ahora: ahora.addingTimeInterval(90)).procesar(comercio: "SUMUP *CAFE ALAMEDA", importe: "12,50 €")

        #expect(primero.visita != nil)
        #expect(segundo == .duplicado)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 1)
        #expect(notificador.avisos.isEmpty)
        #expect(try contexto.fetchCount(FetchDescriptor<PagoCapturado>()) == 1)
    }

    @Test func sinCandidatosQuedaPendienteEnLaBandeja() async throws {
        let resultado = await procesador().procesar(comercio: "RESTAURANTE 0042 LA TRASTIENDA", importe: "35,00 €")

        guard case .pendiente = resultado else {
            Issue.record("Esperaba pendiente y llegó \(resultado)")
            return
        }
        let borrador = try visita(resultado.visita)
        #expect(borrador.restaurante == nil)
        #expect(borrador.pago?.estado == .pendiente)
        #expect(try AccionesBandeja.pendientes(en: contexto).map(\.id) == [borrador.id])
        // Sin ubicación no se busca en el mapa ni se adivina el sitio en el aviso.
        #expect(buscador.consultas.isEmpty)
        #expect(notificador.avisos.isEmpty)
    }

    @Test(arguments: [
        ("48,00 €", 4800),
        ("1.234,56 €", 123_456),
        ("€12.5", 1250),
        ("48,00 EUR", 4800),
        ("4,90 €", 490)
    ])
    func importeEnTextoEspanol(texto: String, centimos: Int) {
        #expect(ProcesadorPagos.leerImporte(texto)?.centimos == centimos)
        #expect(ProcesadorPagos.leerImporte(texto)?.divisa == "EUR")
    }

    @Test func sinEvidenciaNoGuardaNada() async throws {
        let resultado = await procesador().procesar(comercio: "Casa Pepe", importe: "gratis")
        #expect(resultado == .ignorado)
        #expect(try contexto.fetchCount(FetchDescriptor<PagoCapturado>()) == 0)
    }

    @Test func importePequenoEsValido() async throws {
        let resultado = await procesador().procesar(comercio: "Bar Manolo", importe: "1,80 €")
        #expect(try visita(resultado.visita).importeCentimos == 180)
    }

    @Test func restauranteCercanoEnElMapaSeAsigna() async throws {
        buscador.lugares = [
            LugarEncontrado(mapItemID: "I-GRELO", nombre: "Taberna O Grelo", ciudad: "Vigo", latitud: vigo.latitud, longitud: vigo.longitud)
        ]

        let resultado = await procesador(ubicacion: vigo).procesar(comercio: "TABERNA O GRELO S.L.", importe: "52,00 €")

        guard case .asignado = resultado else {
            Issue.record("Esperaba asignado y llegó \(resultado)")
            return
        }
        let borrador = try visita(resultado.visita)
        #expect(borrador.restaurante?.mapItemID == "I-GRELO")
        #expect(borrador.pago?.latitud == nil)
        #expect(buscador.consultas == ["taberna grelo"])
    }

    @Test func restauranteDelDiarioSeCompruebaFrenteAOtrasSedes() async throws {
        let restaurante = Restaurante(nombre: "Taberna O Grelo")
        restaurante.latitud = vigo.latitud
        restaurante.longitud = vigo.longitud
        contexto.insert(restaurante)
        try contexto.save()

        let resultado = await procesador(ubicacion: vigo).procesar(comercio: "TABERNA O GRELO", importe: "30,00 €")

        guard case .asignado = resultado else {
            Issue.record("Esperaba asignado y llegó \(resultado)")
            return
        }
        #expect(try visita(resultado.visita).restaurante === restaurante)
        #expect(!buscador.consultas.isEmpty)
    }

    @Test func elegirSitioAprendeElNombreParaLaProxima() async throws {
        let primero = await procesador().procesar(comercio: "ZTL*RESTAURANTE LA TRASTIENDA", importe: "35,00 €")
        let borrador = try visita(primero.visita)
        let lugar = LugarEncontrado(mapItemID: "I-TRAS", nombre: "La Trastienda del Cuatro", ciudad: "Vigo", latitud: vigo.latitud, longitud: vigo.longitud)

        let restaurante = try AccionesBandeja.asignar(borrador, lugar: lugar, en: contexto)
        #expect(borrador.pago?.estado == .asignado)

        borrador.estado = .valorada
        try AccionesBandeja.confirmar(borrador, en: contexto)
        #expect(borrador.pago == nil)
        let segundo = await procesador(ubicacion: vigo, ahora: ahora.addingTimeInterval(86_400)).procesar(comercio: "ZTL*RESTAURANTE LA TRASTIENDA", importe: "20,00 €")
        guard case .asignado = segundo else {
            Issue.record("Esperaba asignado y llegó \(segundo)")
            return
        }
        #expect(try visita(segundo.visita).restaurante === restaurante)
    }

    @Test func noEraUnRestauranteBorraElBorrador() async throws {
        let resultado = await procesador().procesar(comercio: "RTE LA TRASTIENDA", importe: "35,00 €")
        let borrador = try visita(resultado.visita)

        try AccionesBandeja.descartar(borrador, en: contexto, historial: historial)

        #expect(try AccionesBandeja.pendientes(en: contexto).isEmpty)
        let pagos = try contexto.fetch(FetchDescriptor<PagoCapturado>())
        #expect(pagos.isEmpty)
    }

    @Test func enlaceDeVisita() throws {
        let id = UUID()
        #expect(EnlaceVisita.visita(de: EnlaceVisita.url(id)) == id)
        #expect(EnlaceVisita.visita(de: try #require(URL(string: "rico://auth/confirmar"))) == nil)
    }

    @Test func sinCupoDeCapturas() async throws {
        for (hora, comercio) in ["RTE LA TRASTIENDA", "REST CASA PEPE", "TABERNA O GRELO"].enumerated() {
            let resultado = await procesador(ahora: ahora.addingTimeInterval(Double(hora) * 3600))
                .procesar(comercio: comercio, importe: "20,00 €")
            #expect(resultado.visita != nil)
        }
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 3)
    }

    @Test func caducaSoloLaPistaNuevaSinResolver() async throws {
        let manual = Visita(fecha: ahora, origen: .manual)
        let anterior = Visita(fecha: ahora, origen: .pago)
        contexto.insert(manual)
        contexto.insert(anterior)
        try contexto.save()
        await procesador().procesar(comercio: "RTE CASA PEPE", importe: "19 EUR")
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 3)
        try AccionesBandeja.purgarPistasCaducadas(en: contexto, ahora: ahora.addingTimeInterval(86401))
        let visitas = try contexto.fetch(FetchDescriptor<Visita>())
        #expect(Set(visitas.map(\.id)) == [manual.id, anterior.id])
        #expect(try contexto.fetchCount(FetchDescriptor<PagoCapturado>()) == 0)
    }

    @Test(arguments: ["-23,40 €", "EUR 1,2.34", "23,40", "23,40 XYZ", "$30", "1.234 EUR", "4..99 €"])
    func sinInventarDivisasNiConvertirAbonos(texto: String) {
        #expect(ProcesadorPagos.leerImporte(texto) == nil)
    }

    @Test func falloImporteNoImpideProponerUnRestaurante() async throws {
        let resultado = await procesador().procesar(comercio: "Café Alameda", importe: "20,00")
        let borrador = try visita(resultado.visita)
        #expect(borrador.importe == nil)
        #expect(borrador.pago == nil)
        #expect(notificador.avisos.isEmpty)
    }

    @Test func sinComercioNiSedeFiableNoSeGuardaLaCompra() async throws {
        for nombre in [nil, "SUMUP", "MODA PÉREZ", "Cosa desconocida"] {
            let resultado = await procesador().procesar(comercio: nombre, importe: "19 EUR")
            #expect(resultado.visita == nil)
        }
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
        #expect(try contexto.fetchCount(FetchDescriptor<PagoCapturado>()) == 0)
    }

    @Test func dosSucursalesNoInterrumpenYSeConservanTresAlternativas() async throws {
        for i in 1...4 {
            buscador.lugares.append(LugarEncontrado(mapItemID: "sede-\(i)", nombre: "Taberna O Grelo",
                direccion: "Rúa \(i)", latitud: vigo.latitud + Double(i) * 0.00001, longitud: vigo.longitud))
        }
        let resultado = await procesador(ubicacion: vigo).procesar(comercio: "Taberna O Grelo", importe: "19 €")
        let borrador = try visita(resultado.visita)
        #expect(borrador.restaurante == nil)
        #expect(AccionesBandeja.propuestas(borrador).compactMap(\.direccion) == ["Rúa 1", "Rúa 2", "Rúa 3"])
        #expect(notificador.avisos.isEmpty)
    }

    @Test func posicionCaducadaOInvalidaNoGuiaLaBusqueda() async {
        var caducada = vigo
        caducada.fecha = ahora.addingTimeInterval(-600)
        var imprecisa = vigo
        imprecisa.precisionMetros = 300
        for posicion in [caducada, imprecisa, Coordenada(latitud: 170, longitud: 0)] {
            await procesador(ubicacion: posicion).procesar(comercio: "RTE CASA PEPE", importe: nil)
        }
        #expect(buscador.consultas.isEmpty)
        #expect(notificador.avisos.isEmpty)
    }

    @Test func cierraSesionDuranteBusqueda() async throws {
        let captura = ProcesadorPagos(contexto: contexto, buscador: buscador,
            ubicacion: UbicacionFija(coordenada: vigo), sigueActivo: { [buscador] in buscador.consultas.isEmpty })
        let resultado = await captura.procesar(comercio: "RTE CASA PEPE", importe: "23 €")
        #expect(resultado == .ignorado)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
    }
}

// MARK: Estancias

@MainActor
final class BuscadorPuntosFalso: BuscadorPuntosCercanos {
    var lugares: [LugarEncontrado] = []
    private(set) var busquedas = 0

    func buscar(cerca: Coordenada, radioMetros: Double) async throws -> [LugarEncontrado] {
        busquedas += 1
        return lugares
    }
}

@MainActor
final class NotificadorEstanciasFalso: Notificador {
    private(set) var preguntas: [String] = []

    func programarValoracion(visitaID: UUID, sitio: String?, importe: Importe?, retraso: TimeInterval) async {}
    func cancelar(visitaID: UUID) {}
    func programarEstancia(visitaID: UUID, sitio: String, desde: Date, hasta: Date) async {
        preguntas.append(sitio)
    }
}

@MainActor
@Suite("Detección por ubicación")
struct EstanciasTests {
    static let madrid: Calendar = {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendario
    }()

    let contenedor: ModelContainer
    let contexto: ModelContext
    let buscador = BuscadorPuntosFalso()
    let notificador = NotificadorEstanciasFalso()
    /// Cada prueba con sus propias preferencias: lo que recuerda una no afecta a otra.
    let historial = HistorialEstancias(preferencias: UserDefaults(suiteName: "rico.pruebas.\(UUID().uuidString)")!)
    // Sábado 24 de octubre de 2026 a las 14:10, hora de comer.
    let llegada = Self.madrid.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 14, minute: 10))!
    let vigo = Coordenada(latitud: 42.2406, longitud: -8.7207)
    let taberna = LugarEncontrado(mapItemID: "I-GRELO", nombre: "Taberna O Grelo", ciudad: "Vigo", latitud: 42.2406, longitud: -8.7207, categoria: FiltroSitios.Categoria.restaurante)

    init() throws {
        contenedor = try ContenedorRico.crear(enMemoria: true)
        contexto = contenedor.mainContext
    }

    private func estancia(minutos: Double, desde: Date? = nil) -> Estancia {
        let inicio = desde ?? llegada
        return Estancia(
            latitud: vigo.latitud,
            longitud: vigo.longitud,
            llegada: inicio,
            salida: inicio.addingTimeInterval(minutos * 60),
            precisionMetros: 20
        )
    }

    private var procesador: ProcesadorEstancias {
        ProcesadorEstancias(
            contexto: contexto,
            buscador: buscador,
            notificador: notificador,
            evaluador: EvaluadorEstancia(calendario: Self.madrid),
            historial: historial
        )
    }

    @Test func comidaLargaEnUnRestauranteCreaUnBorrador() async throws {
        buscador.lugares = [taberna]

        let id = try #require(await procesador.procesar(estancia(minutos: 75)))

        let visitas = try contexto.fetch(FetchDescriptor<Visita>())
        #expect(visitas.map(\.id) == [id])
        #expect(visitas.first?.origen == .ubicacion)
        #expect(visitas.first?.estado == .borrador)
        #expect(visitas.first?.restaurante?.mapItemID == "I-GRELO")
        #expect(notificador.preguntas == ["Taberna O Grelo"])
    }

    @Test func estanciaCortaNoBuscaNada() async {
        #expect(await procesador.procesar(estancia(minutos: 15)) == nil)
        #expect(buscador.busquedas == 0)
    }

    @Test func supermercadoNoCuenta() async throws {
        buscador.lugares = [
            LugarEncontrado(mapItemID: "I-GADIS", nombre: "Gadis Supermercado", ciudad: "Vigo", latitud: vigo.latitud, longitud: vigo.longitud, categoria: FiltroSitios.Categoria.restaurante)
        ]

        #expect(await procesador.procesar(estancia(minutos: 60)) == nil)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
        #expect(notificador.preguntas.isEmpty)
    }

    @Test func comidaYaApuntadaNoPregunta() async throws {
        buscador.lugares = [taberna]
        let apuntada = Visita(fecha: llegada.addingTimeInterval(20 * 60), origen: .manual)
        apuntada.restaurante = try contexto.restaurante(para: taberna)
        contexto.insert(apuntada)
        try contexto.save()

        #expect(await procesador.procesar(estancia(minutos: 90)) == nil)
        #expect(notificador.preguntas.isEmpty)
    }

    @Test func fueraDeHoraNoBuscaNada() async {
        buscador.lugares = [taberna]
        let tarde = Self.madrid.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 17, minute: 30))!
        #expect(await procesador.procesar(estancia(minutos: 70, desde: tarde)) == nil)
        #expect(buscador.busquedas == 0)
    }

    @Test func trasDormirAhiNoPreguntaPorElBarDeAbajo() async throws {
        buscador.lugares = [taberna]
        // Noche del viernes al sábado en ese mismo sitio (el hotel).
        let noche = Self.madrid.date(from: DateComponents(year: 2026, month: 10, day: 23, hour: 23, minute: 40))!
        #expect(await procesador.procesar(estancia(minutos: 9 * 60, desde: noche)) == nil)
        #expect(historial.noches(ahora: llegada).count == 1)

        // Al mediodía, un rato en el hotel: no es comer en el bar de abajo.
        #expect(await procesador.procesar(estancia(minutos: 75)) == nil)
        #expect(notificador.preguntas.isEmpty)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
    }

    @Test func descartarSilenciaElSitio() async throws {
        buscador.lugares = [taberna]
        let id = try #require(await procesador.procesar(estancia(minutos: 75)))
        let visita = try #require(try contexto.fetch(FetchDescriptor<Visita>(predicate: #Predicate { $0.id == id })).first)

        try AccionesBandeja.descartar(visita, en: contexto, silenciar: true, historial: historial)
        #expect(historial.silenciados == ["I-GRELO"])

        // Al día siguiente, otra comida en el mismo sitio: ya no se pregunta.
        let manana = llegada.addingTimeInterval(24 * 3600)
        #expect(await procesador.procesar(estancia(minutos: 75, desde: manana)) == nil)
        #expect(notificador.preguntas == ["Taberna O Grelo"])
    }

    private func recibirPago() async -> ResultadoCaptura {
        let fecha = llegada.addingTimeInterval(70 * 60)
        return await ProcesadorPagos(contexto: contexto, notificador: notificador, ahora: { fecha }, historial: historial)
            .procesar(comercio: "Taberna O Grelo", importe: "40 €")
    }

    @Test(arguments: [true, false])
    func dosSenalesUnaVisita(unPagoPrimero: Bool) async throws {
        buscador.lugares = [taberna]
        let primero: UUID?
        let segundo: UUID?
        if unPagoPrimero {
            primero = await recibirPago().visita
            segundo = await procesador.procesar(estancia(minutos: 75))
        } else {
            primero = await procesador.procesar(estancia(minutos: 75))
            segundo = await recibirPago().visita
        }
        #expect(primero != nil && primero == segundo)
        let visitas = try contexto.fetch(FetchDescriptor<Visita>())
        #expect(visitas.count == 1)
        #expect(visitas.first?.restaurante?.nombre == taberna.nombre)
        #expect(visitas.first?.importeCentimos == 4000)
        #expect(notificador.preguntas == [taberna.nombre])
    }

    @Test func descarteDeHoyBloqueaLaSegundaSenalPeroNoSilenciaElSitio() async throws {
        buscador.lugares = [taberna]
        _ = await procesador.procesar(estancia(minutos: 75))
        let visita = try #require(try contexto.fetch(FetchDescriptor<Visita>()).first)
        try AccionesBandeja.descartar(visita, en: contexto, historial: historial)
        #expect(historial.silenciados.isEmpty)
        #expect(await recibirPago() == .ignorado)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
        let manana = llegada.addingTimeInterval(86400)
        #expect(await procesador.procesar(estancia(minutos: 75, desde: manana)) != nil)
    }

    @Test func pagoDescartadoNoReapareceConUnaEstanciaTardia() async throws {
        buscador.lugares = [taberna]
        _ = await recibirPago()
        let visita = try #require(try contexto.fetch(FetchDescriptor<Visita>()).first)
        try AccionesBandeja.descartar(visita, en: contexto, historial: historial)
        #expect(await procesador.procesar(estancia(minutos: 75)) == nil)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 0)
        #expect(try contexto.fetchCount(FetchDescriptor<PagoCapturado>()) == 0)
    }

    @Test func unaVisitaValoradaConservaSuImporte() async throws {
        let visita = Visita(fecha: llegada, origen: .manual)
        visita.restaurante = try contexto.restaurante(para: taberna)
        visita.estado = .valorada
        visita.importe = Importe(centimos: 2050)
        contexto.insert(visita)
        try contexto.save()
        #expect(await recibirPago() == .ignorado)
        #expect(visita.importeCentimos == 2050)
        #expect(try contexto.fetchCount(FetchDescriptor<Visita>()) == 1)
    }

    @Test func losPerfilesNoCompartenHistorial() {
        let preferencias = UserDefaults(suiteName: "rico.tests.\(UUID().uuidString)")!
        let a = HistorialEstancias(preferencias: preferencias, perfil: "a")
        let b = HistorialEstancias(preferencias: preferencias, perfil: "b")
        a.silenciar("I-GRELO")
        a.anotarNoche(LugarDormido(latitud: vigo.latitud, longitud: vigo.longitud, fecha: llegada))
        #expect(b.silenciados.isEmpty)
        #expect(b.noches(ahora: llegada).isEmpty)
        a.borrar()
        #expect(a.silenciados.isEmpty)
        #expect(a.noches(ahora: llegada).isEmpty)
    }
}
