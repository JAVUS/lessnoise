import SwiftUI

/// Lo que se abre al pulsar el icono de la barra de menús. Tiene la forma de los paneles de otras apps del autor:
/// arriba un bloque oscuro con el logotipo, el estado y el control principal; debajo, tarjetas con pastillas para
/// elegir; al pie, la tuerca y el apagado. Los textos que ve el usuario van en inglés.
struct Panel: View {
    @ObservedObject var m: Modelo
    /// La tuerca del pie cambia entre el panel de uso diario y los ajustes que casi nunca se tocan.
    @StateObject private var enAjustes: Caja<Bool>

    init(m: Modelo, enAjustes: Bool = false) {
        self.m = m
        _enAjustes = StateObject(wrappedValue: Caja(enAjustes))
    }

    static let ancho: CGFloat = 344

    var body: some View {
        VStack(spacing: 7) {
            if enAjustes.valor { ajustes } else { principal }
            pie
        }
        .font(.system(size: 13))
        .foregroundStyle(Marca.texto)
        .tint(Marca.relleno)
        .padding(8)
        .frame(width: Self.ancho)
        .fixedSize(horizontal: false, vertical: true)
        // La ventana no tiene marco: las esquinas y el borde los dibuja el panel.
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Marca.pagina))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Marca.borde).allowsHitTesting(false))
    }

    // MARK: - Panel de uso diario

    @ViewBuilder private var principal: some View {
        bloque {
            cabecera(titulo: "LessNoise", detalle: m.probando && m.estado == .funcionando ? "Testing microphone" : m.estado.texto,
                     punto: m.estado.color) {
                Toggle("Remove noise", isOn: $m.limpieza)
                    .toggleStyle(InterruptorMarca(enCabecera: true))
                    .help(m.limpieza ? "Turn noise removal off" : "Turn noise removal on")
            }
            Rectangle().fill(.white.opacity(0.13)).frame(height: 1)
            HStack(spacing: 6) {
                Barra(valor: intensidad, simbolo: "waveform", titulo: "Remove noise", detalle: m.limpieza ? "Intensity" : "Off",
                      apagada: !m.limpieza, nombre: "Intensity",
                      ayudaIcono: m.limpieza ? "Turn noise removal off" : "Turn noise removal on") { m.limpieza.toggle() }
                    // El sonido que sale se ve moverse en el borde de abajo de la parte llena.
                    .overlay(alignment: .bottom) {
                        if m.limpieza {
                            LineaNivel(md: m.medidores, salida: true, color: Marca.amarilloHondo, tope: m.intensidad / 100)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .help("Drag to set how much noise to remove")
                prueba
            }
        }
        problema
        microfono
    }

    /// Mover la barra con la limpieza apagada la enciende, como subir el volumen quita el silencio.
    private var intensidad: Binding<Double> {
        Binding(get: { m.intensidad / 100 }, set: {
            m.intensidad = ($0 * 100).rounded()
            if !m.limpieza { m.limpieza = true }
        })
    }

    /// Con el micrófono apagado no hay nada que medir: este botón lo enciende un momento para probarlo.
    /// Durante una llamada ya está encendido y no hace falta.
    private var prueba: some View {
        let sePuede = m.estado == .enEspera || m.probando
        return BotonCuadrado(simbolo: m.probando ? "stop.fill" : "mic", titulo: m.probando ? "Stop" : "Test", principal: m.probando) {
            m.probar(!m.probando)
        }
        .disabled(!sePuede)
        .help(m.probando ? "Stop the test" : m.estado == .funcionando ? "The microphone is already on"
              : "Turn the microphone on for 30 seconds to check it")
        .accessibilityLabel(m.probando ? "Stop the microphone test" : "Test microphone")
    }

    @ViewBuilder private var problema: some View {
        switch m.estado {
        case .sinPermiso:
            aviso("Allow LessNoise in System Settings → Privacy & Security → Microphone.", boton: "Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            }
        case .sinDriver: aviso("Install BlackHole 2ch and restart your Mac.")
        case .micDesconectado: aviso("Reconnect the microphone or choose another one. Until then, others can't hear you.")
        case .funcionando where m.micMudo: aviso("No sound is coming from the microphone. Check whether its mute button is on.")
        default: EmptyView()
        }
    }

    private func aviso(_ texto: String, boton: String? = nil, accion: @escaping () -> Void = {}) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Marca.aviso).accessibilityHidden(true)
                Text(texto)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 12.5, weight: .medium))
            if let boton { Pastilla(titulo: boton, elegida: true, accion: accion).padding(.leading, 22) }
        }
        .padding(4)
        .modifier(Tarjeta())
    }

    private var microfono: some View {
        VStack(alignment: .leading, spacing: 7) {
            CabezaSeccion(simbolo: "mic", titulo: "Microphone", detalle: micActual)
            if m.microfonos.isEmpty {
                nota("Connect a microphone to start.").frame(minHeight: 26)
            } else {
                Flujo {
                    ForEach(m.microfonos, id: \.uid) { mic in
                        Pastilla(titulo: mic.nombre, elegida: mic.uid == m.micUID) { m.micUID = mic.uid }
                            .accessibilityAddTraits(mic.uid == m.micUID ? .isSelected : [])
                    }
                }
            }
            // Lo que entra del micrófono, antes de limpiarlo.
            LineaNivel(md: m.medidores, pista: Marca.texto.opacity(0.15)).padding(.horizontal, 2)
        }
        .modifier(Tarjeta())
    }

    private var micActual: String {
        if let n = m.micAusente { return "\(n) · disconnected" }
        return m.microfonos.first { $0.uid == m.micUID }?.nombre ?? "No microphone"
    }

    // MARK: - Ajustes

    @ViewBuilder private var ajustes: some View {
        bloque {
            cabecera(titulo: "Settings", detalle: "LessNoise \(version)", punto: nil) {
                Pastilla(titulo: "Done", elegida: true, enCabecera: true) { enAjustes.valor = false }
            }
            .padding(.bottom, 3)
        }
        CabezaSeccion(simbolo: "desktopcomputer", titulo: "Open at login", detalle: "Starts when you turn on your Mac") {
            Toggle("Open at login", isOn: Binding(get: { m.abrirAlIniciar }, set: { m.fijarAbrirAlIniciar($0) }))
                .toggleStyle(InterruptorMarca())
        }
        .modifier(Tarjeta())
        VStack(alignment: .leading, spacing: 7) {
            CabezaSeccion(simbolo: "arrow.right.circle", titulo: "Send to", detalle: salidaActual)
            Flujo {
                ForEach(m.virtuales, id: \.uid) { v in
                    Pastilla(titulo: v.nombre, elegida: v.uid == m.salidaUID) { m.salidaUID = v.uid }
                        .accessibilityAddTraits(v.uid == m.salidaUID ? .isSelected : [])
                }
            }
            nota("LessNoise sends your clean voice to this virtual microphone. Choose the same one in Teams or Webex.")
        }
        .modifier(Tarjeta())
        if m.canalesMic > 1 {
            VStack(alignment: .leading, spacing: 7) {
                CabezaSeccion(simbolo: "slider.horizontal.3", titulo: "Microphone channel", detalle: nombreCanal)
                Flujo {
                    ForEach(0...m.canalesMic, id: \.self) { c in
                        Pastilla(titulo: c == 0 ? "Auto" : "\(c)", elegida: c == m.canal) { m.elegirCanal(c) }
                            .accessibilityLabel(c == 0 ? "Automatic" : "Channel \(c)")
                            .accessibilityAddTraits(c == m.canal ? .isSelected : [])
                    }
                }
            }
            .modifier(Tarjeta())
        }
    }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    private var salidaActual: String {
        m.virtuales.first { $0.uid == m.salidaUID }?.nombre ?? "BlackHole 2ch (not available)"
    }
    private var nombreCanal: String {
        m.canal > 0 ? "Channel \(m.canal)" : m.canalesMic == 2 ? "Automatic (mix of 1 and 2)" : "Automatic (channel 1)"
    }

    // MARK: - Piezas comunes

    /// El bloque de arriba, oscuro con la Mac en claro o en oscuro.
    private func bloque<Contenido: View>(@ViewBuilder _ contenido: () -> Contenido) -> some View {
        VStack(spacing: 7) { contenido() }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Marca.cabecera))
            .foregroundStyle(.white)
    }

    private func cabecera<Final: View>(titulo: String, detalle: String, punto: Color?,
                                       @ViewBuilder final: () -> Final) -> some View {
        HStack(spacing: 11) {
            Logotipo().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.system(size: 17, weight: .bold)).tracking(-0.3).accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let punto {
                        Circle().fill(punto).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                            .accessibilityHidden(true)
                    }
                    Text(detalle).font(.system(size: 12.5)).opacity(0.72).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            final()
        }
        .padding(.horizontal, 5)
        .padding(.top, 5)
        .padding(.bottom, 2)
    }

    private func nota(_ t: String) -> some View {
        Text(t).font(.system(size: 12)).foregroundStyle(Marca.textoSuave)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    // MARK: - Pie

    /// A la izquierda, una línea sobre lo que pasa ahora; a la derecha, la tuerca abre los ajustes y el botón de
    /// apagado cierra la app.
    private var pie: some View {
        HStack(spacing: 2) {
            if let t = textoPie {
                Text(t).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Marca.textoSuave)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 6)
            BotonPie(ayuda: "Settings", simbolo: "gearshape.fill", activo: enAjustes.valor) { enAjustes.valor.toggle() }
                .keyboardShortcut(",", modifiers: .command)
            BotonPie(ayuda: "Quit LessNoise (⌘Q)", simbolo: "power") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.leading, 6)
        .padding(.vertical, -2)
    }

    private var textoPie: String? {
        if enAjustes.valor { return nil }
        switch m.estado {
        case .funcionando: return "Delay ≈ \(m.retrasoMs) ms · Dropouts: \(m.cortes)"
        case .enEspera: return "Mic off until an app uses \(m.nombreSalida)"
        default: return nil
        }
    }
}

private extension Estado {
    /// El punto de estado va sobre el bloque de arriba, que siempre es oscuro.
    var color: Color {
        switch self {
        case .enEspera, .funcionando: return Marca.bien
        case .iniciando: return .white.opacity(0.5)
        default: return Marca.aviso
        }
    }
}
