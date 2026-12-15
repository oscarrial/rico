import SwiftUI
import DesignSystem
import RicoCore

/// Los recuentos incluyen todas las visitas valoradas. Los importes se suman por moneda.
struct DetalleImportes: View {
    let visitas: Int
    let conImporte: Int
    let totales: [Importe]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if conImporte == 0 {
                Text("Aún no has indicado cuánto pagaste en estas visitas.", bundle: .module)
            } else if visitas > 1 {
                Text("Hay importe en \(conImporte) de \(visitas) visitas.", bundle: .module)
            } else {
                Text("Importe de una visita.", bundle: .module)
            }
            if totales.count > 1, let principal = totales.first {
                Text("El total y los gráficos usan solo \(principal.divisa).", bundle: .module)
                ForEach(totales.dropFirst(), id: \.divisa) { importe in
                    Text("También pagaste \(importe.textoMoneda) (\(importe.divisa)).", bundle: .module)
                }
            }
        }
        .font(.rico(.footnote, peso: .semibold))
        .foregroundStyle(Color.ricoSecundario)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
