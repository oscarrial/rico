# 0005 · Captura privada y confirmación de visitas

15 de diciembre de 2026 · Rama de pruebas

## Qué queda en cada sitio

El diario se puede usar a mano. «Apuntar aquí» abre la búsqueda con recientes y permite pedir la ubicación en ese momento. La detección al salir es opcional, depende del permiso «Siempre» y de que iOS comunique la estancia. No garantiza avisar mientras se está en la mesa.

«Registrar pago» recibe el comercio y, si está disponible, el importe. El parámetro antiguo de tarjeta se ignora. Una compra claramente ajena se filtra antes de crear un registro. El buscador puede consultar Mapas con el nombre normalizado y una posición reciente. Las coincidencias se comparan con el diario, los nombres aprendidos y las estancias de ese perfil.

- Una propuesta clara puede generar un aviso local. Los retrasos de prueba son tres minutos tras el pago y cinco tras la detección de una estancia. La entrega depende de iOS.
- El aviso muestra texto genérico. «Valorar» abre la visita por UUID. «Más tarde» aplaza una hora, una sola vez, si sigue pendiente en ese perfil.
- Una coincidencia dudosa admite hasta tres propuestas en la bandeja. La app depura las pistas nuevas sin local, alternativas ni cambios del usuario de más de 24 horas cuando vuelve a estar activa o procesa otra captura.
- El descarte puntual y silenciar un lugar son decisiones distintas. Al confirmar se puede aprender un alias local. Los datos temporales del pago se retiran al confirmar o descartar. Las zonas y silencios se pueden borrar desde los ajustes de avisos.
- Al cambiar de cuenta se invalidan los avisos y el diagnóstico. Sin sesión en una instalación con cuentas se detienen las capturas. Una instalación local usa una base independiente.

Con cuenta, el motor de sincronización envía visitas valoradas, sus platos y fotos, listas y restaurantes asociados. Puede incluir importes, origen de la visita y coordenadas del establecimiento. La aplicación excluye los borradores, sus adjuntos, los alias y los pagos capturados. Una huella antigua que solo difiere en el identificador de pago se adapta en local para evitar conflictos artificiales.

## Compatibilidad y publicación

Este cambio modifica el cliente. No cambia el esquema remoto, no purga datos históricos en Supabase y no impide que una instalación anterior siga enviándolos. Antes de ampliar la beta, revisar los datos históricos con el responsable de la cuenta, decidir la política de conservación y validar aparte la retirada de clientes anteriores. Revisar la declaración de privacidad, la web y App Store Connect con la versión que se vaya a distribuir.

## Preparar el botón de iOS 27

1. En un iPhone con la compilación distribuible de Rico, crear un atajo que incluya el activador de transacción de Cartera y la acción «Registrar pago». Asociar a Comercio e Importe las propiedades correspondientes de la transacción. Dejar Tarjeta vacío. Excluir identificadores personales, valores de ejemplo y acciones de red.
2. Generar el [enlace de iCloud](https://support.apple.com/es-es/guide/shortcuts/apdf01f8c054/ios) desde Atajos. Probarlo en otra cuenta y comprobar qué campos conserva el activador, qué tarjetas se eligen y qué permisos pide. Ver [cambios de Atajos en iOS 27](https://support.apple.com/es-es/149045).
3. Copiar solo los 32 caracteres hexadecimales del identificador revisado en RICO_ATAJO_ID, en Config/Rico.xcconfig. Recompilar. En iOS 27 o posterior se ofrecerá «Añadir a Atajos». Las versiones anteriores o sin plantilla válida mantienen los pasos manuales.
4. Comprobar «Añadir atajo», selección de tarjetas, activación por el usuario y ejecución automática. Volver a Rico y probar con una transacción elegible en el dispositivo. La prueba de aviso y «Probar conexión con Rico» son independientes y ninguna verifica la automatización.

## Prueba de aceptación en dispositivo

| Caso | Resultado que se debe comprobar |
|---|---|
| Inicio sin ubicación ni avisos | Se puede buscar y guardar una visita, aunque se hayan rechazado los permisos. |
| Atajo sin sesión, después de cerrar sesión y con otra cuenta | No se escribe en la cuenta anterior ni se abre una visita ajena. |
| Pago y estancia, en ambos órdenes | Un borrador y como máximo un aviso. Valorar antes de la segunda señal no crea otro. |
| Dos sedes cercanas | Si la decisión es dudosa, revisar alternativas sin aviso. Corregir conserva lo escrito. |
| Compra ajena, señal antigua o importe ambiguo | Sin aviso por la compra ajena. No inferir sede de una posición antigua ni inventar divisa. |
| Aviso con teléfono bloqueado | Ningún nombre, ubicación ni importe visible. Aplazar, valorar y cambiar de cuenta invalidan avisos obsoletos. |
| Confirmación sin conexión y reconexión | Se puede guardar. En otro dispositivo aparecen la visita confirmada y sus adjuntos, sin las señales privadas. |
| Accesibilidad | Recorrer estrellas, precio opcional y guardar con VoiceOver y tamaño máximo de letra en claro y oscuro. |

Registrar solo recuentos voluntarios sin datos de comercios ni personas. Distinguir avisos equivocados, sedes incorrectas, comidas que faltan y abandonos. No inferir precisión ni retención a partir de las pruebas automáticas.
