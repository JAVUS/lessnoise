// Banco de pruebas del audio. No graba en disco; solo muestra números.
//   banco sim                      relojes simulados con deriva, sin dispositivos
//   banco pausa                    apagar y volver a encender: no sale audio viejo ni hay cortes
//   banco lista                    dispositivos
//   banco real <uid|nombre> <s>    micrófono real → BlackHole; mide cortes y retraso total
import CoreAudio
import Foundation
setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments

func simular(_ fe: Double, bloqueE: Int, ppm: Double, minutos: Double) -> Bool {
    let fs = 48000.0, bs = 256
    let r = Remuestreador(entrada: fe, salida: fs, bloqueEntrada: bloqueE, bloqueSalida: bs)
    let real = fe * (1 + ppm/1e6)
    let w = 2 * Double.pi * 1000 / fe
    var te = 0.0, ts = 0.0, k = 0, out = [Float](repeating: 0, count: bs)
    var minE = 1e9, maxE = 0.0, x1: Float = 0, x2: Float = 0, peor: Float = 0
    var jit = SystemRandomNumberGenerator()
    let fin = minutos * 60
    while ts < fin {
        // cada lado llega hasta 2 ms tarde, como en un hilo real
        let a = te + Double.random(in: 0...0.002, using: &jit), b = ts + Double.random(in: 0...0.002, using: &jit)
        if a <= b {
            let k0 = k; r.escribir(bloqueE, ahora: a) { Float(0.5 * sin((w * Double(k0 + $0)).truncatingRemainder(dividingBy: 2 * .pi))) }
            k += bloqueE; te += Double(bloqueE) / real
        } else {
            r.ahora = b; r.leer(&out, bs)
            if ts > fin * 0.5 { // régimen estable
                let e = Double(r.esperaMicros.load(ordering: .relaxed)) / 1000; minE = min(minE, e); maxE = max(maxE, e)
                let c = Float(2 * cos(2 * Double.pi * 1000 * (1 + ppm/1e6) / fs))
                for v in out { peor = max(peor, abs(v - (c*x1 - x2))); x2 = x1; x1 = v }
            } else { x2 = out[bs-2]; x1 = out[bs-1] }
            ts += Double(bs) / fs
        }
    }
    let v = r.vacios.load(ordering: .relaxed), s = r.saltos.load(ordering: .relaxed)
    let ok = v == 0 && s == 0 && peor < 0.002
    print(String(format: "%6.0f Hz %+5.0f ppm %3.0f min: vacíos=%d saltos=%d espera=%.1f–%.1f ms ajuste=%d ppm error=%.5f  %@",
                 fe, ppm, minutos, v, s, minE, maxE, r.ajustePPM.load(ordering: .relaxed), peor, ok ? "OK" : "FALLO"))
    return ok
}

final class Captura: @unchecked Sendable { // en memoria, para medir el retraso
    let cap = 48000 * 4; let x: UnsafeMutablePointer<Float>; let t: UnsafeMutablePointer<Double>; var n = 0
    init() { x = .allocate(capacity: cap); t = .allocate(capacity: cap); x.initialize(repeating: 0, count: cap); t.initialize(repeating: 0, count: cap) }
}
var base = mach_timebase_info_data_t(); mach_timebase_info(&base)
let aSeg = Double(base.numer) / Double(base.denom) / 1e9
func capturar(_ id: AudioDeviceID, _ c: Captura) -> AudioDeviceIOProcID? {
    var p: AudioDeviceIOProcID?; let f = HAL.frecuencia(id)
    AudioDeviceCreateIOProcIDWithBlock(&p, id, nil) { _, ent, cuando, _, _ in
        let b = ent.pointee.mBuffers, ch = Int(b.mNumberChannels); guard ch > 0, let d = b.mData else { return }
        let q = d.assumingMemoryBound(to: Float.self), n = Int(b.mDataByteSize) / (4*ch), t0 = Double(cuando.pointee.mHostTime) * aSeg
        for i in 0..<n where c.n < c.cap { c.x[c.n] = ch == 1 ? q[i] : 0.5*(q[i*ch]+q[i*ch+1]); c.t[c.n] = t0 + Double(i)/f; c.n += 1 }
    }
    AudioDeviceStart(id, p); return p
}
func aRejilla(_ c: Captura, desde: Double, n: Int, f: Double) -> [Float] {
    var o = [Float](repeating: 0, count: n), j = 0
    for i in 0..<n { let t = desde + Double(i)/f; while j + 2 < c.n && c.t[j+1] < t { j += 1 }
        let d = c.t[j+1] - c.t[j]; let u = d > 0 ? Float((t - c.t[j])/d) : 0; o[i] = c.x[j] + max(0, min(1, u))*(c.x[j+1]-c.x[j]) }
    return o
}

