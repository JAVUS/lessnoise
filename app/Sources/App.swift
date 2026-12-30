import ServiceManagement
import SwiftUI

@main
enum Principal {
    static func main() {
        // Para comprobar la instalación desde la Terminal, sin abrir la app.
        if CommandLine.arguments.contains("--estado-inicio") {
            print(SMAppService.mainApp.status == .enabled ? "inicio automático: activado" : "inicio automático: desactivado")
            exit(0)
        }
        LessNoiseApp.main()
    }
}

struct LessNoiseApp: App {
    @StateObject private var modelo = Modelo()
    var body: some Scene {
        MenuBarExtra {
            Panel(m: modelo)
        } label: {
            icono.accessibilityLabel("LessNoise: \(modelo.estado.texto)")
        }
        .menuBarExtraStyle(.window)
    }
    private var icono: Image {
        if modelo.estado == .iniciando { return Image(nsImage: IconoBarra.atenuado) }
        if modelo.estado != .funcionando { return Image(systemName: "exclamationmark.triangle") }
        return Image(nsImage: modelo.limpieza ? IconoBarra.activo : IconoBarra.atenuado)
    }
}

struct Panel: View {
    @ObservedObject var m: Modelo

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle().fill(m.estado.color).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(m.estado.texto).font(.headline)
                Spacer()
            }
            ayuda

            VStack(alignment: .leading, spacing: 8) {
                Picker("Micrófono", selection: $m.micUID) {
                    ForEach(m.microfonos) { Text($0.nombre).tag($0.uid) }
                    if let n = m.micAusente { Text("\(n) (desconectado)").tag(m.micUID) }
                }
                if m.canalesMic > 1 {
                    Picker("Canal", selection: Binding(get: { m.canal }, set: { m.elegirCanal($0) })) {
                        Text(m.canalesMic == 2 ? "Automático (mezcla 1 y 2)" : "Automático (canal 1)").tag(0)
                        ForEach(1...m.canalesMic, id: \.self) { Text("Canal \($0)").tag($0) }
                    }
                }
                Picker("Entregar en", selection: $m.salidaUID) {
                    ForEach(m.virtuales) { Text($0.nombre).tag($0.uid) }
                    if !m.virtuales.contains(where: { $0.uid == m.salidaUID }) { Text("BlackHole 2ch (no disponible)").tag(m.salidaUID) }
                }
            }

            Divider()

            Toggle(isOn: $m.limpieza) { Text("Quitar el ruido") }.toggleStyle(.switch)
            HStack {
                Text("Intensidad")
                Slider(value: $m.intensidad, in: 0...100).accessibilityLabel("Intensidad")
                Text("\(Int(m.intensidad.rounded())) %").monospacedDigit().frame(width: 46, alignment: .trailing)
            }
            .disabled(!m.limpieza).opacity(m.limpieza ? 1 : 0.5)

            Divider()

            Niveles(md: m.medidores)

            Toggle("Abrir al iniciar sesión", isOn: Binding(get: { m.abrirAlIniciar }, set: { m.fijarAbrirAlIniciar($0) }))
                .toggleStyle(.checkbox)

            HStack {
                if m.estado == .funcionando {
                    Text("Retraso ≈ \(m.retrasoMs) ms · Cortes: \(m.cortes)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button("Salir") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 330)
        .onAppear { m.panelVisible = true; m.refrescarAbrirAlIniciar() }
        .onDisappear { m.panelVisible = false }
    }

    @ViewBuilder private var ayuda: some View {
        switch m.estado {
        case .sinPermiso:
            VStack(alignment: .leading, spacing: 6) {
                nota("Activa LessNoise en Ajustes del Sistema → Privacidad y seguridad → Micrófono.")
                Button("Abrir Ajustes") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            }
        case .sinDriver: nota("Instala BlackHole 2ch y reinicia la Mac.")
        case .micDesconectado: nota("Vuelve a conectarlo o elige otro. Mientras tanto, los demás no te oyen.")
        case .funcionando where m.micMudo: nota("No llega sonido del micrófono. Revisa si tiene activado su botón de silencio.")
        case .funcionando: nota("En Teams o Webex, elige \(m.nombreSalida) como micrófono.")
        default: EmptyView()
        }
    }
    private func nota(_ t: String) -> some View {
        Text(t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct Niveles: View {
    @ObservedObject var md: Medidores
    var body: some View {
        VStack(spacing: 8) {
            Medidor(titulo: "Entrada", pico: md.entrada)
            Medidor(titulo: "Salida", pico: md.salida)
        }
    }
}

struct Medidor: View {
    let titulo: String, pico: Float
    private var db: Float { pico > 0 ? 20 * log10(pico) : -100 }
    private var fraccion: Double { Double(max(0, min(1, (db + 60) / 60))) }
    var body: some View {
        HStack {
            Text(titulo).frame(width: 56, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(db > -3 ? Color.red : db > -12 ? .yellow : .green).frame(width: g.size.width * fraccion)
                }
            }
            .frame(height: 7)
            Text(db < -60 ? "—" : "\(Int(db)) dB").font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo).accessibilityValue(db < -60 ? "sin sonido" : "\(Int(db)) decibelios")
    }
}
