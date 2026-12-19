// Fase 0: valida BlackHole 2ch. No graba audio, no usa la red y no cambia dispositivos predeterminados.
// Uso: ./looptest tone <segundos>     envía 997 Hz (izq.) y 1499 Hz (der.) a la salida de BlackHole
//      ./looptest listen <segundos>   lee la entrada de BlackHole y cuenta cortes
import AVFoundation
import CoreAudio
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

func addr(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal,
                               mElement: kAudioObjectPropertyElementMain)
}
func check(_ st: OSStatus, _ what: String) {
    if st != noErr { print("ERROR \(what): \(st)"); exit(2) }
}
func deviceID(uid: String) -> AudioDeviceID {
    var a = addr(kAudioHardwarePropertyTranslateUIDToDevice)
    var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var cf = uid as CFString
    let st = withUnsafeMutablePointer(to: &cf) {
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a,
                                   UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
    }
    check(st, "buscar dispositivo")
    if id == 0 { print("ERROR: no existe \(uid)"); exit(2) }
    return id
}
func defaultOutput() -> AudioDeviceID {
    var a = addr(kAudioHardwarePropertyDefaultOutputDevice)
    var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
    check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id), "salida predeterminada")
    return id
}
func sampleRate(_ id: AudioDeviceID) -> Double {
    var a = addr(kAudioDevicePropertyNominalSampleRate)
    var r = 0.0, size = UInt32(MemoryLayout<Double>.size)
    check(AudioObjectGetPropertyData(id, &a, 0, nil, &size, &r), "frecuencia")
    return r
}

struct State {
    var phase0 = 0.0, phase1 = 0.0
    var frames = 0, callbacks = 0
    var started = false
    var l1: Float = 0, l2: Float = 0, r1: Float = 0, r2: Float = 0
    var analyzed = 0, glitches = 0, silent = 0, silentRun = 0, maxSilentRun = 0
    var peakL: Float = 0, peakR: Float = 0
    var spkCallbacks = 0
}
let s = UnsafeMutablePointer<State>.allocate(capacity: 1)
s.initialize(to: State())

let args = CommandLine.arguments
guard args.count == 3, let secs = Int(args[2]), ["tone", "listen"].contains(args[1]) else {
    print("uso: looptest tone|listen <segundos>"); exit(1)
}
let bh = deviceID(uid: "BlackHole2ch_UID")
let sr = sampleRate(bh)
let w0 = 2 * Double.pi * 997 / sr, w1 = 2 * Double.pi * 1499 / sr

if args[1] == "tone" {
    var proc: AudioDeviceIOProcID?
    check(AudioDeviceCreateIOProcIDWithBlock(&proc, bh, nil) { _, _, _, out, _ in
        for b in UnsafeMutableAudioBufferListPointer(out) {
            guard let p = b.mData?.assumingMemoryBound(to: Float.self), b.mNumberChannels == 2 else { continue }
            let n = Int(b.mDataByteSize) / 8
            for i in 0..<n {
                p[2*i] = Float(0.1 * sin(s.pointee.phase0)); p[2*i+1] = Float(0.1 * sin(s.pointee.phase1))
                s.pointee.phase0 += w0; s.pointee.phase1 += w1
                if s.pointee.phase0 > 2 * .pi { s.pointee.phase0 -= 2 * .pi }
                if s.pointee.phase1 > 2 * .pi { s.pointee.phase1 -= 2 * .pi }
            }
            s.pointee.frames += n
        }
    }, "crear tono")
    check(AudioDeviceStart(bh, proc), "iniciar tono")
    sleep(UInt32(secs))
    AudioDeviceStop(bh, proc)
    print("tono: \(s.pointee.frames) muestras enviadas")
    exit(0)
}

