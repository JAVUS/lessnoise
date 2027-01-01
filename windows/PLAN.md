# LessNoise para Windows: plan de arranque

Este documento es para quien empiece la versión de Windows en una PC con Windows. Resume lo ya decidido, lo que hace la versión de Mac y una propuesta técnica. Nada de la parte de Windows está escrito ni probado todavía: todo lo que aparece bajo "Propuesta técnica" viene de documentación y hay que comprobarlo en la PC antes de darlo por bueno.

## Qué hay que construir

Una app para Windows que quite el ruido de fondo del micrófono en la propia PC y entregue la voz limpia a un micrófono virtual, para elegirlo en Teams, Webex o cualquier app de llamadas. Es una app nueva y no una adaptación: la de Mac usa el motor de ruido de Apple (`AUSoundIsolation`) y está escrita en Swift, y ninguna de las dos cosas existe en Windows.

## Decisiones ya tomadas

- Se llama **LessNoise**.
- Todo texto que se ve en pantalla va en inglés.
- El panel es el mismo de la Mac: amarillo y negro, con las mismas piezas.
- Se compila y se prueba en la PC con Windows, con el micrófono real. No se compila a ciegas desde la Mac.
- Primero es para la PC del dueño del proyecto. Después se le pasará a otra persona, así que al final hace falta un instalador e instrucciones que no exijan saber de audio.
- Reglas heredadas del proyecto: la app no usa la red, no guarda audio en disco (salvo una prueba pedida expresamente), no cambia los dispositivos de audio predeterminados del sistema, y no se instala nada en la PC sin pedir permiso antes. Se avanza por fases.

## Qué hace la versión de Mac

El código está en `app/Sources/`. Lo que la versión de Windows tiene que igualar:

| Función | Cómo se comporta |
| --- | --- |
| Cadena de audio | Micrófono real → motor de ruido → micrófono virtual, en mono. Si el micrófono y el dispositivo virtual van a frecuencias distintas, se convierte (`Remuestreador.swift`). |
| Intensidad | De 0 a 100 %. Mezcla la voz limpia con la original. El interruptor la apaga sin perder el valor. |
| Micrófono a demanda | El micrófono real solo se abre mientras alguna app está usando el micrófono virtual. En reposo el estado es **Ready** y no se captura nada. |
| Test | Abre el micrófono 30 segundos para ver si llega sonido, aunque no haya llamada. Se apaga al cerrar el panel. |
| Cualquier micrófono | Lista los micrófonos reales, recuerda el elegido aunque se desconecte y admite elegir el canal si tiene más de uno. |
| Recuperación | Se reinicia solo si cambia la lista de dispositivos o al despertar el equipo. |
| Avisos | Sin permiso de micrófono, sin micrófono virtual instalado, micrófono desconectado, micrófono en silencio. |
| Inicio | Opción **Open at login**. |

## Propuesta técnica (sin probar)

- **Motor de ruido: DeepFilterNet.** Código abierto, con licencia MIT o Apache 2.0 a elegir. Trabaja a 48 kHz y está escrito en Rust (`libDF`). Tiene un límite de atenuación en decibeles, que serviría para la barra de intensidad. Hay que confirmar en su repositorio cómo se usa desde otro programa (interfaz en C o modelo ONNX) y medir el retraso y el uso de CPU en la PC. Alternativa más ligera si no rinde: RNNoise.
- **La calidad puede no ser igual a la de Apple.** Hay que probarla con los ruidos reales del usuario (música de fondo y personas hablando) antes de construir el resto.
- **Micrófono virtual: VB-CABLE.** Gratuito, de VB-Audio, se instala una vez con permiso de administrador. LessNoise envía el audio a "CABLE Input" y las apps de llamadas eligen "CABLE Output" como micrófono. Windows permite cambiarle el nombre al dispositivo desde sus propiedades de sonido: comprobar si Teams y Webex muestran el nombre nuevo, porque entonces podría verse como "LessNoise".
- **Instalador y VB-CABLE.** La página de licencias de VB-Audio permite incluir VB-CABLE en el instalador de otra app si se indica que es un producto de VB-Audio, de dónde viene y que es donationware. Confirmarlo en esa página antes de incluirlo; si no, el instalador debe llevar al usuario al instalador oficial.
- **Audio: WASAPI** en modo compartido a 48 kHz, con un búfer en anillo entre captura y salida como en la Mac (`Cadena.swift`, `Remuestreador.swift`).
- **Micrófono a demanda.** En Windows se puede preguntar qué sesiones de audio están activas en un dispositivo de captura (`IAudioSessionManager2`). Comprobar que eso detecta a Teams usando "CABLE Output".
- **Lenguaje.** Rust es la opción natural porque el motor ya lo es y produce un solo ejecutable. La herramienta para dibujar el panel se elige en la PC después de una prueba corta: tiene que permitir una ventana sin marco, formas redondeadas propias y un icono junto al reloj.
- **Firma.** Un ejecutable sin firmar muestra el aviso de SmartScreen en la PC de otra persona. Firmarlo cuesta dinero: decisión pendiente del dueño del proyecto.

