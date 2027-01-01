import CoreAudio
import Foundation

struct Dispositivo: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let nombre: String
    let entradas: Int
    let salidas: Int
    let esVirtual: Bool
    var esBlackHole: Bool { uid.hasPrefix("BlackHole") || uid.hasPrefix("LessNoise") }
}

/// Lectura de dispositivos de Core Audio. Nunca cambia los predeterminados del sistema.
enum HAL {
    static let sistema = AudioObjectID(kAudioObjectSystemObject)

    static func direccion(_ sel: AudioObjectPropertySelector,
                          _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func valor<T>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ inicial: T) -> T? {
        var a = direccion(sel), v = inicial, t = UInt32(MemoryLayout<T>.size)
        let st = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &t, $0) }
        return st == noErr ? v : nil
    }

    static func texto(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var a = direccion(sel), v: Unmanaged<CFString>?, t = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let st = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &t, $0) }
        return st == noErr ? v?.takeRetainedValue() as String? : nil
    }

    static func objetos(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var a = direccion(sel, scope), t: UInt32 = 0
        let uno = MemoryLayout<AudioObjectID>.size
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &t) == noErr, t > 0 else { return [] }
        var v = [AudioObjectID](repeating: 0, count: Int(t) / uno)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &t, &v) == noErr else { return [] }
        return Array(v.prefix(Int(t) / uno))
    }

    /// Si alguna app, incluida esta, tiene el dispositivo en marcha. Es una consulta barata.
    static func enMarcha(_ id: AudioDeviceID) -> Bool {
        valor(id, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) == 1
    }

    /// Si otra app está usando el dispositivo como micrófono. Recorre los procesos de audio y tarda
    /// unos 35 ms: no llamarla desde el hilo principal ni desde el de audio.
    static func otraAppEscucha(_ id: AudioDeviceID) -> Bool {
        objetos(sistema, kAudioHardwarePropertyProcessObjectList).contains { p in
            valor(p, kAudioProcessPropertyIsRunningInput, UInt32(0)) == 1
                && valor(p, kAudioProcessPropertyPID, pid_t(0)) != getpid()
                && objetos(p, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput).contains(id)
        }
    }

    static func canales(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
        var a = direccion(kAudioDevicePropertyStreamConfiguration, scope), t: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &t) == noErr, t > 0 else { return 0 }
        let p = UnsafeMutableRawPointer.allocate(byteCount: Int(t), alignment: 16)
        defer { p.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &t, p) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self))
            .reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func dispositivos() -> [Dispositivo] {
        var a = direccion(kAudioHardwarePropertyDevices), t: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sistema, &a, 0, nil, &t) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(t) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sistema, &a, 0, nil, &t, &ids) == noErr else { return [] }
        return ids.prefix(Int(t) / MemoryLayout<AudioDeviceID>.size).compactMap { id in
            guard let uid = texto(id, kAudioDevicePropertyDeviceUID) else { return nil }
            let tipo = valor(id, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
            return Dispositivo(id: id, uid: uid, nombre: texto(id, kAudioObjectPropertyName) ?? uid,
                               entradas: canales(id, kAudioObjectPropertyScopeInput),
                               salidas: canales(id, kAudioObjectPropertyScopeOutput),
                               esVirtual: tipo == kAudioDeviceTransportTypeVirtual)
        }
    }

    static func frecuencia(_ id: AudioDeviceID) -> Double {
        valor(id, kAudioDevicePropertyNominalSampleRate, 0.0) ?? 0
    }

    static func entradaPredeterminada() -> AudioDeviceID? {
        valor(sistema, kAudioHardwarePropertyDefaultInputDevice, AudioDeviceID(0))
    }

    /// Bloques de entre 3 y 8 ms a cualquier frecuencia, para que el retraso sea bajo.
    static func bloqueSugerido(_ f: Double) -> Int { f <= 32000 ? 128 : f <= 64000 ? 256 : f <= 128000 ? 512 : 1024 }

    /// Pide un tamaño de bloque para este proceso y devuelve el que quedó.
    static func fijarBloque(_ id: AudioDeviceID, _ pedido: Int) -> Int {
        var n = UInt32(pedido)
        if let r = valor(id, kAudioDevicePropertyBufferFrameSizeRange, AudioValueRange()) {
            n = UInt32(min(max(Double(pedido), r.mMinimum), r.mMaximum))
        }
        var a = direccion(kAudioDevicePropertyBufferFrameSize)
        AudioObjectSetPropertyData(id, &a, 0, nil, 4, &n)
        return Int(valor(id, kAudioDevicePropertyBufferFrameSize, UInt32(512)) ?? 512)
    }
}
