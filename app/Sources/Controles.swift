import SwiftUI

// Las piezas del panel. Son las mismas de los paneles de otras apps del autor, con sus medidas y tamaños de letra,
// para que se vean como una familia.

/// Un valor propio de una vista, que la redibuja al cambiar. Hace de `@State`, que no compila con las
/// herramientas de línea de comandos de macOS 27: necesita un complemento que solo trae Xcode.
final class Caja<Valor>: ObservableObject {
    @Published var valor: Valor
    init(_ valor: Valor) { self.valor = valor }
}

/// Un grupo de contenido del panel, sobre un fondo redondeado.
struct Tarjeta: ViewModifier {
    var fondo = Marca.tarjeta

    func body(content: Content) -> some View {
        content
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(fondo))
    }
}

/// Se encoge un poco al pulsarlo.
struct Presion: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// Una superficie plana que responde al cursor: las pastillas de elección.
struct Superficie: ButtonStyle {
    let radio: CGFloat
    let alto: CGFloat
    var elegida = false
    /// El bloque de arriba es oscuro en las dos apariencias: ahí la elegida va en amarillo.
    var enCabecera = false

    func makeBody(configuration: Configuration) -> some View { Cara(estilo: self, configuration: configuration) }

    private struct Cara: View {
        let estilo: Superficie
        let configuration: ButtonStyleConfiguration
        @StateObject private var encima = Caja(false)
        @Environment(\.isEnabled) private var activo

        var body: some View {
            let forma = RoundedRectangle(cornerRadius: estilo.radio, style: .continuous)
            let texto = estilo.enCabecera ? Color.white : Marca.texto
            let lleno = estilo.enCabecera ? Color(nsColor: Marca.amarillo) : Marca.relleno
            let sobreLleno = estilo.enCabecera ? Color(nsColor: Marca.tinta) : Marca.sobreRelleno
            configuration.label
                .frame(height: estilo.alto)
                .foregroundStyle(estilo.elegida ? sobreLleno : texto)
                .background(forma.fill(estilo.elegida ? lleno : estilo.enCabecera ? Marca.controlCabecera : Marca.control))
                .overlay(forma.fill(texto.opacity(encima.valor && !estilo.elegida ? 0.07 : 0)))
                .contentShape(forma)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(activo ? 1 : 0.4)
                .onHover { encima.valor = $0 }
        }
    }
}

/// Una opción entre varias, o una acción corta. La elegida va llena.
struct Pastilla: View {
    let titulo: String
    var elegida = false
    var enCabecera = false
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Text(titulo)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 11)
                .frame(maxWidth: 300)
                .fixedSize()
        }
        .buttonStyle(Superficie(radio: 13, alto: 26, elegida: elegida, enCabecera: enCabecera))
    }
}

/// Coloca sus piezas en renglones, como las palabras de un párrafo.
struct Flujo: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        repartir(subviews, en: proposal.width ?? .infinity).tam
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (pieza, marco) in zip(subviews, repartir(subviews, en: bounds.width).marcos) {
            pieza.place(at: CGPoint(x: bounds.minX + marco.minX, y: bounds.minY + marco.minY),
                        proposal: ProposedViewSize(marco.size))
        }
    }

    private func repartir(_ subviews: Subviews, en ancho: CGFloat) -> (marcos: [CGRect], tam: CGSize) {
        var marcos: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, altoRenglon: CGFloat = 0, masAncho: CGFloat = 0
        for pieza in subviews {
            var tam = pieza.sizeThatFits(.unspecified)
            tam.width = min(tam.width, ancho)
            if x > 0, x + tam.width > ancho {
                x = 0
                y += altoRenglon + spacing
                altoRenglon = 0
            }
            marcos.append(CGRect(origin: CGPoint(x: x, y: y), size: tam))
            x += tam.width + spacing
            altoRenglon = max(altoRenglon, tam.height)
            masAncho = max(masAncho, x - spacing)
        }
        return (marcos, CGSize(width: masAncho, height: y + altoRenglon))
    }
}

/// El comienzo de cada tarjeta: su icono en un cuadro, el nombre y, debajo, lo que está elegido ahora.
struct CabezaSeccion<Final: View>: View {
    let simbolo: String
    let titulo: String
    let detalle: String
    @ViewBuilder var final: Final

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: simbolo)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Marca.control))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.system(size: 14, weight: .semibold))
                Text(detalle).font(.system(size: 12)).foregroundStyle(Marca.textoSuave)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            final
        }
    }
}

extension CabezaSeccion where Final == EmptyView {
    init(simbolo: String, titulo: String, detalle: String) {
        self.init(simbolo: simbolo, titulo: titulo, detalle: detalle) { EmptyView() }
    }
}

