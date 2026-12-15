import AuthenticationServices
import SwiftUI
import UIKit
import SwiftData
import DesignSystem
import Modelos
import Sincronizacion

/// «Tu cuenta»: correo, cerrar sesión y borrar la cuenta (obligatorio en la App Store).
public struct CuentaView: View {
    @Environment(EstadoCuenta.self) private var cuenta
    @Environment(\.modelContext) private var contexto
    @Environment(\.dismiss) private var cerrar
    @Environment(\.esPremium) private var esPremium
    @Environment(\.pedirPremium) private var pedirPremium
    @Environment(Sincronizador.self) private var sincronizador: Sincronizador?

    @State private var confirmandoBorrado = false
    @State private var cambiandoContrasena = false
    @State private var trabajando = false
    @State private var error: ErrorCuenta?

    /// Ajustes de otros módulos (por ejemplo, los pagos con Apple Pay), sin que Cuenta dependa de ellos.
    private let ajustes: AnyView?

    public init() {
        ajustes = nil
    }

    /// - Parameter ajustes: filas que van en su propia sección, debajo del correo.
    public init<Ajustes: View>(@ViewBuilder ajustes: () -> Ajustes) {
        self.ajustes = AnyView(ajustes())
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    if let correo = cuenta.sesion?.correo {
                        LabeledContent {
                            Text(verbatim: correo)
                        } label: {
                            Text("Correo", bundle: .module)
                        }
                    }
                    if cuenta.fase == .soloLocal {
                        Text("Tu diario se guarda en este iPhone, sin sincronización con el servidor de Rico.", bundle: .module)
                            .foregroundStyle(Color.ricoSecundario)
                    }
                    if cuenta.sesion != nil, let sincronizador, sincronizador.activo {
                        LineaGuardado(sincronizador: sincronizador)
                    }
                }

                if let ajustes {
                    Section {
                        ajustes
                    } footer: {
                        Text("Siempre puedes apuntar visitas a mano. Para dejar de enviar pagos a Rico, desactiva la automatización en Atajos.", bundle: .module)
                    }
                }

                Section {
                    Button {
                        pedirPremium()
                    } label: {
                        // Icono y flecha como en las filas con NavigationLink de debajo.
                        LabeledContent {
                            HStack(spacing: 8) {
                                esPremium ? Text("Activo", bundle: .module) : Text("Ver planes", bundle: .module)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(Color.ricoSecundario)
                        } label: {
                            Label { Text("Rico Premium", bundle: .module) } icon: {
                                Image(systemName: "star").foregroundStyle(Color.ricoTomate)
                            }
                        }
                        .frame(minHeight: Medidas.toqueMinimo)
                    }
                    .foregroundStyle(Color.ricoTinta)
                }

                if cuenta.sesion != nil {
                    Section {
                        if cuenta.sesion?.proveedor == "email" {
                            Button {
                                cambiandoContrasena = true
                            } label: {
                                Text("Cambiar contraseña", bundle: .module)
                            }
                        }
                        Button {
                            Task { await cerrarSesion() }
                        } label: {
                            Text("Cerrar sesión", bundle: .module)
                        }
                    }

                    Section {
                        Button(role: .destructive) {
                            confirmandoBorrado = true
                        } label: {
                            Text("Borrar mi cuenta", bundle: .module)
                        }
                    } footer: {
                        Text("Se borran para siempre tu cuenta, tus visitas, tus fotos y tus listas, en este iPhone y en nuestro servidor.", bundle: .module)
                    }
                }

                if let error {
                    Section {
                        MensajeError(error: error)
                            .listRowInsets(EdgeInsets())
                    }
                }
            }
            .font(.rico(.body, peso: .semibold))
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, Medidas.margen, for: .scrollContent)
            .background(Color.ricoFondo)
            .navigationTitle(Text("Tu cuenta", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { cerrar() } label: { Text("Listo", bundle: .module) }
                }
            }
            .disabled(trabajando)
            .overlay { if trabajando { ProgressView().controlSize(.large) } }
            .sheet(isPresented: $cambiandoContrasena) {
                NuevaContrasenaView(origen: .cuenta)
            }
            .confirmationDialog(
                Text("¿Borrar tu cuenta?", bundle: .module),
                isPresented: $confirmandoBorrado,
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    Task { await borrarCuenta() }
                } label: {
                    Text("Borrar todo", bundle: .module)
                }
            } message: {
                Text("No se puede deshacer.", bundle: .module)
            }
        }
        .tint(.ricoTomate)
        .permitePedirPremium()
    }

    private func cerrarSesion() async {
        trabajando = true
        defer { trabajando = false }
        do {
            try await cuenta.cerrarSesion()
            cerrar()
        } catch {
            self.error = error as? ErrorCuenta ?? .otro("")
        }
    }

    private func borrarCuenta() async {
        trabajando = true
        defer { trabajando = false }
        error = nil

        // Con Apple hay que pedir una autorización nueva: su código permite revocar el acceso.
        var codigoApple: String?
        if cuenta.sesion?.proveedor == "apple" {
            switch await PeticionCodigoApple().pedir() {
            case let .codigo(codigo): codigoApple = codigo
            case .cancelado: return
            case .fallo: codigoApple = nil
            }
        }

        do {
            // Primero el servidor; si falla, el usuario no pierde sus datos locales.
            // Después se vacía el iPhone antes de cerrar sesión, y si eso falla queda anotado.
            try await cuenta.borrarCuenta(codigoApple: codigoApple) {
                try ContenedorRico.borrarTodo(en: contexto)
            }
            cerrar()
        } catch {
            self.error = error as? ErrorCuenta ?? .otro("")
        }
    }
}

