import AppKit
import AVFoundation
import CoreAudio
import ServiceManagement
import SwiftUI

enum Estado: Equatable {
    /// `enEspera`: todo listo y el micrófono apagado, hasta que una app lo necesite.
    case iniciando, enEspera, funcionando, sinPermiso, sinDriver, micDesconectado, sinMicrofonos
    case error(String)

    /// Lo que lee el usuario en el panel: va en inglés, como toda la interfaz.
    var texto: String {
        switch self {
        case .iniciando: return "Starting…"
        case .enEspera: return "Ready"
        case .funcionando: return "Running"
        case .sinPermiso: return "Microphone access needed"
        case .sinDriver: return "BlackHole is not installed"
        case .micDesconectado: return "Microphone disconnected"
        case .sinMicrofonos: return "No microphones connected"
        case .error(let e): return e
        }
    }
    var todoBien: Bool { self == .enEspera || self == .funcionando }
}

/// Niveles de los medidores. Van aparte para que sus cambios, 10 por segundo,
/// no obliguen a redibujar el icono de la barra de menús.
@MainActor
final class Medidores: ObservableObject {
    @Published var entrada: Float = 0
    @Published var salida: Float = 0
}

@MainActor
final class Modelo: ObservableObject {
    let medidores = Medidores()
    /// Solo se actualizan los medidores con el panel abierto.
    var panelVisible = false
    @Published private(set) var estado = Estado.iniciando
    @Published private(set) var microfonos: [Dispositivo] = []
    @Published private(set) var virtuales: [Dispositivo] = []
    @Published private(set) var retrasoMs = 0
    @Published private(set) var cortes = 0
    /// El micrófono elegido lleva un rato en silencio absoluto: suele ser su botón de silencio.
    @Published private(set) var micMudo = false
    /// Canales del micrófono elegido y cuál se usa: 0 = automático. Se recuerda por micrófono.
    @Published private(set) var canalesMic = 0
    @Published private(set) var canal = 0
    /// Prueba del micrófono pedida desde el panel.
    @Published private(set) var probando = false
    /// Si macOS abre LessNoise al iniciar sesión. El dato lo guarda el sistema, no la app.
    @Published private(set) var abrirAlIniciar = SMAppService.mainApp.status == .enabled

    @Published var micUID: String { didSet { if micUID != oldValue { guardar(micUID, "mic"); reiniciar() } } }
    @Published var salidaUID: String { didSet { if salidaUID != oldValue { guardar(salidaUID, "salida"); reiniciar() } } }
    @Published var limpieza: Bool { didSet { guardar(limpieza, "limpieza"); aplicarMezcla() } }
    @Published var intensidad: Double { didSet { guardar(intensidad, "intensidad"); aplicarMezcla() } }

    static let uidVirtual = "BlackHole2ch_UID"
    var nombreSalida: String { virtuales.first { $0.uid == salidaUID }?.nombre ?? "BlackHole 2ch" }
    private let ajustes = UserDefaults.standard
    private var cadena: Cadena?
    private var nombreMic: String
    private var temporizador: Timer?
    private var escuchas: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var pendiente: DispatchWorkItem?
    private var actividad: NSObjectProtocol?
    /// Para saber si otra app está usando el micrófono virtual, sin frenar la interfaz.
    private let vigia = DispatchQueue(label: "local.lessnoise.vigia", qos: .userInitiated)
    private var enUso = false, mirando = false, ultimoUso = -100.0, atento = 0
    private var finPrueba: DispatchWorkItem?
    private var ultimos = (mic: 0, salida: 0), sinAvance = 0, sinSonido = 0, pulso = 0, cortesPrevios = 0, segundos = 0

