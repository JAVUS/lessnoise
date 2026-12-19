// Mide el motor AUSoundIsolation: latencia real, alineación de la mezcla y frecuencias admitidas. No usa micrófono.
import AudioToolbox
import Foundation

final class Src { var x: [Float] = []; var i = 0 }
func render(_ x: [Float], sr: Double, mix: Float, quality: Float = 1, block: Int = 256) -> ([Float], Double, Double)? {
    var d = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
                                      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
    guard let c = AudioComponentFindNext(nil, &d) else { print("sin motor"); return nil }
    var u: AudioUnit?
    guard AudioComponentInstanceNew(c, &u) == noErr, let au = u else { return nil }
    defer { AudioUnitUninitialize(au); AudioComponentInstanceDispose(au) }
    var f = AudioStreamBasicDescription(mSampleRate: sr, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
    let fs = UInt32(MemoryLayout.size(ofValue: f))
    var st = AudioUnitSetProperty(au, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, fs)
    if st != noErr { print("formato entrada \(sr): \(st)"); return nil }
    st = AudioUnitSetProperty(au, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &f, fs)
    if st != noErr { print("formato salida \(sr): \(st)"); return nil }
    var m = UInt32(4096)
    AudioUnitSetProperty(au, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &m, 4)
    let src = Src(); src.x = x
    var cb = AURenderCallbackStruct(inputProc: { ref, _, _, _, n, abl in
        let s = Unmanaged<Src>.fromOpaque(ref).takeUnretainedValue()
        let p = UnsafeMutableAudioBufferListPointer(abl!)[0].mData!.assumingMemoryBound(to: Float.self)
        for k in 0..<Int(n) { p[k] = s.i < s.x.count ? s.x[s.i] : 0; s.i += 1 }
        return noErr
    }, inputProcRefCon: Unmanaged.passUnretained(src).toOpaque())
    AudioUnitSetProperty(au, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout.size(ofValue: cb)))
    AudioUnitSetParameter(au, 0, kAudioUnitScope_Global, 0, mix, 0)
    let sq = AudioUnitSetParameter(au, 1, kAudioUnitScope_Global, 0, quality, 0)
    if sq != noErr { print("calidad \(quality): \(sq)") }
    st = AudioUnitInitialize(au)
    if st != noErr { print("iniciar \(sr): \(st)"); return nil }
    var lat = 0.0, ls = UInt32(8)
    AudioUnitGetProperty(au, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &lat, &ls)
    var out = [Float](repeating: 0, count: x.count)
    var ts = AudioTimeStamp(); ts.mFlags = .sampleTimeValid
    let t0 = Date(); var worst = 0.0, i = 0
    while i + block <= x.count {
        let t = Date()
        out.withUnsafeMutableBufferPointer { b in
            var abl = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(block*4), mData: b.baseAddress! + i))
            var fl = AudioUnitRenderActionFlags()
            let r = AudioUnitRender(au, &fl, &ts, 0, UInt32(block), &abl)
            if r != noErr { print("render \(r)"); exit(1) }
            if abl.mBuffers.mData != UnsafeMutableRawPointer(b.baseAddress! + i) { memcpy(b.baseAddress! + i, abl.mBuffers.mData, block*4) }
        }
        worst = max(worst, Date().timeIntervalSince(t)); ts.mSampleTime += Double(block); i += block
    }
    _ = t0
    return (out, lat, worst)
}
func lag(_ a: [Float], _ b: [Float], max m: Int) -> (Int, Float) { // retraso de b respecto de a
    var best = (0, Float(0)); let n = min(a.count, b.count) - m
    var ea: Float = 0, eb: Float = 0
    for i in stride(from: 0, to: n, by: 1) { ea += a[i]*a[i]; eb += b[i]*b[i] }
    for d in 0..<m { var s: Float = 0; for i in stride(from: 0, to: n, by: 3) { s += a[i]*b[i+d] }
        let c = 3*s / (sqrt(ea*eb) + 1e-12); if abs(c) > abs(best.1) { best = (d, c) } }
    return best
}
func db(_ x: ArraySlice<Float>) -> Float { 10*log10(x.reduce(0){$0+$1*$1}/Float(x.count)+1e-12) }

var g = SystemRandomNumberGenerator()
for sr in [16000.0, 44100, 48000] {
    let n = Int(sr*3); let noise = (0..<n).map { _ in Float.random(in: -0.1...0.1, using: &g) }
    for mix in [Float(0), 50, 100] {
        guard let (o, l, w) = render(noise, sr: sr, mix: mix) else { break }
        let (d, c) = lag(noise, o, max: Int(sr*0.12))
        print(String(format: "sr=%.0f mezcla=%.0f latencia declarada=%.1f ms  medida=%.1f ms (corr %.3f)  nivel ent %.1f dB sal %.1f dB  peor bloque %.2f ms",
                     sr, mix, l*1000, Double(d)/sr*1000, c, db(noise[n/2..<n]), db(o[n/2..<n]), w*1000))
    }
}
if let (o, l, w) = render((0..<144000).map { _ in Float.random(in: -0.1...0.1, using: &g) }, sr: 48000, mix: 100, quality: 0) {
    print(String(format: "alta calidad: latencia %.1f ms  salida %.1f dB  peor bloque %.2f ms", l*1000, db(o[72000..<144000]), w*1000))
}
