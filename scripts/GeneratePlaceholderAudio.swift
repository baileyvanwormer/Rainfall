// Generates Rainfall's placeholder audio (RF-201, RF-202, RF-207, RF-206).
//
// Everything here is synthesized, so it is free to ship and is replaced by
// licensed tracks later (RF-601). Output is loudness-normalized AAC (.m4a)
// plus the track manifest the app reads.
//
// Usage: scripts/generate-audio.sh   (compiles and runs this file)

import AVFoundation
import CryptoKit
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

// MARK: - Voices

func hz(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

func electricPiano(_ f: Double, decay: Double) -> (Double) -> Double {
    { t in
        let env = (1 - exp(-t / 0.004)) * exp(-t / decay)
        let trem = 1 + 0.12 * sin(twoPi * 4.2 * t)
        let tone = sin(twoPi * f * t)
            + 0.35 * sin(twoPi * 2 * f * t) * exp(-t / 0.25)
            + 0.08 * sin(twoPi * 3 * f * t) * exp(-t / 0.12)
        return tone * env * trem * 0.18
    }
}

func piano(_ f: Double, decay: Double) -> (Double) -> Double {
    { t in
        var v = 0.0
        for n in 1...6 {
            let nf = Double(n)
            let inharm = f * nf * sqrt(1 + 0.0004 * nf * nf)
            v += sin(twoPi * inharm * t) * exp(-t * nf * 0.9 / decay) / (nf * nf * 0.6 + 0.4)
        }
        let attack = 1 - exp(-t / 0.002)
        return v * attack * exp(-t / (decay * 1.6)) * 0.2
    }
}

func pad(_ f: Double, length: Double) -> (Double) -> Double {
    { t in
        let attack = min(1, t / 2.2), release = min(1, max(0, (length - t) / 2.2))
        let env = attack * attack * release
        let v = sin(twoPi * f * 0.997 * t) + sin(twoPi * f * 1.003 * t + 1.3)
            + 0.25 * sin(twoPi * f * 2.001 * t) + 0.12 * sin(twoPi * f * 0.5 * t)
        return v * env * 0.07
    }
}

func bass(_ f: Double, length: Double) -> (Double) -> Double {
    { t in
        let env = (1 - exp(-t / 0.01)) * exp(-t / 0.9) * min(1, max(0, (length - t) / 0.05))
        return (sin(twoPi * f * t) + 0.2 * sin(twoPi * 2 * f * t)) * env * 0.3
    }
}

func kick() -> (Double) -> Double {
    { t in
        let f = 45 + 80 * exp(-t / 0.03)
        return sin(twoPi * f * t) * exp(-t / 0.14) * 0.55
    }
}

func noiseHit(seed: UInt64, decay: Double, tone: Double, gain: Double) -> (Double) -> Double {
    var rng = Rng(seed: seed)
    var lp = 0.0
    let a = exp(-twoPi * tone / sampleRate)
    return { t in
        let n = rng.bipolar()
        lp = (1 - a) * n + a * lp
        return (n - lp) * exp(-t / decay) * gain
    }
}

func ping(_ f: Double) -> (Double) -> Double {
    { t in
        (sin(twoPi * f * t) + 0.3 * sin(twoPi * f * 2.01 * t)) * (1 - exp(-t / 0.01)) * exp(-t / 2.5) * 0.05
    }
}

// MARK: - Harmony

let maj7 = [0, 4, 7, 11], m7 = [0, 3, 7, 10], dom7 = [0, 4, 7, 10]
let maj9 = [0, 4, 7, 11, 14], m9 = [0, 3, 7, 10, 14], sus = [0, 5, 7, 12]

struct Chord { var root: Int; var shape: [Int]; var notes: [Int] { shape.map { root + $0 } } }

// MARK: - Genres

func lofi(seed: UInt64, bpm: Double, progression: [Chord], seconds: Double) -> Stereo {
    var rng = Rng(seed: seed)
    let out = Stereo(seconds: seconds)
    let beat = 60 / bpm, bar = beat * 4
    let swing = beat * 0.56
    var t = 0.0, barIndex = 0
    while t < seconds - bar {
        let chord = progression[barIndex % progression.count]
        for (k, note) in chord.notes.enumerated() {
            out.add(start: t + Double(k) * 0.012, length: bar * 1.1, pan: Double(k) * 0.15 - 0.2,
                    electricPiano(hz(note), decay: 1.6))
        }
        out.add(start: t + beat * 2.5, length: beat * 1.5, pan: 0.2, gain: 0.6,
                electricPiano(hz(chord.notes.last! + 12), decay: 0.5))
        out.add(start: t, length: beat * 1.8, bass(hz(chord.root - 12), length: beat * 1.8))
        out.add(start: t + beat * 2.5, length: beat * 1.4, bass(hz(chord.root - 12 + 7), length: beat * 1.4))
        out.add(start: t, length: 0.5, kick())
        out.add(start: t + beat * 2.5, length: 0.5, gain: 0.8, kick())
        for b in [1.0, 3.0] {
            out.add(start: t + beat * b, length: 0.4, noiseHit(seed: rng.state, decay: 0.07, tone: 900, gain: 0.25))
        }
        for e in 0..<8 {
            let at = t + Double(e / 2) * beat + (e % 2 == 1 ? swing : 0)
            out.add(start: at, length: 0.1, pan: 0.3,
                    noiseHit(seed: rng.state &+ UInt64(e), decay: 0.015, tone: 6000, gain: 0.07 * (e % 2 == 0 ? 1 : 0.6)))
        }
        t += bar
        barIndex += 1
    }
    // Vinyl crackle and hiss.
    out.add(start: 0, length: seconds, gain: 1) { _ in
        let n = rng.bipolar()
        return n * 0.004 + (rng.next() > 0.9993 ? rng.bipolar() * 0.25 : 0)
    }
    out.lowpass(cutoff: 5200)
    out.reverb(mix: 0.18)
    return out
}

func jazz(seed: UInt64, bpm: Double, progression: [Chord], seconds: Double) -> Stereo {
    var rng = Rng(seed: seed)
    let out = Stereo(seconds: seconds)
    let beat = 60 / bpm, bar = beat * 4
    var t = 0.0, barIndex = 0
    while t < seconds - bar {
        let chord = progression[barIndex % progression.count]
        let next = progression[(barIndex + 1) % progression.count]
        for at in [beat * 0.66, beat * 2.66] where rng.next() > 0.2 {
            for (k, note) in chord.notes.dropFirst().enumerated() {
                out.add(start: t + at + Double(k) * 0.008, length: beat * 1.6, pan: -0.25 + Double(k) * 0.12,
                        gain: 0.8, electricPiano(hz(note), decay: 0.7))
            }
        }
        // Walking bass: root, chord tone, chord tone, approach note.
        let walk = [chord.root, chord.root + chord.shape[1], chord.root + 7, next.root + rng.pick([-1, 1, 2])]
        for (k, note) in walk.enumerated() {
            out.add(start: t + Double(k) * beat, length: beat * 0.95, pan: 0.05, gain: 0.9,
                    bass(hz(note - 12), length: beat * 0.95))
        }
        // Brushed ride: ding, ding-da.
        for b in 0..<4 {
            out.add(start: t + Double(b) * beat, length: 0.6, pan: 0.4,
                    noiseHit(seed: rng.state &+ UInt64(b), decay: 0.18, tone: 7000, gain: 0.05))
            if b % 2 == 1 {
                out.add(start: t + Double(b) * beat + beat * 0.66, length: 0.3, pan: 0.4,
                        noiseHit(seed: rng.state &+ 99, decay: 0.08, tone: 7000, gain: 0.03))
            }
        }
        t += bar
        barIndex += 1
    }
    out.lowpass(cutoff: 7000)
    out.reverb(mix: 0.22, size: 1.15)
    return out
}

func pianoPiece(seed: UInt64, bpm: Double, progression: [Chord], seconds: Double) -> Stereo {
    var rng = Rng(seed: seed)
    let out = Stereo(seconds: seconds)
    let beat = 60 / bpm, bar = beat * 4
    var t = 0.0, barIndex = 0
    while t < seconds - bar {
        let chord = progression[barIndex % progression.count]
        out.add(start: t, length: bar * 1.5, pan: -0.2, piano(hz(chord.root - 12), decay: 2.5))
        let arp = chord.notes + [chord.notes[1] + 12]
        for e in 0..<8 {
            let note = e < 5 ? arp[e % arp.count] : arp[(8 - e) % arp.count]
            out.add(start: t + Double(e) * beat / 2 + rng.next() * 0.01, length: beat * 3,
                    pan: Double(e) * 0.06 - 0.1, gain: 0.55 + rng.next() * 0.15, piano(hz(note), decay: 1.3))
        }
        if barIndex % 2 == 1 {
            let top = rng.pick(chord.notes) + 12
            out.add(start: t + beat * 2, length: beat * 4, pan: 0.15, gain: 0.7, piano(hz(top), decay: 1.8))
        }
        t += bar
        barIndex += 1
    }
    out.reverb(mix: 0.3, size: 1.25)
    return out
}

func ambient(seed: UInt64, progression: [Chord], seconds: Double) -> Stereo {
    var rng = Rng(seed: seed)
    let out = Stereo(seconds: seconds)
    let span = 9.0
    var t = 0.0, index = 0
    while t < seconds - 2 {
        let chord = progression[index % progression.count]
        let length = min(span + 3, seconds - t)
        for (k, note) in chord.notes.enumerated() {
            out.add(start: t, length: length, pan: Double(k % 3) * 0.4 - 0.4, pad(hz(note), length: length))
        }
        out.add(start: t, length: length, pad(hz(chord.root - 12), length: length))
        t += span
        index += 1
    }
    let pentatonic = [0, 2, 4, 7, 9].map { 72 + $0 }
    var p = 1.0
    while p < seconds - 4 {
        out.add(start: p, length: 6, pan: rng.bipolar() * 0.7, ping(hz(rng.pick(pentatonic) + rng.pick([0, 12]))))
        p += 1.5 + rng.next() * 3.5
    }
    out.reverb(mix: 0.45, size: 1.4)
    return out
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

func sha256(_ url: URL) throws -> String {
    SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
}

struct TrackSpec {
    var id: String, title: String, artist: String, genre: String, bundled: Bool
    var render: () -> Stereo
}

let trackSeconds = 105.0
let specs: [TrackSpec] = [
    TrackSpec(id: "lofi-01", title: "Late Library", artist: "Kōdo", genre: "lofi", bundled: true) {
        lofi(seed: 1, bpm: 74, progression: [Chord(root: 50, shape: m9), Chord(root: 55, shape: dom7), Chord(root: 48, shape: maj9), Chord(root: 57, shape: m7)], seconds: trackSeconds)
    },
    TrackSpec(id: "lofi-02", title: "Window Seat", artist: "Mori Tapes", genre: "lofi", bundled: true) {
        lofi(seed: 2, bpm: 70, progression: [Chord(root: 53, shape: maj7), Chord(root: 52, shape: m7), Chord(root: 50, shape: m9), Chord(root: 55, shape: sus)], seconds: trackSeconds)
    },
    TrackSpec(id: "lofi-03", title: "Index Cards", artist: "Kōdo", genre: "lofi", bundled: false) {
        lofi(seed: 3, bpm: 78, progression: [Chord(root: 51, shape: maj9), Chord(root: 48, shape: m9), Chord(root: 53, shape: m7), Chord(root: 46, shape: dom7)], seconds: trackSeconds)
    },
    TrackSpec(id: "jazz-01", title: "Blue Hour Booth", artist: "The Quiet Set", genre: "jazz", bundled: true) {
        jazz(seed: 4, bpm: 96, progression: [Chord(root: 50, shape: m9), Chord(root: 55, shape: dom7), Chord(root: 48, shape: maj7), Chord(root: 45, shape: dom7)], seconds: trackSeconds)
    },
    TrackSpec(id: "jazz-02", title: "Second Pour", artist: "Ellis Brook Trio", genre: "jazz", bundled: true) {
        jazz(seed: 5, bpm: 88, progression: [Chord(root: 53, shape: maj9), Chord(root: 50, shape: m7), Chord(root: 52, shape: m7), Chord(root: 57, shape: dom7)], seconds: trackSeconds)
    },
    TrackSpec(id: "jazz-03", title: "Awning", artist: "The Quiet Set", genre: "jazz", bundled: false) {
        jazz(seed: 6, bpm: 92, progression: [Chord(root: 48, shape: m9), Chord(root: 53, shape: dom7), Chord(root: 46, shape: maj9), Chord(root: 51, shape: maj7)], seconds: trackSeconds)
    },
    TrackSpec(id: "piano-01", title: "Margins", artist: "Hana Ito", genre: "piano", bundled: true) {
        pianoPiece(seed: 7, bpm: 66, progression: [Chord(root: 60, shape: maj7), Chord(root: 57, shape: m7), Chord(root: 53, shape: maj9), Chord(root: 55, shape: sus)], seconds: trackSeconds)
    },
    TrackSpec(id: "piano-02", title: "Slow Ink", artist: "Owen Lark", genre: "piano", bundled: true) {
        pianoPiece(seed: 8, bpm: 60, progression: [Chord(root: 57, shape: m9), Chord(root: 53, shape: maj7), Chord(root: 60, shape: maj7), Chord(root: 55, shape: dom7)], seconds: trackSeconds)
    },
    TrackSpec(id: "piano-03", title: "Reading Lamp", artist: "Hana Ito", genre: "piano", bundled: false) {
        pianoPiece(seed: 9, bpm: 63, progression: [Chord(root: 62, shape: m7), Chord(root: 55, shape: dom7), Chord(root: 60, shape: maj9), Chord(root: 57, shape: m7)], seconds: trackSeconds)
    },
    TrackSpec(id: "ambient-01", title: "Low Cloud", artist: "Fieldnote", genre: "ambient", bundled: true) {
        ambient(seed: 10, progression: [Chord(root: 52, shape: sus), Chord(root: 48, shape: maj9), Chord(root: 55, shape: maj7), Chord(root: 50, shape: m9)], seconds: trackSeconds)
    },
    TrackSpec(id: "ambient-02", title: "Still Water", artist: "Nils Aune", genre: "ambient", bundled: true) {
        ambient(seed: 11, progression: [Chord(root: 50, shape: maj9), Chord(root: 45, shape: m9), Chord(root: 53, shape: sus), Chord(root: 48, shape: maj7)], seconds: trackSeconds)
    },
    TrackSpec(id: "ambient-03", title: "Fog Line", artist: "Fieldnote", genre: "ambient", bundled: false) {
        ambient(seed: 12, progression: [Chord(root: 47, shape: m9), Chord(root: 52, shape: sus), Chord(root: 45, shape: maj9), Chord(root: 50, shape: maj7)], seconds: trackSeconds)
    },
]

let args = CommandLine.arguments
guard args.count == 3 else {
    print("usage: GeneratePlaceholderAudio <bundle-audio-dir> <remote-content-dir>")
    exit(1)
}
let bundleDir = URL(fileURLWithPath: args[1])
let remoteDir = URL(fileURLWithPath: args[2])
let fm = FileManager.default
try fm.createDirectory(at: bundleDir, withIntermediateDirectories: true)
try fm.createDirectory(at: remoteDir.appendingPathComponent("tracks"), withIntermediateDirectories: true)

let rainAudio = rain(seconds: 40)
rainAudio.normalize(rmsDB: -21)
try writeM4A(rainAudio, to: bundleDir.appendingPathComponent("rain-loop.m4a"))
print("rain-loop.m4a")

let bellAudio = bell()
bellAudio.normalize(rmsDB: -22)
try writeM4A(bellAudio, to: bundleDir.appendingPathComponent("bell.m4a"))
print("bell.m4a")

var entries: [[String: Any]] = []
for spec in specs {
    let audio = spec.render()
    audio.fade(inSeconds: 1.5, outSeconds: 3)
    audio.normalize(rmsDB: -19)
    let name = "\(spec.id).m4a"
    let url = spec.bundled ? bundleDir.appendingPathComponent(name) : remoteDir.appendingPathComponent("tracks/\(name)")
    try writeM4A(audio, to: url)
    entries.append([
        "id": spec.id, "title": spec.title, "artist": spec.artist, "genre": spec.genre,
        "duration": trackSeconds, "file": "tracks/\(name)", "sha256": try sha256(url),
        "license": "placeholder-synth-2026", "bundled": spec.bundled,
    ])
    print(name)
}

let manifest: [String: Any] = ["version": 1, "tracks": entries]
let json = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
try json.write(to: bundleDir.appendingPathComponent("manifest.json"))
try json.write(to: remoteDir.appendingPathComponent("manifest.json"))
print("manifest.json")
