import Foundation
import Synchronization

/// Une dos dispositivos que no comparten reloj: un búfer circular (un productor, un consumidor)
/// y un remuestreo que corrige la deriva poco a poco. Sin bloqueos ni reservas en el hilo de audio.
final class Remuestreador: @unchecked Sendable {
    static let fases = 512
    /// Largo del filtro. Crece cuando el micrófono va más rápido que la salida, para no dejar pasar aliasing.
    let toques: Int
    private let capacidad: Int, mascara: Int
    private let buf: UnsafeMutablePointer<Float>
    private let tabla: UnsafeMutablePointer<Float>
    private let escrito = Atomic<Int>(0)
    /// Posición del micrófono menos su reloj (bits de un Double). Permite saber la espera
    /// en cualquier instante, sin los saltos de medir bloque a bloque.
    private let faseMic = Atomic<UInt64>(0)
    /// Segundos del reloj del sistema en el bloque de salida actual. Lo fija el hilo de salida.
    var ahora = 0.0

    // Solo los toca el consumidor.
    private var indice = 0, fraccion = 0.0, cebado = false
    private var error = 0.0, integral = 0.0
    private let objetivoContinuo: Double

    let frecEntrada: Double, frecSalida: Double
    let objetivo: Double // muestras de entrada en espera, en promedio, al empezar cada bloque

    // Contadores para la interfaz y las pruebas.
    let vacios = Atomic<Int>(0), saltos = Atomic<Int>(0)
    let ajustePPM = Atomic<Int>(0), esperaMicros = Atomic<Int>(0)

    init(entrada: Double, salida: Double, bloqueEntrada: Int, bloqueSalida: Int, margen: Double = 0.005) {
        frecEntrada = entrada; frecSalida = salida
        objetivo = Double(bloqueSalida) * entrada / salida + Double(bloqueEntrada) / 2 + margen * entrada
        objetivoContinuo = objetivo + Double(bloqueEntrada) / 2
        toques = min(256, 32 * Int((max(1, entrada / salida)).rounded(.up)))
        var c = 1 << 16
        while Double(c) < entrada * 0.6 { c <<= 1 } // al menos 0,6 s de audio a cualquier frecuencia
        capacidad = c; mascara = c - 1
        buf = .allocate(capacity: capacidad); buf.initialize(repeating: 0, count: capacidad)
        let T = toques, F = Self.fases
        tabla = .allocate(capacity: (F + 1) * T)
        let corte = min(1, salida / entrada) * 0.92
        for f in 0...F {
            var suma = 0.0
            for k in 0..<T {
                let x = Double(k - T/2 + 1) - Double(f) / Double(F)
                let s = x == 0 ? corte : sin(.pi * corte * x) / (.pi * x)
                let u = x / Double(T/2)
                let v = abs(u) >= 1 ? 0 : 0.42 + 0.5 * cos(.pi * u) + 0.08 * cos(2 * .pi * u)
                tabla[f*T + k] = Float(s * v); suma += s * v
            }
            for k in 0..<T { tabla[f*T + k] /= Float(suma) }
        }
    }
    deinit { buf.deallocate(); tabla.deallocate() }

    /// Hilo del micrófono.
    func escribir(_ n: Int, ahora t: Double, _ muestra: (Int) -> Float) {
        let w = escrito.load(ordering: .relaxed)
        for i in 0..<n { buf[(w + i) & mascara] = muestra(i) }
        faseMic.store((Double(w + n) - t * frecEntrada).bitPattern, ordering: .relaxed)
        escrito.store(w + n, ordering: .releasing)
    }

    /// Hilo de salida. Siempre llena `n` muestras; devuelve false si tuvo que poner silencio.
    @discardableResult
    func leer(_ out: UnsafeMutablePointer<Float>, _ n: Int) -> Bool {
        let T = toques, w = escrito.load(ordering: .acquiring)
        var espera = Double(w - indice - T/2) - fraccion
        if !cebado {
            guard Double(w) >= objetivoContinuo + Double(T) else { return silencio(out, n) }
            espera = alinear(w) // conserva la deriva ya aprendida
            // Tras una pausa del micrófono, espera a que vuelva a entregar audio.
            guard espera > objetivo * 0.6 else { return silencio(out, n) }
            cebado = true
        }
        if espera > objetivo + 0.1 * frecEntrada { // retraso acumulado: descarta lo viejo
            espera = alinear(w)
            saltos.add(1, ordering: .relaxed)
        }
        let dt = Double(n) / frecSalida
        error += ((esperaContinua() - objetivoContinuo) / frecEntrada - error) * min(1, dt / 1.0)
        integral = max(-0.002, min(0.002, integral + 0.01 * error * dt))
        let ajuste = max(-0.003, min(0.003, 0.2 * error + integral))
        let paso = frecEntrada / frecSalida * (1 + ajuste)
        guard espera > Double(n) * paso + 1 else {
            cebado = false
            vacios.add(1, ordering: .relaxed)
            return silencio(out, n)
        }
        ajustePPM.store(Int(ajuste * 1e6), ordering: .relaxed)
        esperaMicros.store(Int((objetivo / frecEntrada + error) * 1e6), ordering: .relaxed)
        for i in 0..<n {
            let p = fraccion * Double(Self.fases), f = Int(p), m = Float(p - Double(f))
            let a = tabla + f*T, b = a + T, base = indice - T/2 + 1
            var s: Float = 0
            for k in 0..<T { s += buf[(base + k) & mascara] * (a[k] + m * (b[k] - a[k])) }
            out[i] = s
            fraccion += paso
            let e = Int(fraccion); indice += e; fraccion -= Double(e)
        }
        return true
    }

    /// Olvida el audio guardado y conserva la deriva aprendida. Solo con los dos dispositivos detenidos.
    func vaciar() {
        buf.update(repeating: 0, count: capacidad)
        cebado = false
    }

    private func esperaContinua() -> Double {
        Double(bitPattern: faseMic.load(ordering: .relaxed)) + ahora * frecEntrada
            - Double(indice + toques/2) - fraccion
    }

    /// Coloca la lectura a la distancia objetivo y devuelve las muestras disponibles.
    private func alinear(_ w: Int) -> Double {
        fraccion = 0; indice = 0
        indice = min(Int(esperaContinua() - objetivoContinuo), w - toques/2)
        error = 0
        return Double(w - indice - toques/2)
    }

    private func silencio(_ out: UnsafeMutablePointer<Float>, _ n: Int) -> Bool {
        out.update(repeating: 0, count: n); return false
    }
}