/// El interruptor de la familia: lleno si está encendido, gris si no. Sin su nombre, que queda para VoiceOver.
struct InterruptorMarca: ToggleStyle {
    /// El bloque de arriba es oscuro en las dos apariencias: ahí va amarillo con el botón en tinta.
    /// En una tarjeta toma los colores de la apariencia.
    var enCabecera = false
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento

    func makeBody(configuration: Configuration) -> some View {
        let si = configuration.isOn
        let pista = si ? (enCabecera ? Color(nsColor: Marca.amarillo) : Marca.relleno)
                       : (enCabecera ? Color(nsColor: .hex(0x4A4A4E)) : Marca.interruptorApagado)
        let boton = si ? (enCabecera ? Color(nsColor: Marca.tinta) : Marca.sobreRelleno) : Color.white
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(pista)
                .frame(width: 36, height: 21)
                .overlay(alignment: si ? .trailing : .leading) { Circle().fill(boton).padding(2) }
                // Un margen alrededor, para acertarle sin apuntar tanto.
                .frame(width: 44, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(sinMovimiento ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: si)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

/// La barra gruesa del bloque de arriba, que es a la vez un control deslizante:
/// un clic lleva el valor a ese punto y arrastrar lo mueve tanto como se mueva el cursor, desde donde estaba.
struct Barra: View {
    /// De 0 a 1.
    @Binding var valor: Double
    let simbolo: String
    let titulo: String
    let detalle: String
    /// Sin color: lo que controla está apagado.
    var apagada = false
    /// Lo que lee VoiceOver como nombre del control.
    let nombre: String
    /// Lo que hace un clic en el icono. Sale al dejar el cursor encima.
    let ayudaIcono: String
    let alTocarIcono: () -> Void

    static let alto: CGFloat = 56
    private static let espacio = "barra"

    @StateObject private var encima = Caja(false)
    /// El valor que había al empezar a arrastrar.
    @StateObject private var origen = Caja<Double?>(nil)

    var body: some View {
        GeometryReader { g in
            let ancho = max(1, g.size.width)
            let lleno = ancho * valor
            ZStack(alignment: .leading) {
                cara(.white.opacity(apagada ? 0.6 : 1), viva: true, ancho: ancho)
                    .background(alignment: .leading) {
                        // Apagada, deja ver hasta dónde está puesto el valor.
                        Rectangle().fill(.white.opacity(apagada ? 0.06 : 0)).frame(width: lleno)
                    }
                    .background(Marca.pozoCabecera)
                if !apagada {
                    // La misma cara en tinta sobre amarillo, recortada hasta donde llega el valor: así el texto
                    // cambia de color justo en el borde, también a mitad de una letra.
                    cara(Color(nsColor: Marca.tinta), viva: false, ancho: ancho)
                        .background(Color(nsColor: Marca.amarillo))
                        .mask(alignment: .leading) { Rectangle().frame(width: lleno) }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                // El borde del valor: bajo el cursor, avisa de que se puede arrastrar.
                Rectangle()
                    .fill((apagada ? Color.white : Color(nsColor: Marca.tinta)).opacity(0.45))
                    .frame(width: 2)
                    .offset(x: max(0, lleno - 2))
                    .opacity((encima.valor || origen.valor != nil) && lleno > 14 ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(.named(Self.espacio))
        }
        .frame(height: Self.alto)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { encima.valor = $0 }
        .animation(.easeOut(duration: 0.12), value: encima.valor)
        // Como un botón: solo recibe el foco del teclado si la Mac tiene activada la navegación por teclado.
        .focusable(interactions: .activate)
        .onKeyPress(.leftArrow) { mover(-0.05) }
        .onKeyPress(.rightArrow) { mover(0.05) }
        .accessibilityRepresentation { Slider(value: $valor, in: 0...1) { Text(nombre) } }
    }

    private func cara(_ color: Color, viva: Bool, ancho: CGFloat) -> some View {
        HStack(spacing: 0) {
            icono(color, viva: viva)
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo).font(.system(size: 15, weight: .bold))
                    Text(detalle).font(.system(size: 12)).opacity(0.82)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Text("\(Int((valor * 100).rounded()))%").font(.system(size: 13.5, weight: .semibold)).monospacedDigit()
            }
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity)
            .frame(height: Self.alto)
            .contentShape(Rectangle())
            // El icono queda fuera: un clic en él enciende o apaga, no cambia el valor.
            .gesture(viva ? clicOArrastre(ancho) : nil)
        }
        .foregroundStyle(color)
    }

    @ViewBuilder private func icono(_ color: Color, viva: Bool) -> some View {
        let dibujo = Image(systemName: simbolo)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 20)
            .padding(.leading, 11)
            .padding(.trailing, 10)
            .frame(height: Self.alto)
        if viva {
            Button(action: alTocarIcono) { dibujo.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help(ayudaIcono)
        } else {
            dibujo
        }
    }

    private func clicOArrastre(_ ancho: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.espacio))
            .onChanged { g in
                if origen.valor == nil {
                    // Una mano nunca está del todo quieta: por debajo de 3 puntos es un clic.
                    guard abs(g.translation.width) >= 3 else { return }
                    origen.valor = valor
                }
                fijar((origen.valor ?? valor) + g.translation.width / ancho)
            }
            .onEnded { g in
                guard origen.valor == nil else { origen.valor = nil; return }
                // Soltado fuera de la barra: cambió de idea.
                guard (0...ancho).contains(g.location.x), (0...Self.alto).contains(g.location.y) else { return }
                // Cerca de un extremo vale ese extremo, para no tener que acertar al píxel.
                let f = Double(g.location.x / ancho)
                withAnimation(.easeOut(duration: 0.12)) { fijar(f < 0.03 ? 0 : f > 0.97 ? 1 : f) }
            }
    }

    private func fijar(_ nuevo: Double) {
        let v = (min(1, max(0, nuevo)) * 100).rounded() / 100
        if v != valor || apagada { valor = v }
    }

    private func mover(_ cambio: Double) -> KeyPress.Result {
        fijar(valor + cambio)
        return .handled
    }
}

/// Un botón cuadrado junto a la barra, con su icono y una palabra.
struct BotonCuadrado: View {
    let simbolo: String
    let titulo: String
    /// En amarillo: lo que hace está en marcha.
    var principal = false
    let accion: () -> Void