switch args.dropFirst().first {
case "sim":
    var ok = true
    for (f, b) in [(8000.0, 128), (16000, 128), (24000, 128), (44100, 256), (48000, 256), (48000, 512), (88200, 512), (96000, 512), (176400, 1024), (192000, 1024)] {
        for p in [-300.0, 0, 300] { ok = simular(f, bloqueE: b, ppm: p, minutos: 10) && ok }
    }
    ok = simular(48000, bloqueE: 256, ppm: 100, minutos: 120) && ok
    print(ok ? "SIMULACIÓN: OK" : "SIMULACIÓN: FALLO"); exit(ok ? 0 : 1)
case "pausa":
    func probarPausa(_ fe: Double, _ be: Int) -> Bool {
        let fs = 48000.0, bs = 256, r = Remuestreador(entrada: fe, salida: fs, bloqueEntrada: be, bloqueSalida: bs)
        var out = [Float](repeating: 0, count: bs)
        // Devuelve el pico de salida y cuánto tarda en salir el primer sonido.
        func tramo(_ desde: Double, _ dura: Double, _ nivel: Float) -> (pico: Float, primero: Double) {
            var te = desde, ts = desde, pico: Float = 0, primero = -1.0
            while ts < desde + dura {
                if te <= ts { r.escribir(be, ahora: te) { _ in nivel }; te += Double(be) / fe }
                else { r.ahora = ts; r.leer(&out, bs); let p = out.reduce(0) { max($0, abs($1)) }; pico = max(pico, p)
                    if p > 0.01, primero < 0 { primero = ts - desde }; ts += Double(bs) / fs }
            }
            return (pico, primero)
        }
        let a = tramo(0, 5, 0.9); r.vaciar()
        let b = tramo(3600, 2, 0); r.vaciar() // una hora después, en silencio: no debe salir nada de lo anterior
        let c = tramo(7200, 5, 0.5), v = r.vacios.load(ordering: .relaxed), s = r.saltos.load(ordering: .relaxed)
        let ok = a.pico > 0.8 && b.pico == 0 && abs(c.pico - 0.5) < 0.1 && c.primero >= 0 && c.primero < 0.05 && v == 0 && s == 0
        print(String(format: "%6.0f Hz: resto tras la pausa=%.6f  vuelve a sonar a los %.0f ms  vacíos=%d saltos=%d  %@", fe, b.pico, c.primero * 1000, v, s, ok ? "OK" : "FALLO"))
        return ok
    }
    var ok = true
    for (f, b) in [(8000.0, 128), (16000, 128), (44100, 256), (48000, 256), (96000, 512), (192000, 1024)] { ok = probarPausa(f, b) && ok }
    print(ok ? "PAUSA: OK" : "PAUSA: FALLO"); exit(ok ? 0 : 1)
case "canales": // comprueba la elección de canal con bloques sintéticos: la muestra i del canal g vale g + 1 + i/1000
    func probar(_ nombre: String, _ forma: [Int], _ canal: Int, _ esperado: Float) -> Bool {
        let n = 64, lista = AudioBufferList.allocate(maximumBuffers: forma.count); var g = 0
        for (k, c) in forma.enumerated() {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: n * c)
            for i in 0..<n { for j in 0..<c { p[i*c + j] = Float(g + j + 1) + Float(i) / 1000 } }
            lista[k] = AudioBuffer(mNumberChannels: UInt32(c), mDataByteSize: UInt32(n * c * 4), mData: p); g += c
        }
        guard let f = Cadena.fuente(lista, canal: canal) else { print("\(nombre): sin fuente  FALLO"); return false }
        let v = 0.5 * (f.a[3 * f.pasoA] + f.b[3 * f.pasoB]), ok = abs(v - (esperado + 0.003)) < 1e-5 && f.n == n
        print("\(nombre): flujos \(forma) canal \(canal == 0 ? "auto" : String(canal)) → \(v)  \(ok ? "OK" : "FALLO")"); return ok
    }
    var ok = true
    ok = probar("mono", [1], 0, 1) && ok
    ok = probar("estéreo, automático mezcla 1 y 2", [2], 0, 1.5) && ok
    ok = probar("estéreo, canal 2", [2], 2, 2) && ok
    ok = probar("interfaz de 8 canales, automático", [8], 0, 1) && ok
    ok = probar("interfaz de 8 canales, canal 5", [8], 5, 5) && ok
    ok = probar("estéreo en dos flujos, automático", [1, 1], 0, 1.5) && ok
    ok = probar("estéreo en dos flujos, canal 2", [1, 1], 2, 2) && ok
    ok = probar("flujos de 2 y 4 canales, canal 4", [2, 4], 4, 4) && ok
    ok = probar("canal guardado mayor que los disponibles", [2], 9, 2) && ok
    print(ok ? "CANALES: OK" : "CANALES: FALLO"); exit(ok ? 0 : 1)
case "lista":
    for d in HAL.dispositivos() { print("\(d.nombre) | \(d.uid) | ent \(d.entradas) sal \(d.salidas) | \(HAL.frecuencia(d.id)) Hz | virtual \(d.esVirtual)") }
