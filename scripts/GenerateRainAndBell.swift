// Generates Rainfall's rain loop and transition bell (RF-202, RF-207).
//
// Both are synthesized, so they're free to ship. Music comes from scripts/import_music.py.
// Output is loudness-normalized AAC (.m4a).
//
// Usage: scripts/generate-audio.sh   (compiles and runs this file)

import AVFoundation
import Foundation

let sampleRate = 44_100.0
let twoPi = 2.0 * Double.pi

// MARK: - Buffers and randomness

struct Rng {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func bipolar() -> Double { next() * 2 - 1 }
    mutating func pick<T>(_ items: [T]) -> T { items[Int(next() * Double(items.count)) % items.count] }
}

final class Stereo {
    var left: [Double]
    var right: [Double]
    var count: Int { left.count }

    init(seconds: Double) {
        let n = Int(seconds * sampleRate)
        left = Array(repeating: 0, count: n)
        right = Array(repeating: 0, count: n)
    }

    /// Adds a mono voice rendered by `sample(t)` (t in seconds from `start`), panned -1...1.
    func add(start: Double, length: Double, pan: Double = 0, gain: Double = 1, _ sample: (Double) -> Double) {
        let first = max(0, Int(start * sampleRate))
        let last = min(count, Int((start + length) * sampleRate))
        guard first < last else { return }
        let angle = (pan + 1) * Double.pi / 4
        let gl = cos(angle) * gain, gr = sin(angle) * gain
        for i in first..<last {
            let v = sample(Double(i) / sampleRate - start)
            left[i] += v * gl
            right[i] += v * gr
        }
    }

    func lowpass(cutoff: Double) {
        let a = exp(-twoPi * cutoff / sampleRate)
        var l = 0.0, r = 0.0
        for i in 0..<count {
            l = (1 - a) * left[i] + a * l
            r = (1 - a) * right[i] + a * r
            left[i] = l
            right[i] = r
        }
    }

    /// Small Schroeder reverb: four combs and two allpasses per channel.
    func reverb(mix: Double, size: Double = 1) {
        func process(_ input: [Double], offsets: [Int]) -> [Double] {
            var out = Array(repeating: 0.0, count: input.count)
            for (k, base) in [1557, 1617, 1491, 1422].enumerated() {
                let d = Int(Double(base + offsets[k]) * size)
                var buf = Array(repeating: 0.0, count: d)
                var idx = 0, lp = 0.0
                for i in 0..<input.count {
                    let y = buf[idx]
                    lp = y * 0.7 + lp * 0.3
                    buf[idx] = input[i] + lp * 0.84
                    idx = (idx + 1) % d
                    out[i] += y * 0.25
                }
            }
            for base in [225, 556] {
                var buf = Array(repeating: 0.0, count: base)
                var idx = 0
                for i in 0..<out.count {
                    let b = buf[idx]
                    let y = -out[i] + b
                    buf[idx] = out[i] + b * 0.5
                    idx = (idx + 1) % base
                    out[i] = y
                }
            }
            return out
        }
        let wl = process(left, offsets: [0, 0, 0, 0])
        let wr = process(right, offsets: [23, 23, 23, 23])
        for i in 0..<count {
            left[i] = left[i] * (1 - mix) + wl[i] * mix
            right[i] = right[i] * (1 - mix) + wr[i] * mix
        }
    }

    func fade(inSeconds: Double, outSeconds: Double) {
        let fi = Int(inSeconds * sampleRate), fo = Int(outSeconds * sampleRate)
        for i in 0..<min(fi, count) {
            let g = sin(Double(i) / Double(fi) * Double.pi / 2)
            left[i] *= g
            right[i] *= g
        }
        for i in 0..<min(fo, count) {
            let g = sin(Double(i) / Double(fo) * Double.pi / 2)
            left[count - 1 - i] *= g
            right[count - 1 - i] *= g
        }
    }

    /// RMS loudness normalization with a soft limiter, so producers match (RF-206).
    func normalize(rmsDB: Double) {
        var sum = 0.0
        for i in 0..<count { sum += left[i] * left[i] + right[i] * right[i] }
        let rms = sqrt(sum / Double(max(1, count * 2)))
        guard rms > 0 else { return }
        let gain = pow(10, rmsDB / 20) / rms
        for i in 0..<count {
            left[i] = tanh(left[i] * gain * 1.1) / 1.1
            right[i] = tanh(right[i] * gain * 1.1) / 1.1
        }
    }
}

