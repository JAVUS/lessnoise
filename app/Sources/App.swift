import AppKit
import ServiceManagement

@main
enum Principal {
    static func main() {
        // Para comprobar la instalación desde la Terminal, sin abrir la app.
        if CommandLine.arguments.contains("--estado-inicio") {
            print(SMAppService.mainApp.status == .enabled ? "open at login: on" : "open at login: off")
            exit(0)
        }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegado = Delegado()
            app.delegate = delegado
            // Sin icono en el Dock: solo el de la barra de menús.
            app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegado) { app.run() }
        }
    }
}

@MainActor
final class Delegado: NSObject, NSApplicationDelegate {
    private var barra: BarraMenus?

    func applicationDidFinishLaunching(_ notification: Notification) {
        barra = BarraMenus(modelo: Modelo())
    }
}
