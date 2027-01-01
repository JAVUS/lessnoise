import AppKit
import Combine
import SwiftUI

/// El icono de la barra de menús y el panel que cuelga de él.
/// El panel sale centrado bajo el icono; por eso la app lleva su propio
/// icono y su propia ventana en vez de `MenuBarExtra`, que la alinea con el borde izquierdo del icono.
@MainActor
final class BarraMenus: NSObject {
    private let modelo: Modelo
    private let elemento = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private(set) var panel: NSPanel?
    /// El trozo de barra de menús desde el que se abrió: con dos pantallas hay un icono en cada una.
    private weak var barra: NSWindow?
    private var vigias: [Any] = []
    private var cambios = Set<AnyCancellable>()

    init(modelo: Modelo) {
        self.modelo = modelo
        super.init()
        elemento.button?.target = self
        elemento.button?.action = #selector(pulsado)
        elemento.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        modelo.$estado.combineLatest(modelo.$limpieza)
            .sink { [weak self] in self?.pintar($0, limpieza: $1) }
            .store(in: &cambios)

        // El panel se cierra solo al pasar a otra app, cambiar de escritorio o mover las pantallas.
        let escritorio = NSWorkspace.shared.notificationCenter
        Publishers.MergeMany(
            escritorio.publisher(for: NSWorkspace.didActivateApplicationNotification)
                .filter { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) != .current }
                .eraseToAnyPublisher(),
            escritorio.publisher(for: NSWorkspace.activeSpaceDidChangeNotification).eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).eraseToAnyPublisher()
        )
        .sink { [weak self] _ in self?.cerrar() }
        .store(in: &cambios)
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)
            .sink { [weak self] aviso in
                guard let self, let panel = self.panel, aviso.object as AnyObject === panel else { return }
                self.cerrar()
            }
            .store(in: &cambios)
    }

    // MARK: - Icono

    private func pintar(_ estado: Estado, limpieza: Bool) {
        guard let boton = elemento.button else { return }
        if estado == .iniciando {
            boton.image = IconoBarra.atenuado
        } else if !estado.todoBien {
            boton.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        } else {
            boton.image = limpieza ? IconoBarra.activo : IconoBarra.atenuado
        }
        boton.setAccessibilityLabel("LessNoise: \(estado.texto)")
    }

    private func resaltar(_ si: Bool) { elemento.button?.highlight(si) }

    // MARK: - Panel

    @objc private func pulsado() { alternar(desde: NSApp.currentEvent?.window) }

    /// Abre el panel si está cerrado y lo cierra si está abierto.
    func alternar(desde ventana: NSWindow? = nil) {
        if panel == nil { abrir(desde: ventana) } else { cerrar() }
    }

    /// Dónde va un panel de ese tamaño: centrado bajo el icono, sin salirse de la pantalla.
    nonisolated static func marco(de tamano: CGSize, bajo icono: CGRect, en pantalla: CGRect) -> CGRect {
        let margen = 8.0, hueco = 5.0
        let x = max(pantalla.minX + margen, min((icono.midX - tamano.width / 2).rounded(), pantalla.maxX - tamano.width - margen))
        return CGRect(x: x, y: min(icono.minY, pantalla.maxY) - hueco - tamano.height, width: tamano.width, height: tamano.height)
    }

    /// El rectángulo del icono en la pantalla.
    var marcoIcono: CGRect? {
        guard let boton = elemento.button, let propia = boton.window else { return nil }
        // En la barra de otra pantalla el icono es una copia con su propia ventana, del tamaño del icono.
        if let barra, barra !== propia { return barra.frame }
        return propia.convertToScreen(boton.convert(boton.bounds, to: nil))
    }

    private func abrir(desde ventana: NSWindow?) {
        guard let boton = elemento.button, let propia = boton.window else { return }
        barra = ventana.flatMap { $0.className.contains("StatusBar") ? $0 : nil } ?? propia

        let p = PanelFlotante(contentRect: NSRect(x: 0, y: 0, width: Panel.ancho, height: 10),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.alCancelar = { [weak self] in self?.cerrar() }
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.title = "LessNoise"

        let vista = Panel(m: modelo)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { [weak self, weak p] alto in
                guard let self, let p, p === self.panel else { return }
                self.colocar(p, alto: alto)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        let anfitrion = VistaPrimerClic(rootView: vista)
        anfitrion.sizingOptions = []
        p.contentView = anfitrion
        panel = p
        colocar(p, alto: NSHostingController(rootView: Panel(m: modelo)).sizeThatFits(in: NSSize(width: Panel.ancho, height: 2000)).height)
        // Abrir y cerrar se anotan aquí y no en la vista: al soltar la vista, SwiftUI la da por reaparecida.
        modelo.panelVisible = true
        modelo.refrescarAbrirAlIniciar()
        p.makeKeyAndOrderFront(nil)
        resaltar(true)
        vigilarClics(fuera: p)
    }

    private func colocar(_ p: NSPanel, alto: CGFloat) {
        guard let icono = marcoIcono, let pantalla = (barra?.screen ?? elemento.button?.window?.screen ?? NSScreen.main)?.visibleFrame else { return }
        let tamano = CGSize(width: Panel.ancho, height: alto.rounded(.up))
        p.setFrame(Self.marco(de: tamano, bajo: icono, en: pantalla), display: true)
        p.invalidateShadow()
    }

    private func vigilarClics(fuera p: NSPanel) {
        let clics: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Un clic en otra app cierra el panel. El clic en el icono lo cierra el propio icono.
        let ajenos = NSEvent.addGlobalMonitorForEvents(matching: clics) { [weak self] _ in
            if let barra = self?.barra, barra.frame.contains(NSEvent.mouseLocation) { return }
            self?.cerrar()
        }
        let propios = NSEvent.addLocalMonitorForEvents(matching: clics.union(.leftMouseUp)) { [weak self, weak p] evento in
            if evento.type == .leftMouseUp {
                // El icono se apaga solo al soltar el ratón: se vuelve a encender mientras el panel siga abierto.
                DispatchQueue.main.async { self?.resaltar(self?.panel != nil) }
            } else if evento.window !== p, evento.window?.className.contains("StatusBar") != true {
                self?.cerrar()
            }
            return evento
        }
        vigias = [ajenos, propios].compactMap { $0 }
    }

    private func cerrar() {
        guard let p = panel else { return }
        panel = nil
        vigias.forEach(NSEvent.removeMonitor)
        vigias = []
        resaltar(false)
        p.orderOut(nil)
        modelo.panelVisible = false
        modelo.probar(false)
        // Después: puede haberlo pedido un botón del propio panel.
        DispatchQueue.main.async { p.contentView = nil }
    }
}

/// Ventana sin marco que admite el teclado (⌘, ⌘Q y las flechas) sin poner LessNoise delante de la app en uso.
private final class PanelFlotante: NSPanel {
    var alCancelar: (() -> Void)?
    override var canBecomeKey: Bool { true }
    /// Tecla Esc.
    override func cancelOperation(_ sender: Any?) { alCancelar?() }
}

/// Los botones responden al primer clic aunque la ventana aún no tenga el teclado.
private final class VistaPrimerClic<Contenido: View>: NSHostingView<Contenido> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