case "real":
    let ds = HAL.dispositivos(), segs = Int(args[3])!
    guard let m = ds.first(where: { $0.entradas > 0 && ($0.uid == args[2] || $0.nombre == args[2]) }),
          let bh = ds.first(where: { $0.uid == "BlackHole2ch_UID" }) else { print("no encontrado"); exit(1) }
    do {
        let c = try Cadena(mic: m.id, salida: bh.id, mezcla: 0); try c.iniciar()
        print("\(m.nombre) \(HAL.frecuencia(m.id)) Hz, bloques \(c.bloqueMic)/\(c.bloqueSalida), objetivo \(String(format: "%.1f", c.puente.objetivo/c.puente.frecEntrada*1000)) ms")
        sleep(3)
        let a = Captura(), b = Captura(); let pa = capturar(m.id, a), pb = capturar(bh.id, b)
        Thread.sleep(forTimeInterval: 3.5); AudioDeviceStop(m.id, pa); AudioDeviceStop(bh.id, pb)
        let f = 48000.0, ini = max(a.t[0], b.t[0]) + 0.05, n = 48000*2, lm = 48000*3/10
        let xa = aRejilla(a, desde: ini, n: n, f: f), xb = aRejilla(b, desde: ini, n: n + lm, f: f)
        func dif(_ v: [Float]) -> [Float] { zip(v.dropFirst(), v).map { $0 - $1 } } // realza agudos para afinar el pico
        let da = dif(xa), db = dif(xb); var mejor = (0, Float(0)); let ea = da.reduce(0){$0+$1*$1}
        for d in 0..<lm { var s: Float = 0, e: Float = 0; for i in 0..<da.count { s += da[i]*db[i+d]; e += db[i+d]*db[i+d] }
            let q = s/(sqrt(ea*e)+1e-12); if q > mejor.1 { mejor = (d, q) } }
        print(String(format: "retraso micrófono→BlackHole: %.1f ms (correlación %.2f)", Double(mejor.0)/48, mejor.1))
        func nivel(_ m: Float) -> String { m < 1e-6 ? "silencio" : String(format: "%.0f dB", 20*log10(m)) }
        for (z, nombre) in [(Float(0), "original"), (100, "limpia")] {
            c.fijarMezcla(z); sleep(1); _ = c.tomarPicos()
            for _ in 0..<(segs/2) { sleep(1) }
            let p = c.tomarPicos(); print("\(nombre): pico entrada \(nivel(p.entrada)), salida \(nivel(p.salida))")
        }
        let v = c.puente.vacios.load(ordering: .relaxed), s = c.puente.saltos.load(ordering: .relaxed), e = c.errores.load(ordering: .relaxed)
        print("vacíos=\(v) saltos=\(s) errores=\(e) ajuste=\(c.puente.ajustePPM.load(ordering: .relaxed)) ppm espera=\(Double(c.puente.esperaMicros.load(ordering: .relaxed))/1000) ms  ciclos \(c.ciclosMic.load(ordering: .relaxed))/\(c.ciclosSalida.load(ordering: .relaxed))")
        c.detener(); exit(v+s+e == 0 ? 0 : 1)
    } catch { print("ERROR: \(error)"); exit(1) }
case "largo": // banco largo <uid|nombre> <segundos>: cuándo ocurren los cortes
    let ds = HAL.dispositivos(), segs = Int(args[3])!
    guard let m = ds.first(where: { $0.entradas > 0 && ($0.uid == args[2] || $0.nombre == args[2]) }),
          let bh = ds.first(where: { $0.uid == "BlackHole2ch_UID" }) else { print("no encontrado"); exit(1) }
    do {
        let c = try Cadena(mic: m.id, salida: bh.id, mezcla: 100); try c.iniciar()
        var k0 = 0, tardios = 0, lo = 1e9, hi = 0.0
        for s in 1...segs {
            sleep(1)
            let k = c.puente.vacios.load(ordering: .relaxed) + c.puente.saltos.load(ordering: .relaxed) + c.errores.load(ordering: .relaxed)
            let e = Double(c.puente.esperaMicros.load(ordering: .relaxed)) / 1000; if s > 10 { lo = min(lo, e); hi = max(hi, e) }
            if k != k0 { print("s=\(s): +\(k-k0) cortes"); if s > 5 { tardios += k - k0 }; k0 = k }
            if s % 300 == 0 { print("s=\(s): cortes=\(k) espera=\(e) ms ajuste=\(c.puente.ajustePPM.load(ordering: .relaxed)) ppm") }
        }
        print("\(m.nombre): \(segs) s, cortes al arrancar=\(k0 - tardios), después=\(tardios), espera \(lo)–\(hi) ms")
        c.detener(); exit(tardios == 0 ? 0 : 1)
    } catch { print("ERROR: \(error)"); exit(1) }
default: print("uso: banco sim | pausa | canales | lista | real <uid|nombre> <segundos>")
}
