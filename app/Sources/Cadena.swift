import AudioToolbox
import CoreAudio
import Foundation
import Synchronization

struct ErrorAudio: Error, CustomStringConvertible { let description: String }

private func exigir(_ st: OSStatus, _ que: String) throws {
    if st != noErr { throw ErrorAudio(description: "\(que) (código \(st))") }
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

    init(mic: AudioDeviceID, salida: AudioDeviceID, mezcla: Float) throws {
        self.mic = mic; self.salida = salida
        Reloj.preparar()
        mono = .allocate(capacity: Self.maximo); mono.initialize(repeating: 0, count: Self.maximo)
        let fe = HAL.frecuencia(mic), fs = HAL.frecuencia(salida)
        // Bloques de unos 5 ms para que el retraso sea bajo.
        bloqueMic = HAL.fijarBloque(mic, fe > 32000 ? 256 : 128)
        bloqueSalida = HAL.fijarBloque(salida, 256)
        puente = Remuestreador(entrada: max(fe, 1), salida: max(fs, 1), bloqueEntrada: bloqueMic, bloqueSalida: bloqueSalida)
        marca.mFlags = .sampleTimeValid
        guard fe > 0, fs > 0 else { throw ErrorAudio(description: "No se pudo leer la frecuencia del dispositivo") }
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
        guard let c = AudioComponentFindNext(nil, &d) else { throw ErrorAudio(description: "macOS no ofrece el motor de voz") }
        try exigir(AudioComponentInstanceNew(c, &motor), "No se pudo crear el motor")
        let m = motor!
        var f = AudioStreamBasicDescription(
            mSampleRate: frecuencia, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let tf = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, tf), "Formato no admitido")
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &f, tf), "Formato no admitido")
        var maxF = UInt32(Self.maximo)
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxF, 4), "Tamaño de bloque")
        var cb = AURenderCallbackStruct(inputProc: { ref, _, _, _, n, lista in
            let puente = Unmanaged<Remuestreador>.fromOpaque(ref).takeUnretainedValue()
            guard let lista, let p = UnsafeMutableAudioBufferListPointer(lista)[0].mData else { return kAudioUnitErr_NoConnection }
            puente.leer(p.assumingMemoryBound(to: Float.self), Int(n))
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(puente).toOpaque())
        try exigir(AudioUnitSetProperty(m, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb,
                                        UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "Conexión del motor")
        AudioUnitSetParameter(m, AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate), kAudioUnitScope_Global, 0, 1, 0)
        fijarMezcla(mezcla)
        try exigir(AudioUnitInitialize(m), "No se pudo iniciar el motor")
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

    func iniciar() throws {
        do {
            try exigir(AudioDeviceCreateIOProcIDWithBlock(&procMic, mic, nil) { [unowned self] ahora, ent, _, _, _ in
                recibir(ent, Reloj.segundos(ahora.pointee.mHostTime))
            }, "No se pudo abrir el micrófono")
            try exigir(AudioDeviceCreateIOProcIDWithBlock(&procSalida, salida, nil) { [unowned self] ahora, _, _, sal, _ in
                puente.ahora = Reloj.segundos(ahora.pointee.mHostTime)
                entregar(sal)
            }, "No se pudo abrir el micrófono virtual")
            try exigir(AudioDeviceStart(mic, procMic), "No se pudo iniciar el micrófono")
            try exigir(AudioDeviceStart(salida, procSalida), "No se pudo iniciar el micrófono virtual")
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

    private func recibir(_ ent: UnsafePointer<AudioBufferList>, _ t: Double) {
        ciclosMic.add(1, ordering: .relaxed)
        let b = ent.pointee.mBuffers, c = Int(b.mNumberChannels)
        guard ent.pointee.mNumberBuffers > 0, c > 0, let d = b.mData else { return }
        let p = d.assumingMemoryBound(to: Float.self), n = Int(b.mDataByteSize) / (4 * c)
        var pico: Float = 0
        puente.escribir(n, ahora: t) { i in
            let v = c == 1 ? p[i] : 0.5 * (p[i*c] + p[i*c + 1])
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
