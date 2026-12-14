import AppKit

/// Haptics and sounds for the moments where something happens: never for plain
/// hovering. Haptics are felt only while a finger is on a Force Touch trackpad,
/// so they belong to presses and drags. The sounds are made here in code (short,
/// quiet, under 120 ms), so there is nothing to license.
enum Cue {
    case pick       // history stack: a different card is picked
    case open       // history stack opens
    case aim        // a drag moves onto a new folder
    case spring     // a folder springs open under a drag
    case moved      // drop that moves
    case copied     // drop that copies
    case clip       // copy, cut, paste
    case jump       // jump from the history stack
    case fail       // something couldn't be done
    case hover      // the pointer moves onto a file or folder (Srivar asked for this)
    case treePick   // a folder picked in the tree
    case expand     // a tree folder opens
    case collapse   // a tree folder closes
    case section    // a tree section (Places, Cloud, Drives) opens or folds

    fileprivate var haptic: NSHapticFeedbackManager.FeedbackPattern? {
        switch self {
        case .pick, .aim, .hover, .treePick, .expand, .collapse: return .alignment
        case .section: return .levelChange
        case .open, .spring: return .levelChange
        case .moved, .copied: return .generic
        default: return nil
        }
    }
}

final class Feedback {
    static let shared = Feedback()
    private static let soundsKey = "sounds", hapticsKey = "haptics"

    var soundsOn: Bool {
        get { UserDefaults.standard.object(forKey: Feedback.soundsKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: Feedback.soundsKey) }
    }
    var hapticsOn: Bool {
        get { UserDefaults.standard.object(forKey: Feedback.hapticsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Feedback.hapticsKey) }
    }
    /// System Settings > Sound > "Play user interface sound effects".
    private var systemUISounds: Bool {
        (UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? Int ?? 1) != 0
    }

    private var sounds: [String: NSSound] = [:]

    /// Plays a sound even when it isn't tied to a cue: the preview when Sounds is
    /// switched on. Ignores the switch itself, but not the system setting.
    func preview() {
        guard systemUISounds else { return }
        sound("pop").play()
    }

    /// Debug: writes each sound as a WAV file into `dir` (--write-sounds).
    static func writeSounds(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for k in ["thunk", "pluck", "pop", "tick", "swish", "fail", "hover", "select", "open", "close", "section"] {
            try? Synth.wav(Synth.samples(k)).write(to: URL(fileURLWithPath: dir + "/" + k + ".wav"))
        }
        let ui = UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled")
        print("sounds=\(shared.soundsOn) haptics=\(shared.hapticsOn) uiaudio=\(String(describing: ui))")
        fflush(stdout)
    }

    private var lastHover: CFTimeInterval = 0

    func play(_ cue: Cue) {
        if cue == .hover {
            // At most one every 70 ms, so a fast sweep across rows is a soft
            // patter, not a buzz.
            let now = CACurrentMediaTime()
            if now - lastHover < 0.07 { return }
            lastHover = now
        }
        if hapticsOn, let h = cue.haptic {
            NSHapticFeedbackManager.defaultPerformer.perform(h, performanceTime: .now)
        }
        guard soundsOn, systemUISounds, let key = soundKey(cue) else {
            if cue == .fail { NSSound.beep() }
            return
        }
        let s = sound(key)
        if s.isPlaying { s.stop() }
        s.play()
    }

    private func soundKey(_ c: Cue) -> String? {
        switch c {
        case .moved: return "thunk"
        case .copied: return "pluck"
        case .spring: return "pop"
        case .clip: return "tick"
        case .jump: return "swish"
        case .hover: return "hover"
        case .treePick: return "select"
        case .expand: return "open"
        case .collapse: return "close"
        case .section: return "section"
        case .fail: return "fail"
        default: return nil
        }
    }

