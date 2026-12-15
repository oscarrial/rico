import SwiftUI
import SwiftData
import CoreLocationUI
import DesignSystem
import Modelos
import RicoCore

/// Registro manual: buscar el restaurante en Apple Maps (o escribirlo a mano) y valorar.
public struct AltaManualView: View {
    @Environment(\.dismiss) private var cerrar

    @State private var texto = ""
    @State private var resultados: [LugarEncontrado] = []
    @State private var buscando = false
    @State private var fallo = false
    @State private var ruta = NavigationPath()
    @State private var buscarAlrededor: UUID?
    @Query(filter: #Predicate<Visita> { $0.estadoRaw == "valorada" }, sort: \Visita.fecha, order: .reverse)
    private var visitas: [Visita]

    /// Pasos del alta a mano: primero el formulario, después la ficha.
    enum PasoManual: Hashable {
        case formulario(String)
        case ficha(RestauranteManual)
    }

    private let buscador: any BuscadorLugares
    private let cercanos: any BuscadorAlrededor

    public init(buscador: any BuscadorLugares = BuscadorMapKit(), cercanos: any BuscadorAlrededor = BuscadorMapKit()) {
        self.buscador = buscador
        self.cercanos = cercanos
    }

    private var recientes: [Restaurante] {
        var vistos = Set<UUID>()
        var sitios: [Restaurante] = []
        for visita in visitas {
            if let sitio = visita.restaurante, vistos.insert(sitio.id).inserted {
                sitios.append(sitio)
                if sitios.count == 4 { break }
            }
        }
        return sitios
    }

    public var body: some View {
        NavigationStack(path: $ruta) {
            List {
                if texto.recortado.isEmpty {
                    Section {
                        LocationButton(.currentLocation) {
                            buscarAlrededor = UUID()
                        }
                        .frame(maxWidth: .infinity, minHeight: Medidas.toqueMinimo)
                        .disabled(buscando)
                    } header: {
                        Text("Cerca de mí", bundle: .module)
                    }
                }
                if buscando {
                    ProgressView { Text("Buscando sitios…", bundle: .module) }
                } else if fallo {
                    Text("No se pudo buscar. Prueba por nombre o añade el sitio a mano.", bundle: .module)
                } else if resultados.isEmpty && (texto.recortado.count >= 2 || buscarAlrededor != nil) {
                    Text("No encontramos ningún sitio. Puedes añadirlo a mano.", bundle: .module)
                }
                ForEach(resultados) { lugar in
                    NavigationLink(value: lugar) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lugar.nombre)
                                .font(.rico(.body, peso: .heavy))
                            if let detalle = [lugar.direccion, lugar.ciudad].compactMap({ $0 }).joined(separator: ", ").nilSiVacio {
                                Text(detalle)
                                    .font(.rico(.footnote, peso: .semibold))
                                    .foregroundStyle(Color.ricoSecundario)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if texto.recortado.isEmpty {
                    let sitios = recientes
                    if !sitios.isEmpty {
                        Section {
                            ForEach(sitios) { sitio in
                                NavigationLink(value: sitio) {
                                    VStack(alignment: .leading) {
                                        Text(sitio.nombre).font(.rico(.headline, peso: .heavy))
                                        if let lugar = sitio.direccion ?? sitio.ciudad {
                                            Text(lugar).font(.rico(.footnote, peso: .semibold))
                                        }
                                    }
                                    .frame(minHeight: Medidas.toqueMinimo)
                                }
                            }
                        } header: {
                            Text("Recientes", bundle: .module)
                        }
                    }
                } else {
                    NavigationLink(value: PasoManual.formulario(texto.recortado)) {
                        Label {
                            Text("Añadir «\(texto.recortado)» a mano", bundle: .module)
                                .font(.rico(.body, peso: .heavy))
                        } icon: {
                            Image(systemName: "square.and.pencil")
                        }
                        .foregroundStyle(Color.ricoTomateTexto)
                        .padding(.vertical, 4)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.ricoFondo)
            .navigationTitle(Text("Nueva visita", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $texto,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("¿Dónde has comido?", bundle: .module)
            )
            .onChange(of: texto) { _, _ in buscarAlrededor = nil }
            .onDisappear { buscarAlrededor = nil }
            .task(id: Consulta(texto: texto, alrededor: buscarAlrededor)) { await buscar() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Text("Cancelar", bundle: .module) }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: PasoManual.formulario(texto.recortado)) {
                        Text("A mano", bundle: .module)
                    }
                }
            }
            .navigationDestination(for: Restaurante.self) { sitio in
                FichaRapidaView(modelo: FichaRapidaModelo(restaurante: sitio)) { _ in cerrar() }
            }
            .navigationDestination(for: LugarEncontrado.self) { lugar in
                FichaRapidaView(modelo: FichaRapidaModelo(lugar: lugar)) { _ in
                    cerrar()
                }
            }
            .navigationDestination(for: PasoManual.self) { paso in
                switch paso {
                case let .formulario(nombre):
                    FormularioRestauranteView(nombreInicial: nombre) { datos in
                        ruta.append(PasoManual.ficha(datos))
                    }
                case let .ficha(datos):
                    FichaRapidaView(modelo: FichaRapidaModelo(manual: datos)) { _ in
                        cerrar()
                    }
                }
            }
        }
        .tint(.ricoTomate)
    }

    private struct Consulta: Equatable {
        let texto: String
        let alrededor: UUID?
    }

    private func buscar() async {
        fallo = false
        resultados = []
        buscando = false
        let cerca = buscarAlrededor != nil && texto.recortado.isEmpty
        guard cerca || texto.recortado.count >= 2 else { return }
        buscando = true
        defer { if !Task.isCancelled { buscando = false } }
        do {
            let encontrados: [LugarEncontrado]
            if cerca {
                encontrados = try await cercanos.cercaDeMi()
            } else {
                try await Task.sleep(for: .milliseconds(300))
                encontrados = try await buscador.buscar(texto)
            }
            guard !Task.isCancelled else { return }
            resultados = encontrados
            fallo = false
        } catch {
            guard !Task.isCancelled else { return }
            if !(error is CancellationError) {
                Registro.busqueda.error("Falló la búsqueda de lugares: \(String(describing: error), privacy: .private)")
            }
            resultados = []
            fallo = !(error is CancellationError)
        }
    }
}
