import SwiftUI
import SwiftData
import PhotosUI
import DesignSystem
import Modelos
import RicoCore

/// Ficha rápida de valoración: se completa con una mano en menos de 20 segundos.
public struct FichaRapidaView: View {
    @Environment(\.modelContext) private var contexto
    @Environment(\.dismiss) private var cerrar
    @Environment(\.esPremium) private var esPremium
    @Environment(\.pedirPremium) private var pedirPremium

    @State private var modelo: FichaRapidaModelo
    @State private var seleccionFotos: [PhotosPickerItem] = []
    @State private var sugeridas: [FotoCarrete] = []
    @State private var mostrarErrorGuardar = false
    @State private var detalles = false
    @State private var preguntarLista = false
    @State private var importando = 0
    @State private var errorFoto = false
    @Query(filter: #Predicate<Lista> { $0.tipoRaw == "quieroProbar" })
    private var listasPorProbar: [Lista]
    @FocusState private var campoActivo: Campo?

    private let sugeridor: any SugeridorFotos
    private let alCambiarSitio: (() -> Void)?
    private let alDescartar: (() -> Void)?
    private let alGuardar: (Visita) -> Void

    enum Campo: Hashable {
        case importe
        case plato(UUID)
        case notas
    }

    public init(
        modelo: FichaRapidaModelo,
        sugeridor: any SugeridorFotos = SugeridorFotosCarrete(),
        alGuardar: @escaping (Visita) -> Void = { _ in }
    ) {
        self.init(modelo: modelo, sugeridor: sugeridor, alCambiarSitio: nil, alGuardar: alGuardar)
    }

    public init(
        modelo: FichaRapidaModelo,
        sugeridor: any SugeridorFotos = SugeridorFotosCarrete(),
        alCambiarSitio: (() -> Void)?,
        alDescartar: (() -> Void)? = nil,
        alGuardar: @escaping (Visita) -> Void = { _ in }
    ) {
        _modelo = State(initialValue: modelo)
        self.sugeridor = sugeridor
        self.alCambiarSitio = alCambiarSitio
        self.alDescartar = alDescartar
        self.alGuardar = alGuardar
        _detalles = State(initialValue: modelo.esEdicion)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cabecera
                notaEstrellas
                if detalles || !modelo.importeTexto.isEmpty || campoActivo == .importe { tarjetaImporte }
                volverias
                Button {
                    campoActivo = nil
                    detalles.toggle()
                } label: {
                    HStack {
                        if detalles {
                            Text("Ocultar detalles", bundle: .module)
                        } else {
                            Text("Añadir detalles", bundle: .module)
                        }
                        Spacer()
                        Image(systemName: detalles ? "chevron.up" : "chevron.down")
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Medidas.toqueMinimo)
                    .contentShape(Rectangle())
                }
                .font(.rico(.body, peso: .heavy))
                .foregroundStyle(Color.ricoTinta)
                .accessibilityHint(Text("Importe, reparto, platos, fotos y notas", bundle: .module))
                if detalles {
                    seccionPlatos
                    seccionFotos
                        .task(id: ContextoFoto(fecha: modelo.fecha, latitud: modelo.latitud, longitud: modelo.longitud)) {
                            await cargarSugeridas()
                        }
                    seccionNotas
                }
                if let alDescartar {
                    Button(action: alDescartar) {
                        Text("Esta vez no", bundle: .module)
                            .font(.rico(.subheadline, peso: .bold))
                            .foregroundStyle(Color.ricoSecundario)
                            .frame(maxWidth: .infinity, minHeight: Medidas.toqueMinimo)
                    }
                }
            }
            .padding(.horizontal, Medidas.margen)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ricoFondo)
        .safeAreaInset(edge: .bottom) { barraGuardar }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { cerrar() } label: { Text("Cancelar", bundle: .module) }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button { campoActivo = nil } label: { Text("Listo", bundle: .module) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: esPremium, initial: true) { _, premium in
            modelo.limiteFotos = premium ? nil : LimitesGratis.fotosPorVisita
        }
        .onChange(of: seleccionFotos) { _, nuevas in
            guard !nuevas.isEmpty else { return }
            importando += 1
            Task {
                await anadirDelSelector(nuevas)
                importando -= 1
            }
        }
        .confirmationDialog(Text("¿Quitar este sitio de «Quiero probar»?", bundle: .module), isPresented: $preguntarLista, titleVisibility: .visible) {
            Button { guardar(quitarDeLista: true) } label: { Text("Guardar visita y quitarlo", bundle: .module) }
            Button { guardar(quitarDeLista: false) } label: { Text("Guardar visita y mantenerlo", bundle: .module) }
            Button(role: .cancel) {} label: { Text("Cancelar", bundle: .module) }
        }
        .alert(Text("No se pudo añadir una foto", bundle: .module), isPresented: $errorFoto) {
            Button {} label: { Text("Cerrar", bundle: .module) }
        } message: {
            Text("Comprueba la conexión o elige otra foto.", bundle: .module)
        }
        .alert(Text("No se pudo guardar la visita", bundle: .module), isPresented: $mostrarErrorGuardar) {
            Button { } label: { Text("Cerrar", bundle: .module) }
        } message: {
            Text("Tus cambios siguen en esta ficha. Vuelve a intentarlo.", bundle: .module)
        }
        .permitePedirPremium()
    }

    // MARK: Secciones

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(modelo.nombreRestaurante)
                .font(.rico(.largeTitle, peso: .black))
                .foregroundStyle(Color.ricoTinta)
                .accessibilityAddTraits(.isHeader)
            if let lugar = modelo.lugarTexto {
                Text(lugar)
                    .font(.rico(.subheadline, peso: .semibold))
                    .foregroundStyle(Color.ricoSecundario)
            }
            if let alCambiarSitio {
                Button(action: alCambiarSitio) {
                    Text("Cambiar sitio", bundle: .module)
                        .font(.rico(.subheadline, peso: .heavy))
                        .frame(minHeight: Medidas.toqueMinimo)
                }
            }
            if modelo.esManual {
                DatePicker(selection: $modelo.fecha, in: ...Date.now) {
                    Text("Fecha", bundle: .module)
                }
                .datePickerStyle(.compact)
                .font(.rico(.subheadline, peso: .semibold))
                .tint(.ricoTomate)
                .padding(.top, 6)
            } else {
                Text(modelo.fecha, format: .dateTime.day().month().year().hour().minute())
                    .font(.rico(.footnote, peso: .semibold))
                    .foregroundStyle(Color.ricoSecundario)
            }
        }
    }

    private var notaEstrellas: some View {
        VStack(spacing: 4) {
            SelectorEstrellas(nota: $modelo.estrellas)
            Group {
                if modelo.estrellas > 0 {
                    Text("\(NotaTexto.texto(modelo.estrellas)) de 5", bundle: .module)
                } else {
                    Text("¿Qué tal estuvo?", bundle: .module)
                }
            }
            .font(.rico(.subheadline, peso: .bold))
            .foregroundStyle(Color.ricoSecundario)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private var tarjetaImporte: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lo que pagaste", bundle: .module)
                        .font(.rico(.footnote, peso: .bold))
                        .foregroundStyle(Color.ricoSecundario)
                    HStack(alignment: .center, spacing: 4) {
                        TextField(text: $modelo.importeTexto, prompt: Text("0,00", bundle: .module)) {
                            Text("Importe", bundle: .module)
                        }
                        .keyboardType(.decimalPad)
                        .focused($campoActivo, equals: .importe)
                        .font(.rico(.title, peso: .black))
                        Picker(selection: $modelo.divisa) {
                            ForEach(divisas, id: \.self) { codigo in
                                Text(verbatim: codigo).tag(codigo)
                            }
                        } label: {
                            Text("Moneda", bundle: .module)
                        }
                        .pickerStyle(.menu)
                        .frame(minHeight: Medidas.toqueMinimo)
                    }
                    if modelo.importeInvalido {
                        Text("Revisa el importe o deja el campo vacío.", bundle: .module)
                            .font(.rico(.footnote, peso: .semibold))
                            .foregroundStyle(Color.ricoTomateTexto)
                    }
                }
                if detalles, modelo.importe != nil {
                    reparto
                }
                if let porPersona = modelo.textoPorPersona {
                    Text("\(porPersona) por persona", bundle: .module)
                        .font(.rico(.subheadline, peso: .bold))
                        .foregroundStyle(Color.ricoSecundario)
                }
            }
        }
    }

    private var divisas: [String] {
        let comunes = ["EUR", "USD", "GBP"]
        return comunes.contains(modelo.divisa) ? comunes : comunes + [modelo.divisa]
    }

    private enum Reparto: Hashable { case mesa, parte }

    private var reparto: some View {
        let seleccion = Binding<Reparto?>(
            get: {
                if !modelo.pagueTodo { return .parte }
                return modelo.comensales > 1 ? .mesa : nil
            },
            set: { opcion in
                modelo.pagueTodo = opcion != .parte
                modelo.comensales = opcion == .mesa ? max(2, modelo.comensales) : 1
            }
        )
        return VStack(alignment: .leading, spacing: 10) {
            Text("Reparto (opcional)", bundle: .module)
                .font(.rico(.footnote, peso: .bold))
                .foregroundStyle(Color.ricoSecundario)
            Pastillas(opciones: [
                (Reparto.mesa, Text("Pagué todo", bundle: .module)),
                (Reparto.parte, Text("Mi parte", bundle: .module))
            ], seleccion: seleccion)
            if seleccion.wrappedValue == .mesa {
                Stepper(value: $modelo.comensales, in: 2...30) {
                    Text("^[\(modelo.comensales) comensal](inflect: true)", bundle: .module)
                        .font(.rico(.body, peso: .bold))
                }
            }
        }
    }

    private var volverias: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("¿Volverías?", bundle: .module)
                .font(.rico(.headline, peso: .heavy))
                .accessibilityAddTraits(.isHeader)
            Pastillas(
                opciones: [
                    (Volveria.si, Text("Sí", bundle: .module)),
                    (Volveria.quiza, Text("Quizá", bundle: .module)),
                    (Volveria.no, Text("No", bundle: .module))
                ],
                seleccion: $modelo.volveria
            )
        }
    }

    private var seccionPlatos: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Platos", bundle: .module)
                    .font(.rico(.headline, peso: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    modelo.anadirPlato()
                    campoActivo = modelo.platos.last.map { .plato($0.id) }
                } label: {
                    Label { Text("Añadir plato", bundle: .module) } icon: { Image(systemName: "plus") }
                        .font(.rico(.subheadline, peso: .heavy))
                }
                .frame(minHeight: Medidas.toqueMinimo)
            }

            ForEach($modelo.platos) { $plato in
                Tarjeta {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            TextField(text: $plato.nombre, prompt: Text("Nombre del plato", bundle: .module)) {
                                Text("Plato", bundle: .module)
                            }
                            .font(.rico(.body, peso: .bold))
                            .focused($campoActivo, equals: .plato(plato.id))
                            .submitLabel(.done)
                            Button {
                                modelo.quitarPlato(plato.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.ricoSecundario)
                                    .frame(minWidth: Medidas.toqueMinimo, minHeight: Medidas.toqueMinimo)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Quitar plato", bundle: .module))
                        }
                        Pastillas(
                            opciones: [
                                (ValoracionPlato.encanto, Text("Me encantó", bundle: .module)),
                                (ValoracionPlato.bien, Text("Bien", bundle: .module)),
                                (ValoracionPlato.noRepetiria, Text("No repetiría", bundle: .module))
                            ],
                            seleccion: $plato.valoracion
                        )
                    }
                }
            }
        }
    }

    private var seccionFotos: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Fotos", bundle: .module)
                    .font(.rico(.headline, peso: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // Solo cuando queda una foto o ninguna: antes, el contador es ruido.
                if let limite = modelo.limiteFotos, modelo.fotos.count >= limite - 1 {
                    Text("\(modelo.fotos.count) de \(limite)", bundle: .module)
                        .font(.rico(.footnote, peso: .bold))
                        .foregroundStyle(Color.ricoSecundario)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(modelo.fotos) { foto in
                    miniatura(foto.miniatura)
                        .overlay(alignment: .topTrailing) {
                            Button {
                                modelo.quitarFoto(foto.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.6))
                                    .font(.title3)
                                    .frame(minWidth: Medidas.toqueMinimo, minHeight: Medidas.toqueMinimo)
                            }
                            .accessibilityLabel(Text("Quitar foto", bundle: .module))
                        }
                }
                if modelo.admiteFotos {
                    PhotosPicker(selection: $seleccionFotos, maxSelectionCount: modelo.fotosRestantes, matching: .images, photoLibrary: .shared()) {
                        RoundedRectangle(cornerRadius: Medidas.radioControl)
                            .strokeBorder(Color.ricoLinea, style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                            .frame(height: 100)
                            .overlay {
                                Image(systemName: "photo.badge.plus")
                                    .font(.title2)
                                    .foregroundStyle(Color.ricoSecundario)
                            }
                    }
                    .accessibilityLabel(Text("Añadir foto", bundle: .module))
                    .disabled(importando > 0)
                }
            }

            if importando > 0 { ProgressView { Text("Preparando fotos…", bundle: .module) } }
            sugerencias.disabled(importando > 0)

            if !modelo.admiteFotos {
                Button {
                    pedirPremium()
                } label: {
                    Label { Text("Con Rico Premium, fotos sin límite en cada visita.", bundle: .module) } icon: { Image(systemName: "photo.on.rectangle") }
                        .font(.rico(.footnote, peso: .bold))
                        .frame(minHeight: Medidas.toqueMinimo, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private var sugerencias: some View {
        let pendientes = sugeridas.filter { !modelo.contiene(fotoDelCarrete: $0.id) }
        if !pendientes.isEmpty, modelo.admiteFotos {
            VStack(alignment: .leading, spacing: 6) {
                Text("Fotos de esas horas", bundle: .module)
                    .font(.rico(.footnote, peso: .bold))
                    .foregroundStyle(Color.ricoSecundario)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendientes) { foto in
                            Button {
                                importando += 1
                                Task {
                                    await anadirSugerida(foto)
                                    importando -= 1
                                }
                            } label: {
                                miniatura(foto.miniatura)
                                    .frame(width: 84, height: 84)
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "plus.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(Color.ricoSobreTomate, Color.ricoTomate)
                                            .font(.title3)
                                            .padding(4)
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Añadir foto de las \(foto.fecha.formatted(date: .omitted, time: .shortened))", bundle: .module))
                        }
                    }
                }
            }
        } else if sugeridor.permisoSinPedir, modelo.admiteFotos {
            Button {
                Task {
                    if await sugeridor.pedirPermiso() { await cargarSugeridas() }
                }
            } label: {
                Label { Text("Ver fotos de esas horas", bundle: .module) } icon: { Image(systemName: "photo.on.rectangle") }
                    .font(.rico(.subheadline, peso: .heavy))
            }
            .frame(minHeight: Medidas.toqueMinimo)
        }
    }

    private var seccionNotas: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notas", bundle: .module)
                .font(.rico(.headline, peso: .heavy))
                .accessibilityAddTraits(.isHeader)
            TextField(text: $modelo.notas, prompt: Text("¿Qué destacarías?", bundle: .module), axis: .vertical) {
                Text("Notas", bundle: .module)
            }
            .lineLimit(3...8)
            .focused($campoActivo, equals: .notas)
            .padding(12)
            .background(Color.ricoSuperficie, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.ricoLinea))
        }
    }

    private var barraGuardar: some View {
        Button {
            campoActivo = nil
            if modelo.estaPorProbar(en: listasPorProbar) {
                preguntarLista = true
            } else {
                guardar(quitarDeLista: false)
            }
        } label: {
            Text("Guardar visita", bundle: .module)
        }
        .buttonStyle(.ricoPrincipal)
        .disabled(!modelo.puedeGuardar || importando > 0)
        .padding(.horizontal, Medidas.margen)
        .padding(.vertical, 12)
        .fondoBarraInferior()
    }

    private func miniatura(_ datos: Data) -> some View {
        Color.ricoSuperficieHundida
            .frame(height: 100)
            .overlay {
                ImagenVisita(miniatura: datos, semilla: 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: Medidas.radioControl))
            .accessibilityHidden(true)
    }

    // MARK: Acciones

    private func guardar(quitarDeLista: Bool) {
        do {
            let visita = try modelo.guardar(en: contexto, quitarDeQuieroProbar: quitarDeLista)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            alGuardar(visita)
            cerrar()
        } catch {
            Registro.datos.error("No se pudo guardar la visita: \(String(describing: error), privacy: .private)")
            mostrarErrorGuardar = true
        }
    }

    private struct ContextoFoto: Equatable {
        let fecha: Date
        let latitud: Double?
        let longitud: Double?
    }

    private func cargarSugeridas() async {
        sugeridas = []
        guard sugeridor.permisoConcedido else { return }
        let fecha = modelo.fecha
        let desde = modelo.fecha.addingTimeInterval(-3 * 3600)
        let hasta = modelo.fecha.addingTimeInterval(3 * 3600)
        let fotos = await sugeridor.fotos(desde: desde, hasta: hasta, latitud: modelo.latitud, longitud: modelo.longitud)
        guard !Task.isCancelled, fecha == modelo.fecha else { return }
        sugeridas = fotos
    }

    private func anadirSugerida(_ foto: FotoCarrete) async {
        guard let datos = await sugeridor.datosCompletos(id: foto.id),
              let procesada = await ProcesadorFotos.procesarEnSegundoPlano(datos) else {
            Registro.fotos.notice("No se pudo cargar o procesar la foto sugerida \(foto.id, privacy: .private)")
            errorFoto = true
            return
        }
        modelo.anadirFoto(BorradorFoto(
            miniatura: procesada.miniatura,
            datos: procesada.datos,
            fecha: foto.fecha,
            identificadorCarrete: foto.id
        ))
    }

    private func anadirDelSelector(_ elementos: [PhotosPickerItem]) async {
        guard !elementos.isEmpty else { return }
        for elemento in elementos {
            guard let datos = try? await elemento.loadTransferable(type: Data.self),
                  let procesada = await ProcesadorFotos.procesarEnSegundoPlano(datos) else {
                Registro.fotos.notice("No se pudo cargar o procesar una foto del selector \(elemento.itemIdentifier ?? "sin id", privacy: .private)")
                errorFoto = true
                continue
            }
            modelo.anadirFoto(BorradorFoto(
                miniatura: procesada.miniatura,
                datos: procesada.datos,
                fecha: elemento.itemIdentifier.flatMap(SugeridorFotosCarrete.fechaDeCreacion) ?? .now,
                identificadorCarrete: elemento.itemIdentifier
            ))
        }
        seleccionFotos = []
    }
}
