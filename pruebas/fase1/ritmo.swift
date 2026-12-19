// Mide cada cuánto entrega bloques un micrófono. No guarda audio.
import CoreAudio
import Foundation
let d = HAL.dispositivos().first { $0.entradas > 0 && $0.nombre == CommandLine.arguments[1] }!
for pedido in [128, 256, 512] {
    let n = HAL.fijarBloque(d.id, pedido), f = HAL.frecuencia(d.id)
    let cap = 20000, t = UnsafeMutablePointer<Double>.allocate(capacity: cap), m = UnsafeMutablePointer<Double>.allocate(capacity: cap)
    let q = UnsafeMutablePointer<Int>.allocate(capacity: 2); q[0] = 0; q[1] = 0
    Reloj.preparar(); var p: AudioDeviceIOProcID?
    AudioDeviceCreateIOProcIDWithBlock(&p, d.id, nil) { now, ent, tin, _, _ in
        let i = q[0]; if i < cap { t[i] = Reloj.segundos(now.pointee.mHostTime); m[i] = tin.pointee.mSampleTime; q[0] = i + 1
            q[1] = max(q[1], Int(ent.pointee.mBuffers.mDataByteSize) / 4 / Int(max(1, ent.pointee.mBuffers.mNumberChannels))) } }
    AudioDeviceStart(d.id, p); sleep(10); AudioDeviceStop(d.id, p); AudioDeviceDestroyIOProcID(d.id, p!)
    let k = q[0]; var g: [Double] = [], saltosMuestra = 0, tarde: [String] = []
    for i in 1..<k { let x = (t[i]-t[i-1])*1000; g.append(x)
        if m[i]-m[i-1] != Double(n) { saltosMuestra += 1 }
        if x > Double(n)/f*1000*1.5 && tarde.count < 12 { tarde.append(String(format: "%.2fs:%.1fms(+%.0f)", t[i]-t[0], x, m[i]-m[i-1])) } }
    g.sort()
    print(String(format: "bloque %d (%.1f ms) recibido %d: ciclos %d  intervalo mediana %.2f p99 %.2f máx %.2f ms  saltos de muestra %d  real %.1f Hz", n, Double(n)/f*1000, q[1], k, g[g.count/2], g[g.count*99/100], g.last!, saltosMuestra, (m[k-1]-m[0])/(t[k-1]-t[0])))
    if !tarde.isEmpty { print("   tardíos: " + tarde.joined(separator: " ")) }
}
