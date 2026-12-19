# LessNoise

App de barra de menús para macOS que quita el ruido de fondo de tu micrófono antes de que llegue a Teams, Webex o cualquier otra app de llamadas. Todo ocurre en tu Mac: no usa internet, no pide cuentas y no graba audio.

```
Micrófono real → LessNoise (quita el ruido) → BlackHole 2ch → Teams / Webex
```

LessNoise usa el aislamiento de voz que trae macOS (`AUSoundIsolation`) y entrega la voz limpia en un micrófono virtual, [BlackHole](https://existential.audio/blackhole/), que es gratuito y de código abierto.

## Estado

Proyecto personal, probado en una sola Mac: Mac mini con chip Apple y macOS 27, con micrófonos Yeti X y Logitech BRIO. En esa Mac baja la música y el ruido de fondo hasta casi silencio, con unos 80 ms de retraso. No se ha probado en otros equipos ni en otras versiones de macOS.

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
   ./app/compilar.sh
   ```
3. Abre `app/LessNoise.app`. Puedes moverla antes a Aplicaciones.
4. Cuando macOS pregunte, permite que LessNoise use el micrófono.

## Uso

1. Haz clic en el icono de onda de sonido en la barra de menús.
2. En **Micrófono**, elige tu micrófono real. Deja **Entregar en: BlackHole 2ch**.
3. En Teams o Webex, elige **BlackHole 2ch** como micrófono. Deja tu altavoz de siempre: no elijas BlackHole como altavoz.
4. Si puedes, desactiva la supresión de ruido propia de la app de llamadas, para no procesar la voz dos veces.

El interruptor **Quitar el ruido** y el control **Intensidad** permiten comparar con la voz original. Las barras **Entrada** y **Salida** muestran si llega sonido.

## Limitaciones

- **LessNoise debe estar abierto durante la llamada.** Si lo cierras, los demás dejan de oírte. Todavía no arranca solo al encender la Mac.
- El motor separa voz de ruido, pero no distingue tu voz de la de otras personas. Alguien que hable cerca de tu micrófono puede oírse.
- Cada vez que recompilas la app, macOS vuelve a pedir el permiso de micrófono.
- Solo limpia tu micrófono, no lo que tú oyes de los demás.

## Privacidad

La app no abre conexiones de red y no escribe audio en disco. Tampoco cambia el micrófono ni el altavoz predeterminados del sistema. Solo guarda tus preferencias: micrófono elegido, interruptor e intensidad.

## Contenido

| Carpeta | Qué hay |
|---|---|
| `app/Sources` | Código de la app, en Swift y sin dependencias externas |
| `app/compilar.sh` | Compila y firma localmente `LessNoise.app` |
| `pruebas/fase0` | Prueba de 10 minutos de BlackHole con un tono |
| `pruebas/fase1` | Banco de pruebas del audio: relojes simulados, retraso y cortes |

## Desinstalar

Cierra LessNoise y borra `LessNoise.app`. Para quitar BlackHole, usa el desinstalador de [su página](https://existential.audio/blackhole/).
