import SwiftUI
import SwiftData
import MapKit
import DesignSystem
import Modelos
import RicoCore

/// Todas tus visitas a un sitio, nota media, gasto medio y platos que pediste.
public struct FichaRestauranteView: View {
    let restaurante: Restaurante

    @Environment(\.dynamicTypeSize) private var tamano
    @State private var nuevaVisita = false
    @State private var guardandoEnLista = false

    public init(restaurante: Restaurante) {
        self.restaurante = restaurante
    }

    public var body: some View {
        let resumen = ResumenRestaurante(restaurante: restaurante)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(restaurante.nombre)
                            .font(.rico(.largeTitle, peso: .black))
                            .accessibilityAddTraits(.isHeader)
                        if let lugar = [restaurante.cocina, restaurante.direccion, restaurante.ciudad].compactMap({ $0 }).joined(separator: " · ").nilSiVacio {
                            Text(lugar)
                                .font(.rico(.subheadline, peso: .semibold))
                                .foregroundStyle(Color.ricoSecundario)
                        }
                    }

                    if let ultima = resumen.visitas.first {
                        VStack(alignment: .leading, spacing: 8) {
                            TituloSeccion(Text("La última vez", bundle: .module))
                            enlace(ultima) {
                                TarjetaVisitaView(visita: ultima, busqueda: "")
                            }
                        }
                        cifras(resumen)
                    }