## El panel

La referencia es el código de la Mac: `Panel.swift` (disposición y textos), `Controles.swift` (piezas), `Marca.swift` (colores y logotipo) y `BarraMenus.swift` (dónde se abre la ventana). Medidas en puntos:

| Pieza | Medidas |
| --- | --- |
| Panel | 344 de ancho, margen 8, separación 7, esquinas 16, borde de 1 al 16 % |
| Bloque de cabecera | Fondo `#242426` (oscuro) o `#14110F` (claro), esquinas 13, margen 7 |
| Cabecera | Logotipo 30, nombre 17 negrita, punto de estado 7, estado 12,5 |
| Barra **Remove noise** | 56 de alto, esquinas 12. Parte llena `#FFC93C` con texto `#14110F`; resto blanco al 13,5 % con texto claro |
| Botón **Test** | 56 × 56, esquinas 12, fondo `#3D3D41`; amarillo mientras prueba |
| Tarjetas | Fondo `#202022` (oscuro) o `#F6F6F7` (claro), esquinas 13, margen 7 |
| Cabeza de sección | Icono en un cuadro de 34 con esquinas 9, título 14 seminegrita, detalle 12 |
| Pastillas | 26 de alto, esquinas 13, letra 12,5 seminegrita. La elegida en amarillo con texto tinta |
| Interruptor | 36 × 21. Encendido amarillo con botón tinta |
| Pie | Texto 11,5 y dos botones de 30 × 28: ajustes (tuerca rellena) y salir |

Colores de marca: tinta `#14110F`, amarillo `#FFC93C`, crema `#FFF8EC`, verde de estado `#3AD591`, naranja de aviso `#FF9F0A`. Fondo de página `#161617` (oscuro) o blanco (claro). El panel sigue el modo claro u oscuro del sistema.

Comportamiento:

- La barra amarilla es la intensidad: un clic fija el valor y arrastrar lo ajusta. Su icono apaga y enciende. Mover la barra estando apagada la enciende.
- Una línea fina bajo los micrófonos muestra el nivel de entrada, y otra en el borde inferior de la parte llena de la barra muestra el de salida.
- La ventana se abre **centrada respecto al icono** y sin salirse de la pantalla. En Windows el icono está junto al reloj, así que se abre hacia arriba.
- Se cierra con Esc, con otro clic en el icono o con un clic fuera.
- La tuerca cambia el panel a la página de ajustes: **Open at login**, **Send to** (micrófono virtual de destino) y **Microphone channel**.

Textos, tal como están en la Mac: `Remove noise`, `Intensity`, `Off`, `Test`, `Stop`, `Microphone`, `Settings`, `Done`, `Open at login`, `Send to`, `Microphone channel`, `Ready`, `Running`, `Starting…`, `Testing microphone`, `Microphone disconnected`, `No microphones connected`. Los textos que nombran BlackHole o los ajustes de macOS hay que reescribirlos para VB-CABLE y Windows.

El logotipo es una L con una N dentro y un punto suelto en cada codo. Su geometría está en `Marca.swift` (función `letras`) y el icono de la app se dibuja en `app/icono/dibujar.swift`. Para el icono junto al reloj conviene mostrarle opciones al dueño del proyecto antes de elegir: prefiere ver muestras antes de que se aplique un cambio visual.

## Fases

1. **Motor.** Limpiar un archivo de audio con DeepFilterNet desde un programa de consola. Medir retraso y CPU. El usuario escucha el resultado y decide si la calidad le sirve.
2. **Cadena en vivo.** Instalar VB-CABLE (con permiso). Programa de consola que lleva el micrófono real, limpio, a "CABLE Input". Probar en una llamada real de Teams.
3. **App.** Icono junto al reloj y panel completo.
4. **Pulido.** Micrófono a demanda, inicio con Windows y recuperación ante cambios de dispositivos.
5. **Entrega a otra persona.** Instalador e instrucciones.

No empezar una fase sin cerrar la anterior con una prueba hecha por el usuario.
