import SwiftUI
import DesignSystem

/// Ejemplo desechable. No accede a SwiftData, a la cuenta ni a los permisos del teléfono.
public struct EjemploValoracion: View {
    @Environment(\.dismiss) private var cerrar
    @State private var nota = 0.0
    @State private var mostrandoResultado = false

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    SimboloRico()
                        .frame(width: 68, height: 68)
                        .accessibilityHidden(true)
                    Group {
                        if mostrandoResultado {
                            Text("Así lo recordarás", bundle: .module)
                        } else {
                            Text("¿Qué tal la comida?", bundle: .module)
                        }
                    }
                    .font(.rico(.title, peso: .black))
                    .accessibilityAddTraits(.isHeader)
                    Tarjeta {
                        VStack(spacing: 14) {
                            Text(verbatim: "Taberna O Grelo")
                                .font(.rico(.title2, peso: .heavy))
                            Text(verbatim: "Vigo")
                                .foregroundStyle(Color.ricoSecundario)
                            if mostrandoResultado {
                                EstrellasView(nota: nota, tamano: 24)
                            } else {
                                SelectorEstrellas(nota: $nota, tamano: 32)
                            }
                            if nota == 0 {
                                Text("Toca una estrella para puntuar.", bundle: .module)
                            } else {
                                Text("\(NotaTexto.texto(nota)) de 5", bundle: .module)
                            }
                            Divider()
                            Text("Filloas", bundle: .module)
                                .font(.rico(.headline, peso: .heavy))
                            Text("Pídelas para compartir.", bundle: .module)
                                .foregroundStyle(Color.ricoSecundario)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Text("Es un ejemplo. Al cerrar se descarta la valoración.", bundle: .module)
                        .font(.rico(.footnote, peso: .semibold))
                        .foregroundStyle(Color.ricoSecundario)
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.ricoTinta)
                .font(.rico(.body, peso: .semibold))
                .padding(Medidas.margen)
            }
            .background(Color.ricoFondo)
            .navigationTitle(Text("Visita de ejemplo", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Text("Cerrar", bundle: .module) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if mostrandoResultado { cerrar() } else { mostrandoResultado = true }
                } label: {
                    if mostrandoResultado {
                        Text("Volver al inicio", bundle: .module)
                    } else {
                        Text("Ver resultado", bundle: .module)
                    }
                }
                .buttonStyle(.ricoPrincipal)
                .disabled(nota == 0)
                .padding(.horizontal, Medidas.margen)
                .padding(.vertical, 12)
                .fondoBarraInferior()
            }
        }
        .tint(.ricoTomate)
    }
}