// MARK: - Rain and bell

/// A seamless rain loop: stationary noise, then the tail is crossfaded into the head
/// so the loop point is inaudible (RF-202).
func rain(seconds: Double) -> Stereo {
    let overlap = 4.0
    let raw = Stereo(seconds: seconds + overlap)
    for (channel, seed) in [(0, UInt64(11)), (1, UInt64(29))] {
        var rng = Rng(seed: seed)
        var b0 = 0.0, b1 = 0.0, b2 = 0.0, brown = 0.0, lp = 0.0
        var drop = 0.0, dropEnv = 0.0, dropLP = 0.0
        for i in 0..<raw.count {
            let white = rng.bipolar()
            b0 = 0.99765 * b0 + white * 0.0990460
            b1 = 0.96300 * b1 + white * 0.2965164
            b2 = 0.57000 * b2 + white * 1.0526913
            let pink = (b0 + b1 + b2 + white * 0.1848) * 0.12
            brown = (brown + white * 0.02) * 0.995
            let t = Double(i) / sampleRate
            let swell = 1 + 0.12 * sin(twoPi * 0.05 * t + Double(channel)) + 0.06 * sin(twoPi * 0.13 * t)
            lp = 0.55 * pink + 0.45 * lp
            // Sparse close droplets.
            if rng.next() > 0.99955 { dropEnv = 0.25 + rng.next() * 0.35 }
            dropEnv *= 0.9985
            drop = rng.bipolar() * dropEnv
            dropLP = 0.3 * drop + 0.7 * dropLP
            let v = (lp * 0.8 + brown * 0.9) * swell + (drop - dropLP) * 0.2
            if channel == 0 { raw.left[i] = v } else { raw.right[i] = v }
        }
    }
    let out = Stereo(seconds: seconds)
    let n = out.count, o = Int(overlap * sampleRate)
    for i in 0..<n {
        var l = raw.left[i], r = raw.right[i]
        if i < o {
            let x = Double(i) / Double(o)
            let gIn = sin(x * Double.pi / 2), gOut = cos(x * Double.pi / 2)
            l = raw.left[i] * gIn + raw.left[n + i] * gOut
            r = raw.right[i] * gIn + raw.right[n + i] * gOut
        }
        out.left[i] = l
        out.right[i] = r
    }
    out.lowpass(cutoff: 9000)
    return out
}

/// A soft, short bell (RF-207): inharmonic partials with gentle decay, under 3 seconds.
func bell() -> Stereo {
    let out = Stereo(seconds: 2.8)
    let base = 784.0
    let partials: [(Double, Double, Double)] = [(0.5, 0.35, 2.2), (1, 1, 1.6), (2.4, 0.4, 0.9), (3.7, 0.18, 0.5), (5.3, 0.08, 0.3)]
    out.add(start: 0, length: 2.8) { t in
        var v = 0.0
        for (ratio, amp, decay) in partials { v += sin(twoPi * base * ratio * t) * amp * exp(-t / decay) }
        return v * (1 - exp(-t / 0.003)) * min(1, (2.8 - t) / 0.4) * 0.25
    }
    out.reverb(mix: 0.25)
    return out
}

// MARK: - Output

func writeM4A(_ audio: Stereo, to url: URL) throws {
    try? FileManager.default.removeItem(at: url)
    let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: 2,
        AVEncoderBitRateKey: 160_000,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    let chunk = 8192
    var offset = 0
    while offset < audio.count {
        let n = min(chunk, audio.count - offset)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buffer.frameLength = AVAudioFrameCount(n)
        let l = buffer.floatChannelData![0], r = buffer.floatChannelData![1]
        for i in 0..<n {
            l[i] = Float(audio.left[offset + i])
            r[i] = Float(audio.right[offset + i])
        }
        try file.write(from: buffer)
        offset += n
    }
}

let args = CommandLine.arguments
guard args.count == 2 else {
    print("usage: GenerateRainAndBell <bundle-audio-dir>")
    exit(1)
}
let bundleDir = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: bundleDir, withIntermediateDirectories: true)

let rainAudio = rain(seconds: 40)
rainAudio.normalize(rmsDB: -21)
try writeM4A(rainAudio, to: bundleDir.appendingPathComponent("rain-loop.m4a"))
print("rain-loop.m4a")

let bellAudio = bell()
bellAudio.normalize(rmsDB: -22)
try writeM4A(bellAudio, to: bundleDir.appendingPathComponent("bell.m4a"))
print("bell.m4a")
