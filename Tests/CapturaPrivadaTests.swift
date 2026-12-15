import Foundation
import Testing
import UserNotifications
import Captura

@MainActor
struct CapturaPrivadaTests {
    @Test func avisoSoloContieneReferencia() throws {
        let id = UUID()
        let original = NotificadorLocal.contenidoVisita(id)
        let aplazada = NotificadorLocal.contenidoVisita(id, aplazada: true)
        #expect(original.userInfo.count == 1)
        #expect(original.userInfo["enlace"] as? String == EnlaceVisita.url(id).absoluteString)
        #expect(original.categoryIdentifier != aplazada.categoryIdentifier)
        #expect(!original.body.contains("€"))
    }

    @Test func soloAceptaPlantillasDeAtajos() {
        let ruta = "/shortcuts/" + String(repeating: "a", count: 32)
        #expect(DiagnosticoAtajo.plantilla("https://www.icloud.com" + ruta) != nil)
        #expect(DiagnosticoAtajo.plantilla("https://www.icloud.com.example" + ruta) == nil)
        #expect(DiagnosticoAtajo.plantilla("https://www.icloud.com/shortcuts/") == nil)
        #expect(DiagnosticoAtajo.plantilla(nil) == nil)
    }
}