/// «Guardado en tu cuenta · hace 2 min» o «Pendiente de guardar» (DESIGN.md §9: sin «sincronizar»).
private struct LineaGuardado: View {
    let sincronizador: Sincronizador

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            Group {
                if let fecha = sincronizador.ultimoGuardado, !sincronizador.hayPendientes {
                    Text("Guardado en tu cuenta · \(Text(fecha, format: .relative(presentation: .named, unitsStyle: .abbreviated)))", bundle: .module)
                } else {
                    Text("Pendiente de guardar", bundle: .module)
                }
            }
            .font(.rico(.footnote))
            .foregroundStyle(Color.ricoSecundario)
        }
    }
}

/// Pide a Apple una autorización nueva (sin ámbitos) y devuelve su `authorizationCode`.
@MainActor
private final class PeticionCodigoApple: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding
{
    enum Resultado: Sendable {
        case codigo(String)
        case cancelado
        case fallo
    }

    private var continuacion: CheckedContinuation<Resultado, Never>?
    private var controlador: ASAuthorizationController?

    func pedir() async -> Resultado {
        await withCheckedContinuation { continuacion in
            self.continuacion = continuacion
            let controlador = ASAuthorizationController(
                authorizationRequests: [ASAuthorizationAppleIDProvider().createRequest()]
            )
            controlador.delegate = self
            controlador.presentationContextProvider = self
            self.controlador = controlador
            controlador.performRequests()
        }
    }

    private func terminar(_ resultado: Resultado) {
        continuacion?.resume(returning: resultado)
        continuacion = nil
        controlador = nil
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        let codigo = (authorization.credential as? ASAuthorizationAppleIDCredential)?
            .authorizationCode
            .flatMap { String(data: $0, encoding: .utf8) }
        Task { @MainActor in
            self.terminar(codigo.map(Resultado.codigo) ?? .fallo)
        }
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: any Error
    ) {
        let cancelado = (error as? ASAuthorizationError)?.code == .canceled
        Task { @MainActor in
            self.terminar(cancelado ? .cancelado : .fallo)
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let ventanas = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            return ventanas.first(where: \.isKeyWindow) ?? ventanas.first ?? ASPresentationAnchor()
        }
    }
}
