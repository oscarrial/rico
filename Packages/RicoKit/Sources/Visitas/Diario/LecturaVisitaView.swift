import SwiftUI
import UIKit
import SwiftData
import DesignSystem
import Modelos
import RicoCore
import Sincronizacion

/// Una visita concreta. Abrir un recuerdo no inicia una edición ni solicita permisos.
public struct LecturaVisitaView: View {
    @Environment(\.dismiss) private var cerrar
    @Environment(\.modelContext) private var contexto
    @Query private var visitas: [Visita]
    @State private var edicion = false
    @State private var confirmarBorrado = false
    @State private var errorBorrado = false
    @State private var seleccion: Foto?
    private let mostrarRestaurante: Bool

    public init(visitaID: UUID, mostrarRestaurante: Bool = false) {
        self.mostrarRestaurante = mostrarRestaurante
        _visitas = Query(filter: #Predicate<Visita> { $0.id == visitaID && $0.estadoRaw == "valorada" })
    }

    public var body: some View {
        Group {
            if let visita = visitas.first {
                contenido(visita)
            } else {
                EstadoVacio(simbolo: "book.closed", titulo: Text("Esta visita ya no está en tu diario", bundle: .module))
            }
        }
        .background(Color.ricoFondo)
        .navigationTitle(Text("Tu visita", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func contenido(_ visita: Visita) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                cabecera(visita)
                if !visita.fotosOrdenadas.isEmpty { fotos(visita.fotosOrdenadas) }
                if let nota = visita.resena?.nilSiVacio {
                    Text(nota)
                        .font(.rico(.body, peso: .semibold))
                        .textSelection(.enabled)
                }
                if !visita.platosOrdenados.isEmpty {
                    TituloSeccion(Text("Lo que pediste", bundle: .module))
                    ForEach(visita.platosOrdenados) { plato in
                        ViewThatFits(in: .horizontal) {
                            HStack { contenidoPlato(plato) }.fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading) { contenidoPlato(plato) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let importe = visita.importe {
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Pagaste \(importe.textoMoneda)", bundle: .module)
                                .font(.rico(.headline, peso: .heavy))
                            if let parte = visita.importePorPersona, visita.pagueTodo {
                                Text("\(visita.comensales) personas · \(parte.textoMoneda) por persona", bundle: .module)
                                    .font(.rico(.subheadline, peso: .semibold))
                            } else if !visita.pagueTodo {
                                Text("Pagaste tu parte", bundle: .module)
                                    .font(.rico(.subheadline, peso: .semibold))
                            }
                        }
                    }
                }
                if mostrarRestaurante, let sitio = visita.restaurante {
                    NavigationLink(value: sitio) {
                        Text("Ver restaurante y visitas", bundle: .module)
                    }
                    .buttonStyle(.ricoSecundario)
                }
                Button(role: .destructive) { confirmarBorrado = true } label: {
                    Text("Borrar visita", bundle: .module)
                        .font(.rico(.subheadline, peso: .bold))
                        .frame(maxWidth: .infinity, minHeight: Medidas.toqueMinimo)
                }
                .foregroundStyle(Color.ricoTomateTexto)
            }
            .foregroundStyle(Color.ricoTinta)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Medidas.margen)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { edicion = true } label: { Text("Editar", bundle: .module) }
            }
        }
        .sheet(isPresented: $edicion) {
            NavigationStack { FichaRapidaView(modelo: FichaRapidaModelo(visita: visita)) }
        }
        .sheet(item: $seleccion) { foto in
            FotoAmpliada(foto: foto)
        }
        .confirmationDialog(Text("¿Borrar esta visita?", bundle: .module), isPresented: $confirmarBorrado, titleVisibility: .visible) {
            Button(role: .destructive) {
                do {
                    try contexto.borrarVisita(visita)
                    cerrar()
                } catch {
                    errorBorrado = true
                }
            } label: {
                Text("Borrar visita", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("Cancelar", bundle: .module) }
        } message: {
            Text("También se borrarán los platos, las notas y las fotos de esta visita en Rico. Las demás visitas y las fotos de tu carrete se conservarán.", bundle: .module)
        }
        .alert(Text("No se pudo borrar la visita", bundle: .module), isPresented: $errorBorrado) {
            Button {} label: { Text("Cerrar", bundle: .module) }
        } message: {
            Text("La visita sigue en tu diario. Vuelve a intentarlo.", bundle: .module)
        }
    }

    private func cabecera(_ visita: Visita) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let sitio = visita.restaurante {
                Text(sitio.nombre)
                    .font(.rico(.title, peso: .black))
                    .accessibilityAddTraits(.isHeader)
                if let ciudad = sitio.ciudad {
                    Text(ciudad).font(.rico(.subheadline, peso: .semibold))
                }
            }
            Text(visita.fecha, format: .dateTime.day().month().year().hour().minute())
                .font(.rico(.footnote, peso: .semibold))
                .foregroundStyle(Color.ricoSecundario)
            if let estrellas = visita.estrellas { NotaCompacta(nota: estrellas) }
            if let volveria = visita.volveria { PastillaVolveria(volveria: volveria) }
        }
    }

    @ViewBuilder
    private func contenidoPlato(_ plato: Plato) -> some View {
        Text(plato.nombre).font(.rico(.body, peso: .bold))
        if let nota = plato.valoracion { EtiquetaValoracion(valoracion: nota) }
    }

    private func fotos(_ fotos: [Foto]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(Array(fotos.enumerated()), id: \.element.id) { indice, foto in
                    Button { seleccion = foto } label: {
                        ImagenVisita(miniatura: foto.miniatura, semilla: foto.id.semilla)
                            .frame(width: 200, height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: Medidas.radioControl))
                    }
                    .accessibilityLabel(Text("Ampliar foto \(indice + 1) de \(fotos.count)", bundle: .module))
                }
            }
        }
    }
}

private struct FotoAmpliada: View {
    @Environment(\.dismiss) private var cerrar
    @Environment(Sincronizador.self) private var sincronizador: Sincronizador?
    let foto: Foto
    @State private var cargando = false
    @State private var imagen: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let imagen {
                    Image(uiImage: imagen)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(Text("Foto de la visita", bundle: .module))
                }
                if cargando {
                    ProgressView { Text("Cargando foto…", bundle: .module) }
                } else if foto.datos == nil || imagen == nil {
                    Text("No se pudo cargar la foto completa.", bundle: .module)
                    Button { Task { await cargar() } } label: { Text("Reintentar", bundle: .module) }
                        .buttonStyle(.ricoSecundario)
                }
            }
            .padding(.horizontal, Medidas.margen)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.ricoFondo)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { cerrar() } label: { Text("Cerrar", bundle: .module) }
                }
            }
            .task { await cargar() }
        }
    }

    private func cargar() async {
        guard !cargando else { return }
        cargando = true
        defer { cargando = false }
        if foto.datos == nil {
            if let miniatura = foto.miniatura { imagen = UIImage(data: miniatura) }
            await sincronizador?.bajarImagenCompleta(de: foto)
        }
        guard !Task.isCancelled, !foto.isDeleted, let datos = foto.datos else { return }
        imagen = await UIImage(data: datos)?.byPreparingForDisplay()
    }
}

public extension ModelContext {
    /// El borrado en cascada se limita a platos y fotos. Conserva el sitio y sus listas.
    @MainActor
    func borrarVisita(_ visita: Visita) throws {
        if let pago = visita.pago { delete(pago) }
        delete(visita)
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
