import SwiftUI
import SwiftData
import DesignSystem
import Modelos
import Visitas

/// Lo que se abre al tocar el aviso «¿Qué tal en…?»: la ficha rápida de esa visita,
/// o primero «¿Dónde fue?» si aún no tiene sitio.
public struct ValorarVisitaView: View {
    @Environment(\.modelContext) private var contexto
    @Environment(\.dismiss) private var cerrar

    @State private var cambiar = false
    @State private var descartando = false
    @State private var errorGuardar = false
    @State private var modelo: FichaRapidaModelo?
    @Query private var encontradas: [Visita]

    public init(visitaID: UUID) {
        _encontradas = Query(filter: #Predicate<Visita> { $0.id == visitaID })
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let visita = encontradas.first {
                    if visita.estado == .valorada {
                        LecturaVisitaView(visitaID: visita.id)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button { cerrar() } label: { Text("Cerrar", bundle: .module) }
                                }
                            }
                    } else if visita.restaurante != nil {
                        ficha(visita)
                    } else {
                        // Al elegir el sitio la visita ya tiene restaurante y se pasa sola a la ficha.
                        ElegirSitioView(visita: visita) { _ in }
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button { descartando = true } label: { Text("Esta vez no", bundle: .module) }
                                }
                                ToolbarItem(placement: .cancellationAction) {
                                    Button { cerrar() } label: { Text("Cancelar", bundle: .module) }
                                }
                            }
                    }
                } else {
                    noEsta
                }
            }
        }
        .tint(.ricoTomate)
        .confirmationDialog(Text("¿Descartar esta visita?", bundle: .module), isPresented: $descartando, titleVisibility: .visible) {
            if let visita = encontradas.first {
                Button(role: .destructive) { descartar(visita) } label: { Text("Esta vez no", bundle: .module) }
                if visita.origen == .ubicacion, visita.restaurante != nil {
                    Button(role: .destructive) { descartar(visita, silenciar: true) } label: {
                        Text("Silenciar este sitio", bundle: .module)
                    }
                }
            }
            Button(role: .cancel) {} label: { Text("Cancelar", bundle: .module) }
        }
        .alert(Text("No se pudo guardar el cambio", bundle: .module), isPresented: $errorGuardar) {
            Button { } label: { Text("Cerrar", bundle: .module) }
        }
    }

    private func descartar(_ visita: Visita, silenciar: Bool = false) {
        let id = visita.id
        do {
            try AccionesBandeja.descartar(visita, en: contexto, silenciar: silenciar)
            NotificadorLocal().cancelar(visitaID: id)
            cerrar()
        } catch {
            contexto.rollback()
            errorGuardar = true
        }
    }

    private func ficha(_ visita: Visita) -> some View {
        let actual = modelo ?? FichaRapidaModelo(visita: visita)
        return FichaRapidaView(modelo: actual, alCambiarSitio: {
            cambiar = true
        }, alDescartar: {
            descartando = true
        }) { guardada in
            NotificadorLocal().cancelar(visitaID: guardada.id)
            do {
                try AccionesBandeja.confirmar(guardada, en: contexto)
            } catch {
                Registro.captura.error("No se pudo confirmar el sitio: \(String(describing: error), privacy: .public)")
            }
        }
        .onAppear { if modelo == nil { modelo = actual } }
        .sheet(isPresented: $cambiar) {
            NavigationStack {
                ElegirSitioView(visita: visita) { corregida in
                    if let sitio = corregida.restaurante { actual.actualizarSitio(sitio) }
                    cambiar = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { cambiar = false } label: { Text("Cancelar", bundle: .module) }
                    }
                }
            }
        }
    }

    private var noEsta: some View {
        EstadoVacio(
            simbolo: "fork.knife",
            titulo: Text("Esta visita ya no está", bundle: .module),
            texto: Text("Puede que ya la descartaras o que sea de otra cuenta.", bundle: .module)
        )
        .background(Color.ricoFondo)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { cerrar() } label: { Text("Cerrar", bundle: .module) }
            }
        }
    }
}

/// Identificador para presentar la hoja con `sheet(item:)`.
private struct VisitaPorAbrir: Identifiable {
    let id: UUID
}

private struct AbrirVisitaDesdeAviso: ViewModifier {
    @State private var apertura = AperturaVisita.compartida

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { apertura.pendiente.map(VisitaPorAbrir.init) },
            set: { apertura.pendiente = $0?.id }
        )) { item in
            ValorarVisitaView(visitaID: item.id)
        }
    }
}

public extension View {
    /// Abre la ficha de la visita cuando se toca un aviso o un enlace `rico://visita/<uuid>`.
    func abrirVisitaDesdeAviso() -> some View {
        modifier(AbrirVisitaDesdeAviso())
    }
}
