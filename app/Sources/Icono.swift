import AppKit

/// Dibujo de la barra de menús: la L y la N del logotipo, en un solo color.
/// Es una imagen de plantilla: macOS la pinta clara u oscura según el fondo de la barra.
enum IconoBarra {
    /// Quitando el ruido.
    static let activo = imagen(n: 1)
    /// Arrancando, o pasando el micrófono sin limpiar: la N queda atenuada.
    static let atenuado = imagen(n: 0.35)

    // A este tamaño el trazo va más grueso y el hueco del punto más ancho, para que se note.
    // Los puntos de la N se empastarían: solo lleva punto la L.
    private static let letras = Marca.letras(grosor: 54, borde: 1.5, puntosN: false)

    private static func imagen(n alfa: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            // De la cuadrícula del logotipo, la parte que va de 86 a 426.
            ctx.scaleBy(x: 18.0 / 340, y: 18.0 / 340)
            ctx.translateBy(x: -86, y: -86)
            ctx.addPath(letras.l)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()
            ctx.addPath(letras.n)
            ctx.setFillColor(CGColor(gray: 0, alpha: alfa))
            ctx.fillPath()
            return true
        }
        img.isTemplate = true
        return img
    }
}
