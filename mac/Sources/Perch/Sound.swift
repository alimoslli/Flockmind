import AppKit
import AVFoundation

// Bird Choir: every kind of bird has its own short chirp, made in code (no sound files). It plays when you
// double-click a bird, when an egg lands in the nest, and when a bird flies to you. Settings › Sounds and fun turns
// it off.

final class Choir {
    var on = true
    private var cache: [String: Data] = [:]
    private var players: [AVAudioPlayer] = []
    private var lastAt = Date.distantPast

    /// Plays this bird's chirp, softly. Never more than one every tenth of a second, so a busy moment isn't noisy.
    func chirp(_ kind: String) {
        guard on, Date().timeIntervalSince(lastAt) > 0.06 else { return }
        lastAt = Date()
        guard let data = cache[kind] ?? make(kind) else { return }
        cache[kind] = data
        // Played through the Mac's audio player (a few can overlap), loud enough to hear over music.
        guard let player = try? AVAudioPlayer(data: data) else { return }
        player.volume = 0.8
        player.prepareToPlay()
        player.play()
        players = players.filter { $0.isPlaying } + [player]
    }

    /// A chirp: one to three quick notes that sweep up and fall back, with a little trill, pitched by the bird.
    private func make(_ kind: String) -> Data? {
        let index = max(0, kindOrder.firstIndex(of: kind) ?? 0)
        let rate = 22_050.0
        // Each bird gets its own pitch, number of notes, note length and trill.
        let base = 1_400.0 + Double((index * 389) % 2_300)
        let notes = 1 + (index * 7) % 3
        let noteLength = 0.09 + Double((index * 13) % 5) * 0.015
        let gap = 0.04
        let trill = 18.0 + Double((index * 11) % 4) * 9
        let big = ["goose", "turkey", "rooster", "crow", "peacock"].contains(kind)
        let pitch = big ? base * 0.55 : base
        var samples: [Int16] = []
        for n in 0..<notes {
            let count = Int(noteLength * rate)
            let lift = 1.0 + Double(n) * 0.12
            for i in 0..<count {
                let t = Double(i) / rate
                let p = Double(i) / Double(count)
                // Up then down, like a real chirp; an envelope so it never clicks.
                let sweep = pitch * lift * (1 + 0.6 * sin(p * .pi)) + sin(t * 2 * .pi * trill) * 120
                let envelope = sin(p * .pi) * (1 - p * 0.3)
                let phase = 2 * .pi * sweep * t
                let value = (sin(phase) * 0.8 + sin(phase * 2) * 0.2) * envelope
                samples.append(Int16(max(-1, min(1, value)) * 28_000))
            }
            samples += [Int16](repeating: 0, count: Int(gap * rate))
        }
        return wav(samples, rate: Int(rate))
    }

    /// A plain WAV file in memory: 16-bit, one channel.
    private func wav(_ samples: [Int16], rate: Int) -> Data {
        var data = Data()
        func put32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func put16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        let bytes = samples.count * 2
        data.append("RIFF".data(using: .ascii)!); put32(UInt32(36 + bytes))
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!); put32(16); put16(1); put16(1)
        put32(UInt32(rate)); put32(UInt32(rate * 2)); put16(2); put16(16)
        data.append("data".data(using: .ascii)!); put32(UInt32(bytes))
        for s in samples { put16(UInt16(bitPattern: s)) }
        return data
    }
}