    @StateObject private var encima = Caja(false)
    @Environment(\.isEnabled) private var activo

    var body: some View {
        Button(action: accion) {
            VStack(spacing: 3) {
                Image(systemName: simbolo).font(.system(size: 15, weight: .semibold)).frame(height: 18)
                Text(titulo).font(.system(size: 11, weight: .semibold))
            }
            .frame(width: Barra.alto, height: Barra.alto)
            .foregroundStyle(principal ? Color(nsColor: Marca.tinta) : .white)
            .background(principal ? Color(nsColor: Marca.amarillo) : Marca.controlCabecera)
            .overlay(Color.white.opacity(encima.valor && !principal && activo ? 0.07 : 0))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(Presion())
        .onHover { encima.valor = $0 }
        .opacity(activo ? 1 : 0.45)
    }
}

/// Una línea fina que sigue el sonido. Se redibuja sola, 10 veces por segundo, sin arrastrar al resto del panel.
struct LineaNivel: View {
    @ObservedObject var md: Medidores
    /// Lo que sale ya limpio, en vez de lo que entra del micrófono.
    var salida = false
    var color = Marca.relleno
    var pista = Color.clear
    /// Parte del ancho que puede llegar a ocupar, de 0 a 1.
    var tope = 1.0

    private var db: Float {
        let pico = salida ? md.salida : md.entrada
        return pico > 0 ? 20 * log10(pico) : -100
    }
    private var fraccion: Double { Double(max(0, min(1, (db + 60) / 60))) }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(pista)
                // Rojo solo cuando el sonido que entra está a punto de saturar.
                Capsule().fill(!salida && db > -3 ? Color.red : color).frame(width: g.size.width * tope * fraccion)
            }
        }
        .frame(height: 3)
        .animation(.linear(duration: 0.1), value: fraccion)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(salida ? "Output level" : "Input level")
        .accessibilityValue(db < -60 ? "no sound" : "\(Int(db)) decibels")
    }
}

/// Un botón de solo icono para el pie del panel: la tuerca y el apagado.
/// Se aclara al pasar el cursor.
struct BotonPie: View {
    /// Lo que hace. Sale al dejar el cursor encima y es lo que lee VoiceOver.
    let ayuda: String
    let simbolo: String
    var activo = false
    let accion: () -> Void

    @StateObject private var encima = Caja(false)

    var body: some View {
        Button(action: accion) {
            Image(systemName: simbolo)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(Marca.texto.opacity(activo || encima.valor ? 1 : 0.6))
                .frame(width: 30, height: 28)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Marca.texto.opacity(activo ? 0.16 : encima.valor ? 0.1 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima.valor = $0 }
        .animation(.easeOut(duration: 0.12), value: encima.valor)
        .help(ayuda)
        .accessibilityLabel(ayuda)
    }
}
