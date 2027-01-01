// Dibuja el icono de la app (la L y la N con un punto en cada codo, sobre negro tinta) en todos los tamaños
// que pide macOS. El dibujo de las letras sale de Sources/Marca.swift, el mismo que usa la app.
// Uso: dibujar <carpeta.iconset>   (lo llama generar.sh)
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// Lado del cuadro redondeado para cada tamaño de lienzo: deja el margen habitual de los iconos de macOS.
let cajas: [Int: CGFloat] = [16: 14, 32: 26, 64: 52, 128: 104, 256: 206, 512: 412, 1024: 824]

func dibujar(_ px: Int) -> CGImage {
    let n = CGFloat(px)
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let caja = cajas[px]!
    let margen = (n - caja) / 2
    let forma = RoundedRectangle(cornerRadius: caja * 0.225, style: .continuous)
        .path(in: CGRect(x: margen, y: margen, width: caja, height: caja)).cgPath

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -n * 0.01), blur: n * 0.01, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(forma)
    ctx.setFillColor(Marca.tinta.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // En los tamaños pequeños el trazo es más grueso, el hueco de los puntos más ancho
    // y la N va sin puntos, para que no se empasten.
    let letras: (l: CGPath, n: CGPath)
    switch px {
    case ...32: letras = Marca.letras(grosor: 58, borde: 1.7, puntosN: false)
    case 64: letras = Marca.letras(grosor: 54, borde: 1.3)
    default: letras = Marca.letras()
    }
    // La cuadrícula de 512 tiene la Y hacia abajo; el lienzo, hacia arriba.
    let u = caja / 512
    var t = CGAffineTransform(a: u, b: 0, c: 0, d: -u, tx: margen, ty: margen + caja)
    for (letra, color) in [(letras.l, Marca.amarillo), (letras.n, Marca.crema)] {
        ctx.addPath(letra.copy(using: &t)!)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }
    return ctx.makeImage()!
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("Uso: dibujar <carpeta.iconset>\n".data(using: .utf8)!)
    exit(2)
}
let carpeta = URL(fileURLWithPath: CommandLine.arguments[1])
// Nombre de archivo que espera iconutil → píxeles.
let archivos: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (nombre, px) in archivos {
    let url = carpeta.appendingPathComponent(nombre + ".png")
    guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        FileHandle.standardError.write("No se pudo crear \(url.path)\n".data(using: .utf8)!)
        exit(1)
    }
    CGImageDestinationAddImage(d, dibujar(px), nil)
    guard CGImageDestinationFinalize(d) else { exit(1) }
}
