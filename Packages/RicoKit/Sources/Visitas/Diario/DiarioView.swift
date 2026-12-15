import SwiftUI
import SwiftData
import DesignSystem
import Modelos
import RicoCore

/// Línea de tiempo: todas las visitas valoradas, de la más reciente a la más antigua.
public struct DiarioView<Cabecera: View>: View {
    @Query(
        filter: #Predicate<Visita> { $0.estadoRaw == "valorada" },
        sort: \Visita.fecha,
        order: .reverse
    )
    private var visitas: [Visita]

    @State private var busqueda = ""
    @State private var mostrandoAlta = false

    private let alAbrirCuenta: (() -> Void)?
    private let cabecera: Cabecera

    /// - Parameters:
    ///   - alAbrirCuenta: si se pasa, aparece el botón de cuenta arriba a la derecha.
    ///   - cabecera: lo que va encima de las visitas (el aviso de pendientes).
    public init(alAbrirCuenta: (() -> Void)? = nil, @ViewBuilder cabecera: () -> Cabecera) {
        self.alAbrirCuenta = alAbrirCuenta
        self.cabecera = cabecera()
    }

    public var body: some View {
        let secciones = AgrupadorDiario.secciones(AgrupadorDiario.filtrar(visitas, busqueda: busqueda))
        return NavigationStack {
            ScrollView {
                // Sin línea de «Este mes»: el título de la sección ya lo dice y las cifras están en Resumen.
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(secciones, id: \.titulo) { seccion in
                        TituloSeccion(Text(seccion.titulo))
                            .padding(.top, 8)
                        ForEach(seccion.visitas) { visita in
                            NavigationLink(value: visita.id) {
                                TarjetaVisitaView(visita: visita, busqueda: busqueda)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, Medidas.margen)
                .padding(.bottom, 100)
            }
            .background(Color.ricoFondo)
            .overlay {
                if visitas.isEmpty {
                    vacio
                } else if secciones.isEmpty {
                    EstadoVacio(
                        simbolo: "magnifyingglass",
                        titulo: Text("Nada con «\(busqueda)»", bundle: .module),
                        texto: Text("Prueba con otro sitio, ciudad o plato.", bundle: .module)
                    )
                }
            }
            .overlay(alignment: .bottomTrailing) { botonAnadir }
            .cabeceraRaiz(
                CabeceraRaiz(Text("Diario", bundle: .module)) {
                    if let alAbrirCuenta {
                        BotonCabecera(
                            simbolo: "person.crop.circle",
                            etiqueta: Text("Tu cuenta", bundle: .module),
                            accion: alAbrirCuenta
                        )
                    }
                } debajo: {
                    VStack(alignment: .leading, spacing: 10) {
                        CampoBusqueda(
                            texto: $busqueda,
                            ejemplo: Text("Sitio, ciudad, plato o nota", bundle: .module)
                        )
                        if busqueda.isEmpty {
                            cabecera
                        }
                    }
                }
            )
            .navigationDestination(for: Restaurante.self) { restaurante in
                FichaRestauranteView(restaurante: restaurante)
            }
            .navigationDestination(for: UUID.self) { id in
                LecturaVisitaView(visitaID: id, mostrarRestaurante: true)
            }
            .sheet(isPresented: $mostrandoAlta) {
                AltaManualView()
            }
        }
    }

    // MARK: Vistas

    private var vacio: some View {
        EstadoVacio(
            marca: Text("Tu diario está vacío", bundle: .module),
            texto: Text("Pulsa + para guardar el primer sitio donde has comido.", bundle: .module)
        )
    }

    private var botonAnadir: some View {
        BotonFlotante(simbolo: "plus", etiqueta: Text("Añadir visita", bundle: .module)) {
            mostrandoAlta = true
        }
        .padding(.trailing, Medidas.margen)
        .padding(.bottom, 16)
    }
}

public extension DiarioView where Cabecera == EmptyView {
    init(alAbrirCuenta: (() -> Void)? = nil) {
        self.init(alAbrirCuenta: alAbrirCuenta) { EmptyView() }
    }
}

/// Tarjeta de una visita en el diario.
struct TarjetaVisitaView: View {
    let visita: Visita
    let busqueda: String
    @Environment(\.dynamicTypeSize) private var tamano

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let foto = visita.fotosOrdenadas.first?.miniatura {
                ImagenVisita(miniatura: foto, semilla: visita.id.semilla)
                    .frame(height: 120)
                    .frame(maxWidth: .infinity)
                    .clipped()
            }

            VStack(alignment: .leading, spacing: 8) {
                let fila = tamano.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                fila {
                    Text(visita.restaurante?.nombre ?? String(localized: "Visita", bundle: .module))
                        .font(.rico(.headline, peso: .heavy))
                        .foregroundStyle(Color.ricoTinta)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let estrellas = visita.estrellas {
                        NotaCompacta(nota: estrellas)
                            .foregroundStyle(Color.ricoTinta)
                    }
                }
                if let plato = AgrupadorDiario.platoDestacado(visita, busqueda: busqueda) {
                    fila {
                        Text(plato.nombre)
                            .font(.rico(.subheadline, peso: .semibold))
                            .foregroundStyle(Color.ricoTinta)
                        if let valoracion = plato.valoracion { EtiquetaValoracion(valoracion: valoracion) }
                    }
                } else if let nota = visita.resena?.nilSiVacio {
                    Text(AgrupadorDiario.fragmento(nota, busqueda: busqueda))
                        .font(.rico(.subheadline, peso: .semibold))
                        .foregroundStyle(Color.ricoTinta)
                        .lineLimit(busqueda.recortado.isEmpty && !tamano.isAccessibilitySize ? 2 : nil)
                }
                fila {
                    Text(detalle)
                        .font(.rico(.footnote, peso: .semibold))
                        .foregroundStyle(Color.ricoSecundario)
                    if let volveria = visita.volveria, volveria != .quiza {
                        PastillaVolveria(volveria: volveria)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .superficieTarjeta()
        .accessibilityElement(children: .combine)
    }

    private var detalle: String {
        var partes = [FormatoFecha.corta(visita.fecha)]
        if let ciudad = visita.restaurante?.ciudad { partes.append(ciudad) }
        if let importe = visita.importe {
            partes.append(String(localized: "Pagaste \(importe.textoMoneda)", bundle: .module))
        }
        return partes.joined(separator: " · ")
    }
}

/// «Volvería» en verde o «No volvería» en tomate suave: lo que más ayuda a decidir si repites.
struct PastillaVolveria: View {
    let volveria: Volveria

    var body: some View {
        texto
            .font(.rico(.caption, peso: .heavy))
            .foregroundStyle(volveria == .no ? Color.ricoTomateTexto : Color.ricoVerde)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(volveria == .no ? Color.ricoTomateSuave : Color.ricoVerdeSuave, in: Capsule())
    }

    private var texto: Text {
        switch volveria {
        case .no: Text("No volvería", bundle: .module)
        case .quiza: Text("Quizá volvería", bundle: .module)
        case .si: Text("Volvería", bundle: .module)
        }
    }
}
