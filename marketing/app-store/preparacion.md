# Rico · Preparación de la ficha española

El paquete contiene una propuesta para el registro iOS de es.rico.app. Conservar el nombre reservado si ya está definido. Usar publicación manual. No enviar a revisión al completar los campos.

## Material

- es-ES.json contiene la propuesta de nombre, subtítulo, texto promocional, descripción y palabras clave. Categoría principal propuesta, Comida y bebida.
- testflight.txt explica qué probar a las personas invitadas.
- revision.txt explica a Apple la entrada manual, el diagnóstico de Atajos y la ubicación opcional. Completar en App Review Information los campos de contacto y una cuenta de demostración de Rico que siga operativa durante la revisión. Mantener sus credenciales fuera del repositorio. La cuenta de Apple del desarrollador no sirve como cuenta de demostración.
- Las capturas se generan con el flujo Capturas y la opción tienda. Comprobar la resolución y el canal alfa según las [especificaciones de Apple](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). Usar el diario como primera imagen y representar también la valoración, el historial y las listas.

## Comprobaciones antes de enviar

1. Confirmar que el [titular](https://developer.apple.com/help/account/access/roles) tiene los acuerdos al día. Verificar el equipo y cotejar la versión de la ficha con MARKETING_VERSION antes de seleccionar una compilación procesada.
2. Verificar la URL de soporte, el enlace de privacidad y los términos desde fuera de la red de desarrollo. Comprobar que los enlaces de la app abren esas mismas páginas. Si se usa un contrato personalizado, adaptar también la descripción.
3. Revisar la declaración de privacidad con el manifiesto y la [decisión de captura](../../docs/decisiones/0005-captura-privada.md). Se declaran ubicación precisa, historial de compras, identificador de usuario, correo, fotos y otros contenidos del usuario para funcionalidad, vinculados a la cuenta y sin seguimiento. Verificar también los servicios incluidos en la compilación distribuida y el tratamiento de datos históricos.
4. Confirmar titular de los derechos, datos de contacto, clasificación por edades, derechos sobre contenidos, disponibilidad territorial, precio, declaración de comerciante y cumplimiento de exportación con el responsable de la cuenta. No deducirlos del correo de acceso.
5. Validar los productos anual y mensual, sus localizaciones y la restauración de compras en el entorno de pruebas. Adjuntar las suscripciones correspondientes y sus capturas de revisión si procede.
6. Ejecutar el recorrido de aceptación en dos iPhone, incluido cambio de cuenta, recepción de una transacción compatible, corrección de sede y descarte sin sincronización. Verificar que la versión publicada de ayuda refleja la configuración manual disponible.
