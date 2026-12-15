import AppIntents
import Foundation
import Captura
import Modelos
import RicoCore

/// Acción de Atajos «Registrar pago». Se usa en la automatización «Transacción» de Wallet:
/// recibe comercio e importe, y deja la visita lista para valorar.
/// Va en el target de la app porque los metadatos de App Intents se leen del binario de la app.
struct RegistrarPagoIntent: AppIntent {
    static var title: LocalizedStringResource { "Registrar pago" }
    static var description: IntentDescription {
        IntentDescription("Guarda un pago con tarjeta en Rico para que valores el restaurante después.")
    }
    /// Corre en segundo plano: pagar no debe abrir la app.
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Comercio", description: "Nombre del comercio tal como sale en el pago.")
    var comercio: String?

    /// Texto porque Atajos pasa el importe como «48,00 €».
    @Parameter(title: "Importe", description: "Importe del pago, por ejemplo «48,00 €».")
    var importe: String?

    @Parameter(title: "Tarjeta", description: "Campo antiguo. Déjalo vacío.")
    var tarjeta: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Registrar pago en \(\.$comercio) de \(\.$importe)") {
            \.$tarjeta
        }
    }

    init() {}

    init(comercio: String, importe: String, tarjeta: String? = nil) {
        self.comercio = comercio
        self.importe = importe
        self.tarjeta = tarjeta
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let perfil = AlmacenApp.perfilCaptura else { return .result() }
        let contenedor = AlmacenApp.contenedor(usuario: UUID(uuidString: perfil))
        let procesador = ProcesadorPagos(
            contexto: contenedor.mainContext,
            buscador: BuscadorCercanoMapKit(),
            ubicacion: UbicacionCoreLocation(),
            notificador: NotificadorLocal(),
            historial: HistorialEstancias(perfil: perfil),
            sigueActivo: { AlmacenApp.perfilCaptura == perfil }
        )
        // Conservar la firma de las automatizaciones anteriores sin recoger la tarjeta.
        let resultado = await procesador.procesar(comercio: comercio, importe: importe)
        if AlmacenApp.perfilCaptura == perfil {
            DiagnosticoAtajo.anotar(resultado)
        }
        return .result()
    }
}

/// Diagnóstico independiente. No crea una visita ni modifica el estado de pago real.
struct ProbarRicoIntent: AppIntent {
    static var title: LocalizedStringResource { "Probar conexión con Rico" }
    static var openAppWhenRun: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        if AlmacenApp.perfilCaptura != nil { DiagnosticoAtajo.anotarPrueba() }
        return .result()
    }
}

struct ApuntarAquiIntent: AppIntent {
    static var title: LocalizedStringResource { "Apuntar aquí" }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        if AlmacenApp.perfilCaptura != nil { AperturaVisita.compartida.nueva = true }
        return .result()
    }
}

/// Frases de Siri y la acción en la app Atajos.
struct AtajosRico: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ApuntarAquiIntent(),
            phrases: ["Apuntar aquí en \(.applicationName)", "Apunta en \(.applicationName)"],
            shortTitle: "Apuntar aquí",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: RegistrarPagoIntent(),
            phrases: [
                "Registrar un pago en \(.applicationName)",
                "Apuntar un pago en \(.applicationName)",
                "Guardar un pago en \(.applicationName)"
            ],
            shortTitle: "Registrar pago",
            systemImageName: "creditcard"
        )
    }
}