    init() {
        micUID = ajustes.string(forKey: "mic") ?? ""
        salidaUID = ajustes.string(forKey: "salida") ?? Modelo.uidVirtual
        nombreMic = ajustes.string(forKey: "nombreMic") ?? "Saved microphone"
        limpieza = ajustes.object(forKey: "limpieza") as? Bool ?? true
        intensidad = min(100, max(0, ajustes.object(forKey: "intensidad") as? Double ?? 100))
        actividad = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                          reason: "Audio en tiempo real")
        escuchar(HAL.sistema, kAudioHardwarePropertyDevices)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reiniciar(en: 1.5) }
        }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.latido() } }
        RunLoop.main.add(t, forMode: .common); temporizador = t
        // instalar.sh puede dejar pedido el inicio automático; se aplica una sola vez.
        if ajustes.bool(forKey: "inicioPendiente") { ajustes.removeObject(forKey: "inicioPendiente"); fijarAbrirAlIniciar(true) }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.arrancar() } }
        }
    }

    var micAusente: String? { microfonos.contains { $0.uid == micUID } || micUID.isEmpty ? nil : nombreMic }

    private func guardar(_ v: Any, _ k: String) { ajustes.set(v, forKey: k) }

    func fijarAbrirAlIniciar(_ activar: Bool) {
        do {
            if activar { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSLog("LessNoise: could not change open at login: \(error)") }
        refrescarAbrirAlIniciar()
    }

    /// El usuario también puede cambiarlo en Ajustes del Sistema → General → Ítems de inicio.
    func refrescarAbrirAlIniciar() {
        let v = SMAppService.mainApp.status == .enabled
        if v != abrirAlIniciar { abrirAlIniciar = v }
    }

    func elegirCanal(_ c: Int) {
        guard c != canal else { return }
        guardar(c, "canal:" + micUID); reiniciar()
    }
    private func aplicarMezcla() { cadena?.fijarMezcla(limpieza ? Float(intensidad) : 0) }

    private func escuchar(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) {
        var a = HAL.direccion(sel)
        let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                if sel == kAudioDevicePropertyDeviceIsRunningSomewhere { self?.atento = 20; self?.mirar() }
                else { self?.reiniciar(en: 0.5, soloSiCambia: true) }
            }
        }
        if AudioObjectAddPropertyListenerBlock(id, &a, .main, b) == noErr, id != HAL.sistema { escuchas.append((id, a, b)) }
    }

    func reiniciar(en s: Double = 0, soloSiCambia: Bool = false) {
        pendiente?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if soloSiCambia, self.sigueIgual() { self.actualizarListas(); return }
                self.arrancar()
            }
        }
        pendiente = w
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }

    /// Conectar otro aparato no debe cortar una llamada en curso.
    private func sigueIgual() -> Bool {
        guard let c = cadena, estado.todoBien else { return false }
        let ds = HAL.dispositivos()
        return ds.contains { $0.id == c.mic && $0.uid == micUID } && ds.contains { $0.id == c.salida && $0.uid == salidaUID }
            && HAL.frecuencia(c.mic) == c.puente.frecEntrada && HAL.frecuencia(c.salida) == c.puente.frecSalida
    }

    private func actualizarListas() {
        let ds = HAL.dispositivos()
        // Un dispositivo virtual nunca es origen: evita bucles. Y la salida siempre es virtual: evita acoples con parlantes.
        let m = ds.filter { $0.entradas > 0 && !$0.esVirtual && !$0.esBlackHole }, v = ds.filter { $0.salidas > 0 && $0.entradas > 0 && $0.esVirtual }
        if m != microfonos { microfonos = m }
        if v != virtuales { virtuales = v }
    }

    private func parar() {
        for (id, a, b) in escuchas { var a = a; AudioObjectRemovePropertyListenerBlock(id, &a, .main, b) }
        escuchas = []
        cadena?.detener(); cadena = nil
        limpiarMedidas()
    }

    private func limpiarMedidas() {
        medidores.entrada = 0; medidores.salida = 0; micMudo = false
        sinAvance = 0; sinSonido = 0; ultimos = (0, 0)
        cortesPrevios = 0; segundos = 0; cortes = 0
    }

    // MARK: micrófono a pedido

    /// Averigua si otra app está usando el micrófono virtual. El resultado llega a `anotarUso`.
    private func mirar() {
        guard let id = cadena?.salida, !mirando else { return }
        mirando = true
        vigia.async { [weak self] in
            let hay = HAL.enMarcha(id) && HAL.otraAppEscucha(id)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.anotarUso(hay, id) } }
        }
    }

    private func anotarUso(_ hay: Bool, _ id: AudioDeviceID) {
        mirando = false
        guard cadena?.salida == id else { return }
        if hay {
            enUso = true; ultimoUso = ProcessInfo.processInfo.systemUptime
            if estado == .enEspera { encender() }
        } else if ProcessInfo.processInfo.systemUptime - ultimoUso >= 5 {
            // Con margen: algunas apps sueltan el micrófono y lo vuelven a tomar al entrar a la llamada.
            enUso = false
            if !probando { apagar() }
        }
    }

    private func encender() {
        guard let c = cadena else { return }
        limpiarMedidas()
        do {
            try c.iniciar()
            estado = .funcionando
        } catch {
            parar()
            estado = .error("\(error)")
            reiniciar(en: 3)
        }
    }

    private func apagar() {
        guard estado == .funcionando else { return }
        cadena?.detener()
        limpiarMedidas()
        estado = .enEspera
    }

    /// Enciende el micrófono para ver si llega sonido. Se apaga al cerrar el panel o a los 30 segundos.
    func probar(_ si: Bool) {
        finPrueba?.cancel(); finPrueba = nil
        if probando != si { probando = si }
        guard si else { if !enUso { apagar() }; return }
        if estado == .enEspera { encender() }
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.probar(false) } }
        finPrueba = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: w)
    }

    private func arrancar() {
        parar(); actualizarListas()
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { estado = .sinPermiso; return }
        guard let salida = virtuales.first(where: { $0.uid == salidaUID }) else { estado = .sinDriver; return }
        if micUID.isEmpty {
            let pred = HAL.entradaPredeterminada()
            guard let m = microfonos.first(where: { $0.id == pred }) ?? microfonos.first else { estado = .sinMicrofonos; return }
            micUID = m.uid // dispara otro arranque
            return
        }
        guard let mic = microfonos.first(where: { $0.uid == micUID }) else { estado = .micDesconectado; return }
        nombreMic = mic.nombre; guardar(mic.nombre, "nombreMic")
        do {
            let elegido = min(max(0, ajustes.integer(forKey: "canal:" + mic.uid)), mic.entradas)
            if canalesMic != mic.entradas { canalesMic = mic.entradas }
            if canal != elegido { canal = elegido }
            let c = try Cadena(mic: mic.id, salida: salida.id, mezcla: limpieza ? Float(intensidad) : 0, canal: elegido)
            cadena = c
            escuchar(salida.id, kAudioDevicePropertyDeviceIsRunningSomewhere)
            for id in [mic.id, salida.id] { escuchar(id, kAudioDevicePropertyNominalSampleRate) }
            retrasoMs = Int((c.latenciaMotor + c.puente.objetivo / c.puente.frecEntrada
                             + Double(c.bloqueMic) / c.puente.frecEntrada + Double(c.bloqueSalida) / c.puente.frecSalida) * 1000)
            if enUso || probando { encender() } else { estado = .enEspera; mirar() }
        } catch {
            estado = .error("\(error)")
            reiniciar(en: 3)
        }
    }

    private func latido() {
        pulso += 1
        guard let c = cadena else {
            // Si el permiso llega más tarde desde Ajustes, arranca solo.
            if pulso % 20 == 0, estado == .sinPermiso, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { arrancar() }
            return
        }
        if pulso % 10 == 0 || (atento > 0 && estado == .enEspera) { mirar() }
        if atento > 0 { atento -= 1 }
        guard estado == .funcionando else { return }
        let p = c.tomarPicos()
        if panelVisible {
            medidores.entrada = max(p.entrada, medidores.entrada * 0.8); medidores.salida = max(p.salida, medidores.salida * 0.8)
        }
        sinSonido = p.entrada == 0 ? sinSonido + 1 : 0
        if micMudo != (sinSonido > 30) { micMudo = sinSonido > 30 }
        if pulso % 10 == 0 {
            let a = (mic: c.ciclosMic.load(ordering: .relaxed), salida: c.ciclosSalida.load(ordering: .relaxed))
            sinAvance = a.mic == ultimos.mic || a.salida == ultimos.salida ? sinAvance + 1 : 0
            ultimos = a
            let k = c.puente.vacios.load(ordering: .relaxed) + c.puente.saltos.load(ordering: .relaxed) + c.errores.load(ordering: .relaxed)
            // Algunos micrófonos hacen una pausa al encenderse; no cuenta como corte.
            segundos += 1
            if segundos <= 5 { cortesPrevios = k }
            if k - cortesPrevios != cortes { cortes = k - cortesPrevios }
            if sinAvance >= 3 { arrancar() } // el audio se detuvo: vuelve a abrirlo
        }
    }
}
