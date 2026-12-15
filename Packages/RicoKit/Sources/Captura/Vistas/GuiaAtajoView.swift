import SwiftUI
import UIKit
import DesignSystem

/// Cómo crear en Atajos la automatización que manda a Rico cada pago con Apple Pay,
/// y los permisos que la hacen útil (avisos y ubicación).
public struct GuiaAtajoView: View {
    @Environment(\.openURL) private var abrirURL
    @Environment(\.scenePhase) private var fase
    @AppStorage("rico.atajo.prueba") private var accionProbada = false
    @AppStorage("rico.atajo.entrada") private var entrada = ""
    @State private var manual = false
    @State private var falloEnlace = false
    @State private var confirmarBorrado = false
    @State private var paso = 0

    private var moderna: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    private var plantilla: URL? {
        guard moderna, !manual, !falloEnlace else { return nil }
        return DiagnosticoAtajo.plantilla(Bundle.main.object(forInfoDictionaryKey: "RicoAtajoCompartido") as? String)
    }

    @State private var notificaciones = PermisoNotificaciones()
    @State private var ubicacion = PermisoUbicacion()
    @State private var pruebaEnviada = false

    public init() {}

    private var pasos: [String] {
        if plantilla != nil {
            return [
                String(localized: "Abre la plantilla y pulsa «Añadir atajo». Si ya la tienes, edítala en Atajos para evitar duplicados.", bundle: .module),
                String(localized: "Abre el atajo de Rico y despliega la automatización de Cartera. Revisa las tarjetas que quieres usar.", bundle: .module),
                String(localized: "Activa la automatización y permite que se ejecute sin preguntar. Guarda los cambios y vuelve a Rico.", bundle: .module)
            ]
        }
        return [
            moderna
                ? String(localized: "Crea un atajo y abre «Automatización» en el editor. Añade el activador de transacción de Cartera.", bundle: .module)
                : String(localized: "En Atajos, abre «Automatización», pulsa + y elige «Transacción» o «Cartera».", bundle: .module),
            String(localized: "Elige las tarjetas que usas en el iPhone y permite ejecutar inmediatamente. Crea una acción en blanco si te lo pide.", bundle: .module),
            String(localized: "Busca Rico y añade «Registrar pago». Deja la tarjeta en blanco.", bundle: .module),
            moderna
                ? String(localized: "En Comercio, escoge Transacción y luego Comercio. En Importe, escoge Transacción y luego Importe. Activa la automatización y guarda.", bundle: .module)
                : String(localized: "En Comercio, elige «Entrada del atajo», tócala y selecciona Comercio. Repite con Importe y guarda.", bundle: .module)
        ]
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Elige cuándo te gustaría recordar una comida. También puedes apuntarla a mano en el diario.", bundle: .module)
                permiso(
                    simbolo: "bell.badge",
                    titulo: Text("Avisos para valorar", bundle: .module),
                    texto: Text("El aviso es discreto. Al abrirlo verás la visita.", bundle: .module),
                    estado: notificaciones.estado,
                    boton: Text("Activar avisos", bundle: .module)
                ) { Task { await notificaciones.pedir() } }
                if notificaciones.estado == .concedido {
                    Button {
                        pruebaEnviada = true
                        Task { await NotificadorLocal().probar() }
                    } label: { Text("Enviar un aviso de prueba", bundle: .module) }
                    .buttonStyle(.ricoSecundario)
                    if pruebaEnviada {
                        Text("Si recibes este aviso, las notificaciones funcionan. La conexión con Atajos se prueba por separado.", bundle: .module)
                    }
                }
                guia
                diagnostico
                permiso(
                    simbolo: "location",
                    titulo: Text("Ubicación al usar Rico", bundle: .module),
                    texto: Text("Puede ayudar a distinguir dos restaurantes cercanos cuando hay una posición reciente.", bundle: .module),
                    estado: ubicacion.estado,
                    boton: Text("Permitir ubicación", bundle: .module)
                ) { ubicacion.pedir() }
                DeteccionUbicacionView()
                Button { confirmarBorrado = true } label: {
                    Text("Borrar zonas y sitios silenciados", bundle: .module)
                }
                .buttonStyle(.ricoSecundario)
                .confirmationDialog(Text("¿Borrar los lugares recordados para los avisos?", bundle: .module), isPresented: $confirmarBorrado, titleVisibility: .visible) {
                    Button(role: .destructive) { DetectorEstancias.compartido.borrarHistorial() } label: {
                        Text("Borrar historial de avisos", bundle: .module)
                    }
                } message: {
                    Text("Volverás a recibir sugerencias de esos sitios. Las visitas del diario se conservan.", bundle: .module)
                }
            }
            .font(.rico(.body, peso: .semibold))
            .foregroundStyle(Color.ricoTinta)
            .padding(Medidas.margen)
        }
        .background(Color.ricoFondo)
        .navigationTitle(Text("Avisos de visitas", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
        .task { await notificaciones.actualizar() }
        .onChange(of: fase) { _, nueva in
            if nueva == .active { Task { await notificaciones.actualizar() } }
        }
    }

    private var guia: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 14) {
                Text("Al pagar con Apple Pay", bundle: .module)
                    .font(.rico(.title2, peso: .heavy))
                Text("Atajos podrá enviar a Rico comercio e importe de los pagos sin contacto que elijas. Solo las visitas que guardes se copiarán en tu cuenta. Puedes desactivarlo en Atajos.", bundle: .module)
                if falloEnlace {
                    Text("No se pudo abrir la plantilla. Puedes configurarlo a mano.", bundle: .module)
                }
                Text("Paso \(paso + 1) de \(pasos.count)", bundle: .module)
                    .font(.rico(.subheadline, peso: .heavy))
                Text(verbatim: pasos[paso])
                HStack {
                    Button { paso = max(0, paso - 1) } label: { Text("Anterior", bundle: .module) }
                        .disabled(paso == 0)
                    Spacer()
                    Button { paso = min(pasos.count - 1, paso + 1) } label: { Text("Siguiente", bundle: .module) }
                        .disabled(paso == pasos.count - 1)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Button {
                    if let plantilla, paso == 0 {
                        abrirURL(plantilla) { aceptado in
                            if !aceptado { falloEnlace = true }
                        }
                    } else if let url = URL(string: "shortcuts://") { abrirURL(url) }
                } label: {
                    if plantilla != nil && paso == 0 { Text("Añadir a Atajos", bundle: .module) }
                    else { Text("Abrir Atajos", bundle: .module) }
                }
                .buttonStyle(.ricoPrincipal)
                if plantilla != nil {
                    Button { manual = true; paso = 0 } label: {
                        Text("Ver los pasos manuales", bundle: .module).frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private var diagnostico: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloSeccion(Text("Comprobar la conexión", bundle: .module))
            if accionProbada {
                Text("Rico ha recibido la prueba de Atajos.", bundle: .module)
            } else {
                Text("En Atajos, busca y ejecuta «Probar conexión con Rico». La prueba no crea una visita ni activa los pagos.", bundle: .module)
            }
            switch entrada {
            case "visita": Text("«Registrar pago» ha generado una sugerencia. Revísala en el diario.", bundle: .module)
            case "filtrado": Text("Se recibió la acción y se filtró la entrada. No hace falta valorar nada.", bundle: .module)
            case "error": Text("Revisa los campos Comercio e Importe del atajo.", bundle: .module)
            default: Text("Aún no se ha recibido la acción «Registrar pago».", bundle: .module)
            }
        }
    }

    private func permiso(
        simbolo: String,
        titulo: Text,
        texto: Text,
        estado: EstadoPermiso,
        boton: Text,
        accion: @escaping () -> Void
    ) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: simbolo)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.ricoTinta)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        titulo
                            .font(.rico(.headline, peso: .heavy))
                            .foregroundStyle(Color.ricoTinta)
                        texto
                            .font(.rico(.subheadline, peso: .semibold))
                            .foregroundStyle(Color.ricoSecundario)
                    }
                }
                switch estado {
                case .concedido:
                    Label { Text("Activado", bundle: .module) } icon: { Image(systemName: "checkmark.circle.fill") }
                        .font(.rico(.subheadline, peso: .heavy))
                        .foregroundStyle(Color.ricoVerde)
                        .frame(minHeight: Medidas.toqueMinimo)
                case .sinPreguntar:
                    Button(action: accion) { boton }
                        .buttonStyle(.ricoSecundario)
                case .denegado:
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { abrirURL(url) }
                    } label: {
                        Text("Activarlo en Ajustes", bundle: .module)
                    }
                    .buttonStyle(.ricoSecundario)
                }
            }
        }
    }
}
