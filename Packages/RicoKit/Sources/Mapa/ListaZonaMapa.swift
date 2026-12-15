import SwiftData
import SwiftUI
import DesignSystem
import Modelos
import RicoCore
import Visitas

/// Alternativa al mapa con todos los restaurantes de la ventana visible, incluidos los agrupados.
struct ListaZonaMapa: View {
    let zona: ZonaMapa?
    let pines: [PinRestaurante]
    let explorados: [LugarEncontrado]
    @Environment(\.dismiss) private var cerrar
    @Environment(\.modelContext) private var contexto
    @State private var visitaNueva: HojaVisita?
    @State private var falloGuardado = false

    private var propios: [PinRestaurante] {
        pines.filter { zona?.contiene(latitud: $0.latitud, longitud: $0.longitud) ?? true }
            .sorted { $0.restaurante.nombre.localizedStandardCompare($1.restaurante.nombre) == .orderedAscending }
    }

    private var nuevos: [LugarEncontrado] {
        explorados.filter { zona?.contiene(latitud: $0.latitud, longitud: $0.longitud) ?? true }
            .sorted { $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending }
    }

    var body: some View {
        let guardados = propios
        let encontrados = nuevos
        NavigationStack {
            List {
                if !guardados.isEmpty {
                    Section {
                        ForEach(guardados) { pin in
                            NavigationLink(value: pin.restaurante) {
                                fila(nombre: pin.restaurante.nombre, direccion: pin.restaurante.direccion, ciudad: pin.restaurante.ciudad) {
                                    if let nota = pin.nota {
                                        NotaCompacta(nota: nota)
                                    } else {
                                        Text("Quiero probar", bundle: .module)
                                    }
                                }
                            }
                        }
                    } header: { Text("Mis sitios", bundle: .module) }
                }
                if !encontrados.isEmpty {
                    Section {
                        ForEach(encontrados) { lugar in
                            NavigationLink(value: lugar) {
                                fila(nombre: lugar.nombre, direccion: lugar.direccion, ciudad: lugar.ciudad) { EmptyView() }
                            }
                        }
                    } header: { Text("Otros restaurantes", bundle: .module) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.ricoFondo)
            .overlay {
                if guardados.isEmpty && encontrados.isEmpty {
                    EstadoVacio(
                        simbolo: "map",
                        titulo: Text("Sin sitios en esta zona", bundle: .module),
                        texto: Text("Amplía la zona del mapa o usa «Explorar zona» para buscar restaurantes.", bundle: .module)
                    )
                }
            }
            .navigationTitle(Text("Sitios de la zona", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { cerrar() } label: { Text("Listo", bundle: .module) }
                }
            }
            .navigationDestination(for: Restaurante.self) { restaurante in
                FichaRestauranteView(restaurante: restaurante)
            }
            .navigationDestination(for: LugarEncontrado.self) { lugar in
                ScrollView {
                    TarjetaExploradoMapa(
                        lugar: lugar,
                        alGuardarVisita: { visitaNueva = .lugar(lugar) },
                        alQuererProbar: { guardar(lugar) },
                        alCerrar: { cerrar() }
                    )
                    .padding(Medidas.margen)
                }
                .background(Color.ricoFondo)
            }
            .sheet(item: $visitaNueva) { nueva in
                NavigationStack {
                    FichaRapidaView(modelo: nueva.modelo()) { _ in cerrar() }
                }
            }
            .alert(Text("No se pudo guardar el sitio. Inténtalo de nuevo.", bundle: .module), isPresented: $falloGuardado) {
                Button(role: .cancel) {} label: { Text("Vale", bundle: .module) }
            }
        }
        .tint(.ricoTomateTexto)
    }

    private func fila<Estado: View>(
        nombre: String, direccion: String?, ciudad: String?, @ViewBuilder estado: () -> Estado
    ) -> some View {
        let detalle = [direccion, ciudad].compactMap { $0 }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: nombre)
                .font(.rico(.headline, peso: .heavy))
                .foregroundStyle(Color.ricoTinta)
            if !detalle.isEmpty {
                Text(verbatim: detalle)
                    .font(.rico(.footnote, peso: .semibold))
                    .foregroundStyle(Color.ricoSecundario)
            }
            estado()
                .font(.rico(.subheadline, peso: .bold))
                .foregroundStyle(Color.ricoTinta)
        }
        .frame(minHeight: Medidas.toqueMinimo)
        .accessibilityElement(children: .combine)
    }

    private func guardar(_ lugar: LugarEncontrado) {
        do {
            try contexto.anadirAQuieroProbar(lugar)
            cerrar()
        } catch {
            contexto.rollback()
            falloGuardado = true
        }
    }
}
