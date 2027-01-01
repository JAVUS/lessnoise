# LessNoise

App de barra de menús para macOS que quita el ruido de fondo de tu micrófono antes de que llegue a Teams, Webex o cualquier otra app de llamadas. Todo ocurre en tu Mac: no usa internet, no pide cuentas y no graba audio.

```
Micrófono real → LessNoise (quita el ruido) → BlackHole 2ch → Teams / Webex
```

LessNoise usa el aislamiento de voz que trae macOS (`AUSoundIsolation`) y entrega la voz limpia en un micrófono virtual, [BlackHole](https://existential.audio/blackhole/), que es gratuito y de código abierto.

## Estado

Proyecto personal, probado en una sola Mac: Mac mini con chip Apple y macOS 27. En esa Mac baja la música y el ruido de fondo hasta casi silencio, con unos 80 ms de retraso. No se ha probado en otros equipos ni en otras versiones de macOS.

La versión para Windows está en preparación y aún no tiene código: el plan está en [`windows/PLAN.md`](windows/PLAN.md).

## Micrófonos compatibles

LessNoise no depende de ningún modelo: muestra todos los micrófonos que macOS reconoce y se adapta a cada uno.

- **Frecuencia:** cualquiera entre 8 y 192 kHz. La convierte internamente y corrige la deriva entre el reloj del micrófono y el del micrófono virtual.
- **Canales:** los micrófonos mono y estéreo funcionan sin configurar nada. En interfaces de audio con varias entradas, los ajustes del panel tienen **Microphone channel**, para elegir en cuál está conectado el micrófono. La elección se recuerda por dispositivo.
- **Conexión y cambios:** si desconectas el micrófono, la app avisa y vuelve a funcionar al reconectarlo. Puedes cambiar de micrófono en cualquier momento desde el panel.

Qué se ha comprobado y qué no:

| Caso | Comprobación |
|---|---|
| USB estéreo a 48 kHz (Blue Yeti X, Logitech BRIO) | Con el equipo real |
| USB mono a 16 kHz (Jabra Link 380) | Con el equipo real, sin cortes; sin prueba de voz |
| 8, 24, 44,1, 88,2, 96, 176,4 y 192 kHz | Solo en simulación |
| Interfaces multicanal y dispositivos con canales en varios flujos | Solo en simulación |
| Micrófono integrado de MacBook, AirPods y otros Bluetooth, iPhone como micrófono | Sin probar |

Los dispositivos virtuales no aparecen como micrófono de origen, para evitar bucles de audio.

## Requisitos

- Mac con chip Apple (M1 o posterior).
- macOS 15 o posterior.
- Command Line Tools de Apple con Swift 6. Se instalan con `xcode-select --install`.
- BlackHole 2ch.

No se distribuye la app ya compilada, porque no tiene firma de desarrollador y macOS la bloquearía en otra Mac. Hay que compilarla, que toma menos de un minuto.

## Instalación

1. Instala **BlackHole 2ch** desde [existential.audio/blackhole](https://existential.audio/blackhole/) y reinicia la Mac.
2. Descarga este repositorio y compila la app:
   ```sh
   git clone https://github.com/JAVUS/lessnoise.git
   cd lessnoise
   ./app/instalar.sh --inicio
   ```
   Esto compila la app, la copia a Aplicaciones, la abre y la deja configurada para abrirse al iniciar sesión. Sin `--inicio`, no arranca sola.
3. Cuando macOS pregunte, permite que LessNoise use el micrófono.

## Uso

1. Haz clic en el icono de LessNoise en la barra de menús: una L con una N dentro.
2. En **Microphone**, pulsa el nombre de tu micrófono real. Si usas una interfaz de audio, elige también su canal en los ajustes (**Microphone channel**).
3. En Teams o Webex, elige **BlackHole 2ch** como micrófono. Deja tu altavoz de siempre: no elijas BlackHole como altavoz.
4. Si puedes, desactiva la supresión de ruido propia de la app de llamadas, para no procesar la voz dos veces.

La interfaz de la app está en inglés. El interruptor de arriba a la derecha enciende o apaga la limpieza, para comparar con la voz original; con él apagado, la N del icono se ve atenuada. La barra amarilla **Remove noise** es la intensidad: un clic la lleva a ese punto y también se puede arrastrar. La línea fina bajo los micrófonos se mueve con el sonido que entra, y la del borde inferior de la barra con el que sale ya limpio.

El micrófono se enciende solo mientras una app usa BlackHole 2ch como micrófono, y se apaga unos 5 segundos después de que lo suelta. El resto del tiempo el panel dice **Ready** y macOS no muestra el indicador naranja de micrófono. Para comprobar tu micrófono sin entrar a una llamada, pulsa **Test**, junto a la barra: lo enciende hasta 30 segundos, o hasta que cierres el panel.

Abajo a la derecha del panel hay dos botones. La tuerca abre los ajustes: **Open at login**, para que LessNoise arranque con la Mac; **Send to**, el micrófono virtual donde entrega la voz, que debe quedar en BlackHole 2ch; y **Microphone channel**, si el micrófono tiene más de un canal. El botón de apagado cierra LessNoise.

## Limitaciones

- **LessNoise debe estar abierto durante la llamada.** Si lo cierras, los demás dejan de oírte. Para que arranque solo con la Mac, activa **Open at login** en los ajustes del panel.
- El motor separa voz de ruido, pero no distingue tu voz de la de otras personas. Alguien que hable cerca de tu micrófono puede oírse.
- Cada vez que recompilas la app, macOS vuelve a pedir el permiso de micrófono. Para evitarlo, ejecuta una vez `./app/crear_certificado.sh` antes de compilar: crea un certificado local en tu llavero y `compilar.sh` firma con él.
- Solo limpia tu micrófono, no lo que tú oyes de los demás.

## Privacidad

La app no abre conexiones de red y no escribe audio en disco. Tampoco cambia el micrófono ni el altavoz predeterminados del sistema. Solo guarda tus preferencias: micrófono elegido, interruptor e intensidad.

## Contenido

| Carpeta | Qué hay |
|---|---|
| `app/Sources` | Código de la app, en Swift y sin dependencias externas |
| `app/compilar.sh` | Compila y firma localmente `LessNoise.app` |
| `app/instalar.sh` | Compila, instala en Aplicaciones y abre la app |
| `app/crear_certificado.sh` | Opcional: crea el certificado local para la firma |
| `app/AppIcon.icns`, `app/icono` | Icono de la app y el código que lo dibuja. El logotipo sale de `app/Sources/Marca.swift` |
| `pruebas/fase0` | Prueba de 10 minutos de BlackHole con un tono |
| `pruebas/fase1` | Banco de pruebas del audio: relojes simulados, retraso y cortes |
| `windows` | Plan de la versión para Windows, todavía sin código |

## Desinstalar

Desactiva **Open at login** en los ajustes, cierra LessNoise con el botón de apagado y borra `LessNoise.app` de Aplicaciones. Para quitar BlackHole, usa el desinstalador de [su página](https://existential.audio/blackhole/).
