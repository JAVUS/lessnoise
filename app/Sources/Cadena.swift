import AudioToolbox
import CoreAudio
import Foundation
import Synchronization

struct ErrorAudio: Error, CustomStringConvertible { let description: String }

private func exigir(_ st: OSStatus, _ que: String) throws {
    if st != noErr { throw ErrorAudio(description: "\(que) (code \(st))") }
}

enum Reloj {
    private static let factor: Double = {
        var b = mach_timebase_info_data_t(); mach_timebase_info(&b)
        return Double(b.numer) / Double(b.denom) / 1e9
    }()
    static func preparar() { _ = factor } // evita la inicialización diferida en el hilo de audio
    static func segundos(_ t: UInt64) -> Double { Double(t) * factor }
}

/// Micrófono → búfer y remuestreo → aislamiento de voz → dispositivo virtual.
final class Cadena: @unchecked Sendable {
    let mic: AudioDeviceID, salida: AudioDeviceID
    /// 0 = automático; 1…N = usar solo ese canal del micrófono.
    let canal: Int
    let puente: Remuestreador
    let bloqueMic: Int, bloqueSalida: Int
    private(set) var latenciaMotor = 0.0

    private var motor: AudioUnit?
    private var procMic: AudioDeviceIOProcID?, procSalida: AudioDeviceIOProcID?
    private let mono: UnsafeMutablePointer<Float>
    private let listaMono = AudioBufferList.allocate(maximumBuffers: 1)
    private static let maximo = 8192
    private var marca = AudioTimeStamp()

    let ciclosMic = Atomic<Int>(0), ciclosSalida = Atomic<Int>(0), errores = Atomic<Int>(0)
    private let picoEntrada = Atomic<UInt32>(0), picoSalida = Atomic<UInt32>(0)

    init(mic: AudioDeviceID, salida: AudioDeviceID, mezcla: Float, canal: Int = 0) throws {
        self.mic = mic; self.salida = salida; self.canal = canal
        Reloj.preparar()
        mono = .allocate(capacity: Self.maximo); mono.initialize(repeating: 0, count: Self.maximo)
        let fe = HAL.frecuencia(mic), fs = HAL.frecuencia(salida)
        bloqueMic = HAL.fijarBloque(mic, HAL.bloqueSugerido(fe))
        bloqueSalida = HAL.fijarBloque(salida, HAL.bloqueSugerido(fs))
        puente = Remuestreador(entrada: max(fe, 1), salida: max(fs, 1), bloqueEntrada: bloqueMic, bloqueSalida: bloqueSalida)
        marca.mFlags = .sampleTimeValid
        guard fe > 0, fs > 0 else { throw ErrorAudio(description: "Could not read the device's sample rate") }
        try crearMotor(frecuencia: fs, mezcla: mezcla)
    }

    deinit {
        detener()
        if let m = motor { AudioUnitUninitialize(m); AudioComponentInstanceDispose(m) }
        mono.deallocate(); free(listaMono.unsafeMutablePointer)
    }