                    if !resumen.platos.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            TituloSeccion(Text("Lo que pediste", bundle: .module))
                            VStack(spacing: 0) {
                                ForEach(Array(resumen.platos.enumerated()), id: \.element.nombre) { posicion, plato in
                                    filaPlato(plato)
                                    if posicion < resumen.platos.count - 1 { Divider() }
                                }
                            }
                            .superficieTarjeta(radio: 18)
                        }
                    }

                    if resumen.visitas.count > 1 {
                        VStack(alignment: .leading, spacing: 8) {
                            TituloSeccion(Text("Visitas anteriores", bundle: .module))
                            ForEach(resumen.visitas.dropFirst()) { visita in
                                enlace(visita) { filaVisita(visita) }
                            }
                        }
                    }
                    if let latitud = restaurante.latitud, let longitud = restaurante.longitud {
                        mapaCabecera(latitud: latitud, longitud: longitud)
                    }
                }
                .padding(.horizontal, Medidas.margen)
            }
            .padding(.bottom, 24)
        }
        .background(Color.ricoFondo)
        .safeAreaInset(edge: .bottom) {
            Button {
                nuevaVisita = true
            } label: {
                Text("Nueva visita", bundle: .module)
            }
            .buttonStyle(.ricoPrincipal)
            .padding(.horizontal, Medidas.margen)
            .padding(.vertical, 12)
            .fondoBarraInferior()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    guardandoEnLista = true
                } label: {
                    Image(systemName: (restaurante.listas ?? []).isEmpty ? "bookmark" : "bookmark.fill")
                }
                .accessibilityLabel(Text("Guardar en una lista", bundle: .module))
            }
        }
        .sheet(isPresented: $guardandoEnLista) {
            SelectorListasView(restaurante: restaurante)
        }
        .sheet(isPresented: $nuevaVisita) {
            NavigationStack {
                FichaRapidaView(modelo: FichaRapidaModelo(restaurante: restaurante))
            }
        }
    }

    // MARK: Vistas

    private func enlace<Contenido: View>(_ visita: Visita, @ViewBuilder etiqueta: () -> Contenido) -> some View {
        let id = visita.id
        return NavigationLink {
            LecturaVisitaView(visitaID: id)
        } label: {
            etiqueta()
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Leer la visita", bundle: .module))
    }

    /// Mapa del sitio con el pin y un botón para abrir la ruta en Apple Maps.
    private func mapaCabecera(latitud: Double, longitud: Double) -> some View {
        let coordenada = CLLocationCoordinate2D(latitude: latitud, longitude: longitud)
        return Button {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: coordenada))
            item.name = restaurante.nombre
            _ = item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
        } label: {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordenada, latitudinalMeters: 450, longitudinalMeters: 450))) {
                Marker(restaurante.nombre, coordinate: coordenada)
                    .tint(Color.ricoTomate)
            }
            .mapStyle(.standard(pointsOfInterest: .excluding([.restaurant, .cafe, .bakery, .brewery, .winery, .foodMarket])))
            .allowsHitTesting(false)
            .overlay(alignment: .bottomTrailing) {
                Label { Text("Cómo llegar", bundle: .module) } icon: { Image(systemName: "arrow.triangle.turn.up.right.diamond.fill") }
                    .font(.rico(.footnote, peso: .heavy))
                    // Secundario: la acción tomate de la ficha es «Nueva visita».
                    .foregroundStyle(Color.ricoTinta)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.ricoSuperficie, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.ricoLinea))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .padding(12)
            }
            .frame(height: 170)
            .superficieTarjeta(radio: 18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Cómo llegar a \(restaurante.nombre) en Apple Maps", bundle: .module))
    }

    private func cifras(_ resumen: ResumenRestaurante) -> some View {
        let disposicion = tamano.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return disposicion {
            cifra(
                valor: Text(verbatim: "\(resumen.visitas.count)"),
                etiqueta: resumen.visitas.count == 1 ? Text("visita", bundle: .module) : Text("visitas", bundle: .module)
            )
            cifra(valor: Text(verbatim: resumen.notaMedia.map(NotaTexto.texto) ?? "–"), etiqueta: Text("nota media", bundle: .module))
            if let importe = resumen.gastoMedioPorPersona {
                cifra(valor: Text(verbatim: importe.textoMoneda), etiqueta: Text("por persona", bundle: .module))
            }
        }
    }

    private func cifra(valor: Text, etiqueta: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            valor
                .font(.rico(.title2, peso: .black))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            etiqueta
                .font(.rico(.caption, peso: .bold))
                .foregroundStyle(Color.ricoSecundario)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .superficieTarjeta(radio: 16)
        .accessibilityElement(children: .combine)
    }

    private func filaPlato(_ plato: PlatoResumido) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(plato.nombre)
                    .font(.rico(.body, peso: .heavy))
                Text("^[\(plato.veces) vez](inflect: true)", bundle: .module)
                    .font(.rico(.caption, peso: .bold))
                    .foregroundStyle(Color.ricoSecundario)
            }
            Spacer()
            if let valoracion = plato.ultimaValoracion {
                EtiquetaValoracion(valoracion: valoracion)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func filaVisita(_ visita: Visita) -> some View {
        HStack {
            Text(FormatoFecha.corta(visita.fecha))
                .font(.rico(.subheadline, peso: .bold))
            Spacer()
            if let estrellas = visita.estrellas { NotaCompacta(nota: estrellas) }
            if let importe = visita.importe {
                Text(importe.textoMoneda)
                    .font(.rico(.subheadline, peso: .semibold))
                    .foregroundStyle(Color.ricoSecundario)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.ricoSecundario)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Medidas.toqueMinimo)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct EtiquetaValoracion: View {
    let valoracion: ValoracionPlato

    var body: some View {
        texto
            .font(.rico(.caption, peso: .heavy))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(primerPlano)
            .background(fondo, in: Capsule())
    }

    private var texto: Text {
        switch valoracion {
        case .encanto: Text("Me encantó", bundle: .module)
        case .bien: Text("Bien", bundle: .module)
        case .noRepetiria: Text("No repetiría", bundle: .module)
        }
    }

    private var primerPlano: Color {
        switch valoracion {
        case .encanto: .ricoVerde
        case .bien: .ricoTinta
        case .noRepetiria: .ricoTomateTexto
        }
    }

    private var fondo: Color {
        switch valoracion {
        case .encanto: .ricoVerdeSuave
        case .bien: .ricoSuperficieHundida
        case .noRepetiria: .ricoTomateSuave
        }
    }
}
