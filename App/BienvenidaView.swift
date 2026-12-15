import SwiftUI
import DesignSystem
import Cuenta

/// Entrada breve y sin permisos. Solo el usuario decide cuándo configurar los avisos.
struct BienvenidaView: View {
    let alTerminar: () -> Void
    @State private var ejemplo = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                SimboloRico()
                    .frame(width: 92, height: 92)
                    .accessibilityHidden(true)
                Text("Acuérdate de qué pedir la próxima vez", bundle: .main)
                    .font(.rico(.largeTitle, peso: .black))
                    .accessibilityAddTraits(.isHeader)
                Text("Guarda el sitio, tus platos y lo que pagaste. Si quieres, Rico puede recordártelo al terminar de comer.", bundle: .main)
                    .foregroundStyle(Color.ricoSecundario)
                    .font(.rico(.body, peso: .semibold))
                Button { ejemplo = true } label: {
                    Text("Probar con una visita de ejemplo", bundle: .main)
                }
                .buttonStyle(.ricoSecundario)
            }
            .foregroundStyle(Color.ricoTinta)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Medidas.margen)
            .padding(.vertical, 52)
        }
        .background(Color.ricoFondo.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            Button(action: alTerminar) { Text("Abrir mi diario", bundle: .main) }
                .buttonStyle(.ricoPrincipal)
                .padding(Medidas.margen)
        }
        .sheet(isPresented: $ejemplo) { EjemploValoracion() }
    }
}
