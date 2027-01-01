import AppKit
import SwiftUI

extension NSColor {
    static func hex(_ valor: Int, _ alfa: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(valor >> 16 & 0xFF) / 255, green: CGFloat(valor >> 8 & 0xFF) / 255,
                blue: CGFloat(valor & 0xFF) / 255, alpha: alfa)
    }
}

/// Colores y dibujo de LessNoise: negro tinta y amarillo, con la L y la N como logotipo.
/// Los colores del panel son los de otras apps del autor, para que se vean como una familia.
enum Marca {
    // Los colores del logotipo, iguales con la Mac en claro o en oscuro.
    static let tinta = NSColor.hex(0x14110F)
    static let amarillo = NSColor.hex(0xFFC93C)
    static let crema = NSColor.hex(0xFFF8EC)
    /// Para dibujar una línea encima del amarillo.
    static let amarilloHondo = Color(nsColor: amarillo.blended(withFraction: 0.35, of: .black) ?? amarillo)

    // Los colores del panel cambian con la apariencia de la Mac: primero el claro, luego el oscuro.
    static let pagina = par(.hex(0xFFFFFF), .hex(0x161617))
    static let tarjeta = par(.hex(0xF6F6F7), .hex(0x202022))
    /// Pastillas dentro de una tarjeta y el cuadro del icono de cada sección.
    static let control = par(.hex(0xE7E7EA), .hex(0x303033))
    /// El bloque de arriba, oscuro en las dos apariencias.
    static let cabecera = par(.hex(0x14110F), .hex(0x242426))
    /// Botones dentro de ese bloque.
    static let controlCabecera = par(.hex(0x343230), .hex(0x3D3D41))
    /// La parte vacía de la barra de intensidad, que va dentro de ese bloque.
    static let pozoCabecera = Color.white.opacity(0.135)
    static let interruptorApagado = par(.hex(0xAEAEB2), .hex(0x4A4A4E))
    // El punto de estado y los avisos.
    static let bien = Color(nsColor: .hex(0x3AD591))
    static let aviso = Color(nsColor: .hex(0xFF9F0A))
    /// El botón principal y los controles encendidos.
    static let relleno = par(.hex(0x14110F), .hex(0xFFC93C))
    static let sobreRelleno = par(.hex(0xFFFFFF), .hex(0x14110F))
    static let texto = par(.hex(0x14110F), .hex(0xFFFFFF))
    static let textoSuave = par(.hex(0x14110F, 0.66), .hex(0xFFFFFF, 0.64))
    static let linea = par(.hex(0x14110F, 0.08), .hex(0xFFFFFF, 0.08))
    /// Borde del panel.
    static let borde = par(.hex(0x14110F, 0.16), .hex(0xFFFFFF, 0.16))

    private static func par(_ claro: NSColor, _ oscuro: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? oscuro : claro })
    }

    /// La L y la N en una cuadrícula de 512 con la Y hacia abajo. La L son dos lados de un cuadrado y la N va
    /// en el espacio que queda. Cada codo es un punto suelto: los trazos lo rodean sin tocarlo.
    /// - Parameters:
    ///   - grosor: ancho del trazo. Conviene subirlo en tamaños pequeños.
    ///   - borde: multiplica el hueco que separa cada punto de su letra.
    ///   - puntosN: en tamaños muy pequeños los puntos de la N se empastan; sin ellos la N queda entera.
    static func letras(grosor: CGFloat = 50, borde: CGFloat = 1, puntosN: Bool = true) -> (l: CGPath, n: CGPath) {
        let l = letra([CGPoint(x: 141, y: 141), CGPoint(x: 141, y: 371), CGPoint(x: 371, y: 371)],
                      codos: [1], grosor: grosor, hueco: 14 * borde)
        let n = letra([CGPoint(x: 221, y: 291), CGPoint(x: 221, y: 141), CGPoint(x: 371, y: 291), CGPoint(x: 371, y: 141)],
                      codos: puntosN ? [1, 2] : [], grosor: grosor, hueco: 12 * borde)
        return (l, n)
    }

    private static func letra(_ puntos: [CGPoint], codos: [Int], grosor: CGFloat, hueco: CGFloat) -> CGPath {
        let linea = CGMutablePath()
        linea.addLines(between: puntos)
        var forma = linea.copy(strokingWithWidth: grosor, lineCap: .round, lineJoin: .round, miterLimit: 10)
        for i in codos { forma = forma.subtracting(circulo(puntos[i], grosor / 2 + hueco)) }
        for i in codos { forma = forma.union(circulo(puntos[i], grosor / 2)) }
        return forma
    }

    private static func circulo(_ centro: CGPoint, _ radio: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: centro.x - radio, y: centro.y - radio, width: 2 * radio, height: 2 * radio), transform: nil)
    }
}

/// El logotipo sin fondo, para ponerlo sobre un color oscuro: L amarilla y N crema.
struct Logotipo: View {
    private static let letras = Marca.letras()

    var body: some View {
        Canvas { ctx, tam in
            // El dibujo ocupa de 116 a 396 en la cuadrícula.
            let k = min(tam.width, tam.height) / 280
            let t = CGAffineTransform(scaleX: k, y: k).translatedBy(x: -116, y: -116)
            ctx.fill(Path(Self.letras.l).applying(t), with: .color(Color(nsColor: Marca.amarillo)))
            ctx.fill(Path(Self.letras.n).applying(t), with: .color(Color(nsColor: Marca.crema)))
        }
        .accessibilityHidden(true)
    }
}
