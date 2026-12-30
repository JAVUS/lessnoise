// Dibuja el icono de la app (tres barras dentro de un círculo, sobre verde) en todos los tamaños que pide macOS.
// Uso: dibujar <carpeta.iconset>   (lo llama generar.sh)
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

let verde = CGColor(srgbRed: 0x15 / 255.0, green: 0x80 / 255.0, blue: 0x3D / 255.0, alpha: 1)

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
    ctx.setFillColor(verde)
    ctx.fillPath()
    ctx.restoreGState()

    // El dibujo está pensado en una cuadrícula de 512. En los tamaños pequeños los trazos son más gruesos
    // y las barras van más separadas, para que no se empasten.
    let u = caja / 512
    let chico = px <= 32
    let radio: CGFloat = chico ? 146 : 140
    let anillo: CGFloat = chico ? 34 : (px == 64 ? 28 : 24)
    let barra: CGFloat = chico ? 34 : (px == 64 ? 30 : 28)
    let paso: CGFloat = chico ? 60 : (px == 64 ? 52 : 50)
    let c = n / 2

    ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
    ctx.setLineWidth(anillo * u)
    ctx.strokeEllipse(in: CGRect(x: c - radio * u, y: c - radio * u, width: 2 * radio * u, height: 2 * radio * u))
    ctx.setLineWidth(barra * u)
    ctx.setLineCap(.round)
    for (dx, mitad) in [(-paso, 30), (0, 65), (paso, 30)] as [(CGFloat, CGFloat)] {
        ctx.move(to: CGPoint(x: c + dx * u, y: c - mitad * u))
        ctx.addLine(to: CGPoint(x: c + dx * u, y: c + mitad * u))
    }
    ctx.strokePath()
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