    private func sound(_ key: String) -> NSSound {
        if let s = sounds[key] { return s }
        let s = NSSound(data: Synth.wav(Synth.samples(key))) ?? NSSound()
        s.volume = key == "hover" ? 0.35 : (["select", "open", "close", "section"].contains(key) ? 0.55 : 0.9)
        sounds[key] = s
        return s
    }
}

/// Tiny synthesiser: mono 44.1 kHz, rendered once per sound.
private enum Synth {
    static let rate = 44_100.0

    static func samples(_ key: String) -> [Float] {
        switch key {
        case "thunk":   // a low knock whose pitch falls
            return render(0.09) { t, _ in
                let f = 90 + 60 * exp(-t / 0.02)
                return 0.9 * sin(2 * .pi * f * t) * exp(-t / 0.025)
            }
        case "pluck":   // lighter: a high note with one overtone
            return render(0.10) { t, _ in
                (0.55 * sin(2 * .pi * 880 * t) + 0.2 * sin(2 * .pi * 1320 * t)) * exp(-t / 0.035)
            }
        case "pop":     // a rising blip
            return render(0.07) { t, _ in
                let f = 420 + 500 * min(t / 0.03, 1)
                return 0.6 * sin(2 * .pi * f * t) * exp(-t / 0.022)
            }
        case "select":  // a light click, a touch brighter than hover
            return render(0.035) { t, _ in (0.6 * sin(2 * .pi * 1250 * t) + 0.2 * sin(2 * .pi * 2500 * t)) * exp(-t / 0.009) }
        case "open":    // a short chirp that rises
            return render(0.05) { t, _ in
                let f = 700 + 500 * (t / 0.05)
                return 0.55 * sin(2 * .pi * f * t) * exp(-t / 0.018)
            }
        case "close":   // the same chirp, falling
            return render(0.05) { t, _ in
                let f = 1200 - 500 * (t / 0.05)
                return 0.55 * sin(2 * .pi * f * t) * exp(-t / 0.018)
            }
        case "section": // lower and rounder: a knock on wood
            return render(0.06) { t, _ in (0.7 * sin(2 * .pi * 420 * t) + 0.15 * sin(2 * .pi * 1260 * t)) * exp(-t / 0.016) }
        case "hover":   // the softest touch: a short, low tap
            return render(0.03) { t, _ in 0.6 * sin(2 * .pi * 900 * t) * exp(-t / 0.008) }
        case "tick":    // a small wooden click: short, but long enough to hear
            return render(0.06) { t, _ in
                (0.7 * sin(2 * .pi * 1500 * t) + 0.3 * sin(2 * .pi * 3000 * t)) * exp(-t / 0.014)
            }
        case "swish":   // filtered noise that swells and falls
            var lp: Double = 0
            var seed: UInt32 = 0x9e37_79b9
            return render(0.11) { t, _ in
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let n = Double(seed >> 8) / Double(1 << 24) * 2 - 1
                let a = 0.05 + 0.25 * sin(.pi * t / 0.11)     // the filter opens mid-way
                lp += a * (n - lp)
                return 0.7 * lp * sin(.pi * t / 0.11)
            }
        default:        // "fail": two close low notes that beat, dull
            return render(0.12) { t, _ in
                0.45 * (sin(2 * .pi * 180 * t) + sin(2 * .pi * 191 * t)) * exp(-t / 0.05)
            }
        }
    }

    /// Renders `duration` seconds of `f(t, i)`, with a 1 ms fade-in and a 4 ms
    /// fade-out so nothing clicks.
    static func render(_ duration: Double, _ f: (Double, Int) -> Double) -> [Float] {
        let n = Int(duration * rate)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / rate
            let edge = min(t / 0.001, (duration - t) / 0.004, 1)
            out[i] = Float(max(-1, min(1, f(t, i) * edge)))
        }
        return out
    }

    /// 16-bit PCM WAV bytes.
    static func wav(_ s: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(s.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        for x in s { u16(UInt16(bitPattern: Int16(x * 32_000))) }
        return d
    }
}
