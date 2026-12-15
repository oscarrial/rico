import SwiftUI
import SwiftData
import DesignSystem
import Modelos
import RicoCore
import Visitas

/// Visitas por valorar: las que llegaron de un pago y las que quedaron a medias.
public struct BandejaPendientesView: View {
    @Environment(\.modelContext) private var contexto
    @Environment(\.dismiss) private var cerrar

    @Query(
        filter: #Predicate<Visita> { $0.estadoRaw == "borrador" },
        sort: \Visita.fecha,
        order: .reverse
    )
    private var pendientes: [Visita]

    @State private var ruta: [Paso] = []
    @State private var errorGuardar = false
    @State private var paraDescartar: Visita?
    @State private var paraValorar: Visita?

    enum Paso: Hashable {
        case elegirSitio(Visita)
        case guia
    }

    public init() {}

    public var body: some View {
        NavigationStack(path: $ruta) {
            List {
                ForEach(pendientes) { visita in
                    FilaPendiente(
                        visita: visita,
                        alValorar: { paraValorar = visita },
                        alElegirSitio: { ruta.append(.elegirSitio(visita)) },
                        alDescartar: { paraDescartar = visita }
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 7, leading: Medidas.margen, bottom: 7, trailing: Medidas.margen))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            paraDescartar = visita
                        } label: {
                            Label { Text("Descartar", bundle: .module) } icon: { Image(systemName: "xmark") }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.ricoFondo)
            .overlay {
                if pendientes.isEmpty { vacio }
            }
            .navigationTitle(Text("Por valorar", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { cerrar() } label: { Text("Listo", bundle: .module) }
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: Paso.guia) {
                        Image(systemName: "questionmark.circle")
                    }
                    .accessibilityLabel(Text("Cómo guardar tus pagos", bundle: .module))
                }
            }
            .navigationDestination(for: Paso.self) { paso in
                switch paso {
                case let .elegirSitio(visita):
                    ElegirSitioView(visita: visita) { asignada in
                        // Del buscador se pasa directamente a valorar.
                        ruta = []
                        paraValorar = asignada
                    }
                case .guia:
                    GuiaAtajoView()
                }
            }
            .sheet(item: $paraValorar) { visita in
                ValorarVisitaView(visitaID: visita.id)
            }
            .confirmationDialog(Text("¿Descartar esta visita?", bundle: .module), isPresented: Binding(
                get: { paraDescartar != nil },
                set: { if !$0 { paraDescartar = nil } }
            ), titleVisibility: .visible, presenting: paraDescartar) { visita in
                Button(role: .destructive) { descartar(visita) } label: { Text("Esta vez no", bundle: .module) }
                if visita.origen == .ubicacion, visita.restaurante != nil {
                    Button(role: .destructive) { descartar(visita, silenciar: true) } label: {
                        Text("Silenciar este sitio", bundle: .module)
                    }
                }
                Button(role: .cancel) {} label: { Text("Cancelar", bundle: .module) }
            }
            .alert(Text("No se pudo guardar el cambio", bundle: .module), isPresented: $errorGuardar) {
                Button { } label: { Text("Vale", bundle: .module) }
            }
        }
        .tint(.ricoTomate)
    }

    private var vacio: some View {
        EstadoVacio(
            marca: Text("Nada por valorar", bundle: .module),
            texto: Text("Aquí aparecerán las comidas que Rico te sugiera.", bundle: .module)
        ) {
            NavigationLink(value: Paso.guia) {
                Text("Avisos de visitas", bundle: .module)
            }
            .buttonStyle(.ricoPrincipal)
            .padding(.horizontal, 40)
        }
    }

    private func descartar(_ visita: Visita, silenciar: Bool = false) {
        let id = visita.id
        do {
            try AccionesBandeja.descartar(visita, en: contexto, silenciar: silenciar)
            NotificadorLocal().cancelar(visitaID: id)
        } catch {
            contexto.rollback()
            Registro.captura.error("No se pudo descartar: \(String(describing: error), privacy: .public)")
            errorGuardar = true
        }
    }

}

/// Una visita por valorar, con sus acciones.
struct FilaPendiente: View {
    let visita: Visita
    let alValorar: () -> Void
    let alElegirSitio: () -> Void
    let alDescartar: () -> Void

    private var estadoPago: EstadoPago? { visita.pago?.estado }
    private var restaurante: Restaurante? { visita.restaurante }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                icono
                VStack(alignment: .leading, spacing: 3) {
                    titulo
                        .font(.rico(.headline, peso: .heavy))
                        .foregroundStyle(Color.ricoTinta)
                    Text(detalle)
                        .font(.rico(.footnote, peso: .semibold))
                        .foregroundStyle(Color.ricoSecundario)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 8) {
                if restaurante != nil {
                    BotonFila(texto: Text("Valorar", bundle: .module), principal: true, accion: alValorar)
                    BotonFila(texto: Text("Cambiar sitio", bundle: .module), principal: false, accion: alElegirSitio)
                } else {
                    BotonFila(texto: Text("Elegir sitio", bundle: .module), principal: true, accion: alElegirSitio)
                }
            }

            Group {
                Button(action: alDescartar) {
                    Text("Descartar visita", bundle: .module)
                        .font(.rico(.subheadline, peso: .bold))
                        .foregroundStyle(Color.ricoSecundario)
                        .frame(minHeight: Medidas.toqueMinimo)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .superficieTarjeta()
    }

    private var icono: some View {
        Image(systemName: visita.origen == .pago ? "creditcard" : "fork.knife")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Color.ricoTomateTexto)
            .frame(width: 40, height: 40)
            .background(Color.ricoTomateSuave, in: Circle())
            .accessibilityHidden(true)
    }

    private var titulo: Text {
        if let restaurante {
            if estadoPago == .propuesto {
                return Text("¿Fue en \(restaurante.nombre)?", bundle: .module)
            }
            return Text(restaurante.nombre)
        }
        if let pago = visita.pago {
            return Text(pago.comercioBruto)
        }
        return Text("¿Dónde fue?", bundle: .module)
    }

    private var detalle: String {
        var partes = [FormatoFecha.corta(visita.fecha)]
        if let importe = visita.importe {
            partes.append(importe.textoMoneda)
        }
        if restaurante == nil {
            partes.append(String(localized: "Sin sitio", bundle: .module))
        }
        return partes.joined(separator: " · ")
    }
}

/// Botón en cápsula dentro de una fila. El principal va en tomate suave (no compite con la acción de la pantalla).
struct BotonFila: View {
    let texto: Text
    let principal: Bool
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            texto
                .font(.rico(.subheadline, peso: .heavy))
                .foregroundStyle(principal ? Color.ricoTomateTexto : Color.ricoTinta)
                .padding(.horizontal, 18)
                .frame(minHeight: Medidas.toqueMinimo)
                .background(principal ? Color.ricoTomateSuave : Color.ricoSuperficieHundida, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
