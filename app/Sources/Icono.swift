import AppKit

/// Dibujo de la barra de menús: tres barras (la voz) dentro de un círculo (la protección).
/// Es una imagen de plantilla: macOS la pinta clara u oscura según el fondo de la barra.
enum IconoBarra {
    /// Quitando el ruido.
    static let activo = imagen(anillo: 1)
    /// Arrancando, o pasando el micrófono sin limpiar: el círculo queda atenuado.
    static let atenuado = imagen(anillo: 0.35)

    private static func imagen(anillo: CGFloat) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.withAlphaComponent(anillo).setStroke()
            let circulo = NSBezierPath(ovalIn: NSRect(x: 1.8, y: 1.8, width: 14.4, height: 14.4))
            circulo.lineWidth = 1.5
            circulo.stroke()

            NSColor.black.setStroke()
            let barras = NSBezierPath()
            barras.lineWidth = 1.6
            barras.lineCapStyle = .round
            for (x, mitad) in [(6.1, 1.7), (9.0, 3.5), (11.9, 1.7)] as [(CGFloat, CGFloat)] {
                barras.move(to: NSPoint(x: x, y: 9 - mitad))
                barras.line(to: NSPoint(x: x, y: 9 + mitad))
            }
            barras.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }
}