// listen
func permiso() -> String {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return "autorizado"
    case .denied: return "denegado"
    case .restricted: return "restringido"
    default: return "sin decidir"
    }
}
print("permiso de micrófono: \(permiso())  frecuencia: \(sr)")
if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
    let sem = DispatchSemaphore(value: 0)
    AVCaptureDevice.requestAccess(for: .audio) { _ in sem.signal() }
    _ = sem.wait(timeout: .now() + 90)
    print("permiso tras pedirlo: \(permiso())")
}
// Un seno cumple x[n] = 2cos(w)x[n-1] - x[n-2]. Un corte o salto rompe esa igualdad.
let c0 = Float(2 * cos(w0)), c1 = Float(2 * cos(w1))
var proc: AudioDeviceIOProcID?
check(AudioDeviceCreateIOProcIDWithBlock(&proc, bh, nil) { _, inp, _, _, _ in
    s.pointee.callbacks += 1
    for b in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inp)) {
        guard let p = b.mData?.assumingMemoryBound(to: Float.self), b.mNumberChannels == 2 else { continue }
        let n = Int(b.mDataByteSize) / 8
        s.pointee.frames += n
        for i in 0..<n {
            let l = p[2*i], r = p[2*i+1]
            if !s.pointee.started { if l != 0 { s.pointee.started = true; s.pointee.analyzed = 0 } else { continue } }
            s.pointee.analyzed += 1
            if s.pointee.analyzed > 4800 { // descarta los primeros 0,1 s
                if abs(l - (c0 * s.pointee.l1 - s.pointee.l2)) > 1e-4 || abs(r - (c1 * s.pointee.r1 - s.pointee.r2)) > 1e-4 {
                    s.pointee.glitches += 1
                }
                if l == 0 && r == 0 {
                    s.pointee.silent += 1; s.pointee.silentRun += 1
                    s.pointee.maxSilentRun = max(s.pointee.maxSilentRun, s.pointee.silentRun)
                } else { s.pointee.silentRun = 0 }
                s.pointee.peakL = max(s.pointee.peakL, abs(l)); s.pointee.peakR = max(s.pointee.peakR, abs(r))
            }
            s.pointee.l2 = s.pointee.l1; s.pointee.l1 = l
            s.pointee.r2 = s.pointee.r1; s.pointee.r1 = r
        }
    }
}, "crear lectura")

// Vigila que la salida normal de la Mac siga avanzando. Solo envía silencio.
let spk = defaultOutput()
var spkProc: AudioDeviceIOProcID?
check(AudioDeviceCreateIOProcIDWithBlock(&spkProc, spk, nil) { _, _, _, out, _ in
    for b in UnsafeMutableAudioBufferListPointer(out) { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
    s.pointee.spkCallbacks += 1
}, "crear vigilancia de salida")
check(AudioDeviceStart(bh, proc), "iniciar lectura")
check(AudioDeviceStart(spk, spkProc), "iniciar vigilancia de salida")

var lastCb = 0, lastSpk = 0, stalls = 0, spkStalls = 0
let t0 = Date()
for t in 1...secs {
    sleep(1)
    let v = s.pointee
    if v.callbacks == lastCb { stalls += 1 }
    if v.spkCallbacks == lastSpk { spkStalls += 1 }
    lastCb = v.callbacks; lastSpk = v.spkCallbacks
    if t % 30 == 0 || t == secs {
        print("t=\(t)s leídas=\(v.frames) analizadas=\(v.analyzed) fallos=\(v.glitches) silencio=\(v.silent) (máx \(v.maxSilentRun)) pico=\(v.peakL)/\(v.peakR) pausas=\(stalls) pausasSalida=\(spkStalls)")
    }
}
let el = Date().timeIntervalSince(t0)
AudioDeviceStop(bh, proc); AudioDeviceStop(spk, spkProc)
let v = s.pointee
let cover = Double(v.analyzed) / (el * sr)
let ok = v.started && v.glitches == 0 && v.silent == 0 && stalls == 0 && spkStalls == 0 && cover > 0.99 && v.peakL > 0.09 && v.peakR > 0.09
print(String(format: "cobertura %.2f%%  frecuencia real %.2f Hz", cover * 100, Double(v.frames) / el))
print(ok ? "RESULTADO: OK" : "RESULTADO: FALLO")
exit(ok ? 0 : 3)
