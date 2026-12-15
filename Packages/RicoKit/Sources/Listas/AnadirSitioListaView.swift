import SwiftData
import SwiftUI
import DesignSystem
import Modelos
import RicoCore
import Visitas

/// El diario se puede usar incluso sin conexión. Solo se consulta MapKit al escribir.
struct AnadirSitioListaView: View {
    let lista: Lista
    @Environment(\.dismiss) private var cerrar
    @Environment(\.modelContext) private var contexto
    @Query(sort: \Restaurante.nombre) private var restaurantes: [Restaurante]
    @State private var texto = ""
    @State private var resultados: [LugarEncontrado] = []
    @State private var buscando = false
    @State private var falloBusqueda = false
    @State private var falloGuardado = false
    @State private var buscador: any BuscadorLugares = BuscadorMapKit()

    private var consulta: String { texto.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var guardados: [Restaurante] {
        restaurantes.filter { sitio in
            let visible = sitio.visitas?.contains { $0.estado == .valorada } == true || sitio.listas?.isEmpty == false
            return visible && (consulta.isEmpty || sitio.nombre.localizedStandardContains(consulta)
                || sitio.ciudad?.localizedStandardContains(consulta) == true)
        }
    }

    var body: some View {
        let locales = guardados
        NavigationStack {
            List {
                if !locales.isEmpty {
                    Section {
                        ForEach(locales) { sitio in
                            Button {
                                guardar { sitio }
                            } label: {
                                fila(nombre: sitio.nombre, direccion: sitio.direccion, ciudad: sitio.ciudad, incluido: lista.contiene(sitio))
                            }
                            .disabled(lista.contiene(sitio))
                        }
                    } header: { Text("Tus sitios", bundle: .module) }
                }
                Section {
                    if buscando {
                        ProgressView { Text("Buscando restaurantes…", bundle: .module) }
                    } else if falloBusqueda {
                        Text("No se pudo buscar en Mapas. Comprueba tu conexión e inténtalo de nuevo.", bundle: .module)
                    } else if consulta.count < 2 {
                        Text("Escribe el nombre del restaurante y la ciudad para buscar en Mapas.", bundle: .module)
                    } else if resultados.isEmpty {
                        Text("Sin resultados en Mapas. Prueba con otro nombre o ciudad.", bundle: .module)
                    } else {
                        ForEach(resultados) { lugar in
                            let incluido = lista.restaurantes?.contains(where: { sitio in
                                lugar.mapItemID != nil && lugar.mapItemID == sitio.mapItemID
                            }) == true
                            Button {
                                guardar { try contexto.restaurante(para: lugar) }
                            } label: {
                                fila(nombre: lugar.nombre, direccion: lugar.direccion, ciudad: lugar.ciudad, incluido: incluido)
                            }
                            .disabled(incluido)
                        }
                    }
                } header: { Text("Mapas", bundle: .module) }
            }
            .scrollContentBackground(.hidden)
            .background(Color.ricoFondo)
            .navigationTitle(Text("Añadir sitio", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $texto, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Restaurante o ciudad", bundle: .module))
            .task(id: consulta) { await buscar(consulta) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Text("Cancelar", bundle: .module) }
                }
            }
            .alert(Text("No se pudo añadir el sitio. Inténtalo de nuevo.", bundle: .module), isPresented: $falloGuardado) {
                Button(role: .cancel) {} label: { Text("Vale", bundle: .module) }
            }
        }
        .tint(.ricoTomateTexto)
    }

    private func fila(nombre: String, direccion: String?, ciudad: String?, incluido: Bool) -> some View {
        let detalle = [direccion, ciudad].compactMap { $0 }.joined(separator: ", ")
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: nombre)
                    .font(.rico(.headline, peso: .heavy))
                    .foregroundStyle(Color.ricoTinta)
                if !detalle.isEmpty {
                    Text(verbatim: detalle)
                        .font(.rico(.footnote, peso: .semibold))
                        .foregroundStyle(Color.ricoSecundario)
                }
            }
            Spacer()
            Image(systemName: incluido ? "checkmark" : "plus.circle")
                .accessibilityLabel(incluido ? Text("Ya está en la lista", bundle: .module) : Text("Añadir", bundle: .module))
        }
        .frame(minHeight: Medidas.toqueMinimo)
        .accessibilityElement(children: .combine)
    }

    private func buscar(_ consulta: String) async {
        resultados = []
        falloBusqueda = false
        buscando = consulta.count >= 2
        guard buscando else { return }
        do {
            try await Task.sleep(for: .milliseconds(350))
            let lugares = try await buscador.buscar(consulta)
            guard !Task.isCancelled else { return }
            var vistos: Set<String> = []
            resultados = lugares.filter { vistos.insert($0.id).inserted }
        } catch {
            guard !Task.isCancelled else { return }
            falloBusqueda = true
        }
        buscando = false
    }

    private func guardar(_ obtenerSitio: () throws -> Restaurante) {
        do {
            let restaurante = try obtenerSitio()
            try contexto.anadir(restaurante, a: lista)
            cerrar()
        } catch {
            contexto.rollback()
            falloGuardado = true
        }
    }
}