    private func crearMotor(frecuencia: Double, mezcla: Float) throws {
        var d = AudioComponentDescription(componentType: kAudioUnitType_Effect,
                                          componentSubType: kAudioUnitSubType_AUSoundIsolation,
                                          componentManufacturer: kAudioUnitManufacturer_Apple,
                                          componentFlags: 0, componentFlagsMask: 0)
        guard let c = AudioComponentFindNext(nil, &d) else { throw ErrorAudio(description: "macOS does not provide the voice engine") }
        try exigir(AudioComponentInstanceNew(c, &motor), "Could not create the engine")
        let m = motor!
        var f = AudioStreamBasicDescription(
            mSampleRate: frecuencia, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let tf = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, tf), "Unsupported format")
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &f, tf), "Unsupported format")
        var maxF = UInt32(Self.maximo)
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxF, 4), "Block size")
        var cb = AURenderCallbackStruct(inputProc: { ref, _, _, _, n, lista in
            let puente = Unmanaged<Remuestreador>.fromOpaque(ref).takeUnretainedValue()
            guard let lista, let p = UnsafeMutableAudioBufferListPointer(lista)[0].mData else { return kAudioUnitErr_NoConnection }
            puente.leer(p.assumingMemoryBound(to: Float.self), Int(n))
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(puente).toOpaque())
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb,
                                        UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "Engine connection")
        AudioUnitSetParameter(m, AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate), kAudioUnitScope_Global, 0, 1, 0)
        fijarMezcla(mezcla)
        try exigir(AudioUnitInitialize(m), "Could not start the engine")
        var l = 0.0, t = UInt32(8)
        AudioUnitGetProperty(m, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &l, &t)
        latenciaMotor = l
    }

    /// 0 = voz original, 100 = limpieza completa. El motor retrasa igual ambas, así que el cambio no produce saltos.
    func fijarMezcla(_ v: Float) {
        if let m = motor {
            AudioUnitSetParameter(m, AudioUnitParameterID(kAUSoundIsolationParam_WetDryMixPercent), kAudioUnitScope_Global, 0, v, 0)
        }
    }

    /// Se puede iniciar y detener varias veces: el motor queda listo entre una y otra.
    func iniciar() throws {
        // Que no salga un resto de la vez anterior.
        puente.vaciar()
        if let m = motor { AudioUnitReset(m, kAudioUnitScope_Global, 0) }
        do {
            try exigir(AudioDeviceCreateIOProcIDWithBlock(&procMic, mic, nil) { [unowned self] ahora, ent, _, sal, _ in
                // Si el micrófono también es altavoz (auriculares), su salida queda en silencio.
                for b in UnsafeMutableAudioBufferListPointer(sal) { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
                recibir(ent, Reloj.segundos(ahora.pointee.mHostTime))
            }, "Could not open the microphone")
            try exigir(AudioDeviceCreateIOProcIDWithBlock(&procSalida, salida, nil) { [unowned self] ahora, _, _, sal, _ in
                puente.ahora = Reloj.segundos(ahora.pointee.mHostTime)
                entregar(sal)
            }, "Could not open the virtual microphone")
            try exigir(AudioDeviceStart(mic, procMic), "Could not start the microphone")
            try exigir(AudioDeviceStart(salida, procSalida), "Could not start the virtual microphone")
        } catch { detener(); throw error }
    }

    func detener() {
        if let p = procMic { AudioDeviceStop(mic, p); AudioDeviceDestroyIOProcID(mic, p); procMic = nil }
        if let p = procSalida { AudioDeviceStop(salida, p); AudioDeviceDestroyIOProcID(salida, p); procSalida = nil }
    }

    /// Picos desde la lectura anterior, de 0 a 1.
    func tomarPicos() -> (entrada: Float, salida: Float) {
        (Float(bitPattern: picoEntrada.exchange(0, ordering: .relaxed)), Float(bitPattern: picoSalida.exchange(0, ordering: .relaxed)))
    }

    // MARK: hilos de audio

    private func anotar(_ a: borrowing Atomic<UInt32>, _ v: Float) {
        if v > Float(bitPattern: a.load(ordering: .relaxed)) { a.store(v.bitPattern, ordering: .relaxed) }
    }

    /// De dónde sale la voz en un bloque: la muestra i es el promedio de a[i·pasoA] y b[i·pasoB].
    struct Fuente { let a: UnsafePointer<Float>, pasoA: Int, b: UnsafePointer<Float>, pasoB: Int, n: Int }

    /// Ubica el canal pedido (1…N), aunque el dispositivo reparta sus canales en varios flujos.
    /// En automático (0) mezcla los dos canales de un micrófono estéreo; con otra cantidad, usa el primero.
    static func fuente(_ lista: UnsafeMutableAudioBufferListPointer, canal: Int) -> Fuente? {
        var total = 0, n = Int.max
        for b in lista where b.mNumberChannels > 0 && b.mData != nil {
            total += Int(b.mNumberChannels); n = min(n, Int(b.mDataByteSize) / (4 * Int(b.mNumberChannels)))
        }
        guard total > 0, n > 0, n != .max else { return nil }
        func ubicar(_ k: Int) -> (UnsafePointer<Float>, Int)? {
            var k = k
            for b in lista where b.mNumberChannels > 0 {
                guard let d = b.mData else { continue }
                let c = Int(b.mNumberChannels)
                if k < c { return (UnsafePointer(d.assumingMemoryBound(to: Float.self)) + k, c) }
                k -= c
            }
            return nil
        }
        if canal >= 1, let (p, s) = ubicar(min(canal, total) - 1) { return Fuente(a: p, pasoA: s, b: p, pasoB: s, n: n) }
        guard let (p, s) = ubicar(0) else { return nil }
        if total == 2, let (q, r) = ubicar(1) { return Fuente(a: p, pasoA: s, b: q, pasoB: r, n: n) }
        return Fuente(a: p, pasoA: s, b: p, pasoB: s, n: n)
    }

    private func recibir(_ ent: UnsafePointer<AudioBufferList>, _ t: Double) {
        ciclosMic.add(1, ordering: .relaxed)
        guard let f = Self.fuente(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: ent)), canal: canal) else { return }
        var pico: Float = 0
        puente.escribir(f.n, ahora: t) { i in
            let v = 0.5 * (f.a[i * f.pasoA] + f.b[i * f.pasoB])
            pico = max(pico, abs(v)); return v
        }
        anotar(picoEntrada, pico)
    }

    private func entregar(_ sal: UnsafeMutablePointer<AudioBufferList>) {
        ciclosSalida.add(1, ordering: .relaxed)
        let buffers = UnsafeMutableAudioBufferListPointer(sal)
        guard let m = motor, let b0 = buffers.first, b0.mNumberChannels > 0 else { return }
        let n = min(Int(b0.mDataByteSize) / (4 * Int(b0.mNumberChannels)), Self.maximo)
        listaMono[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: mono)
        var banderas = AudioUnitRenderActionFlags()
        let st = AudioUnitRender(m, &banderas, &marca, 0, UInt32(n), listaMono.unsafeMutablePointer)
        marca.mSampleTime += Double(n)
        guard st == noErr, let r = listaMono[0].mData?.assumingMemoryBound(to: Float.self) else {
            errores.add(1, ordering: .relaxed)
            for b in buffers { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
            return
        }
        var pico: Float = 0
        for i in 0..<n { pico = max(pico, abs(r[i])) }
        for b in buffers {
            guard let q = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let c = Int(b.mNumberChannels)
            for i in 0..<n { for k in 0..<c { q[i*c + k] = max(-1, min(1, r[i])) } }
        }
        anotar(picoSalida, pico)
    }
}
