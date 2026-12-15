import Foundation

/// Reconoce comercios que no son restauración para no molestar al usuario con ellos.
/// Lista inicial: se ampliará con los datos de la beta.
public enum ClasificadorComercio {
    static let palabras: Set<String> = [
        // Supermercados
        "mercadona", "carrefour", "lidl", "aldi", "eroski", "gadis", "froiz", "alcampo",
        "hipercor", "consum", "caprabo", "bonpreu", "ahorramas", "supermercado", "hipermercado",
        // Gasolineras y transporte
        "repsol", "cepsa", "galp", "shell", "bp", "petroprix", "plenoil", "ballenoil", "gasolinera",
        "renfe", "parking", "aparcamiento", "cabify", "bolt", "autopista", "peaje",
        // Tiendas y servicios
        "farmacia", "zara", "primark", "ikea", "decathlon", "mediamarkt", "amazon", "apple",
        "fnac", "leroy", "druni", "primor", "estanco", "lavanderia", "gimnasio", "taxi",
        "moda", "ropa", "calzado", "zapateria", "boutique", "peluqueria", "ferreteria"
    ]

    static let frases: [String] = [
        "estacion de servicio", "el corte ingles supermercado", "leroy merlin", "media markt"
    ]

    /// - Parameter limpio: nombre ya pasado por `LimpiadorComercio.limpiar`.
    public static func esNoRestauracion(_ limpio: String) -> Bool {
        let tokens = LimpiadorComercio.tokens(limpio)
        if tokens.contains(where: palabras.contains) { return true }
        return frases.contains { limpio.contains($0) }
    }

    public static func tieneNombreDistintivo(_ limpio: String) -> Bool {
        LimpiadorComercio.tokens(limpio).contains {
            $0.count >= 3 && !LimpiadorComercio.pasarelas.contains($0)
                && !LimpiadorComercio.genericas.contains($0)
                && !["servicios", "pago", "grupo", "comercio", "tarjeta"].contains($0)
        }
    }

    public static func pareceComida(_ nombre: String) -> Bool {
        let texto = nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
        let tipos = LimpiadorComercio.genericas.union([
            "taberna", "pizzeria", "bistro", "meson", "asador", "hamburgueseria", "sushi", "tapas", "marisqueria"
        ])
        return texto.split(whereSeparator: { !$0.isLetter }).contains { tipos.contains(String($0)) }
    }
}
