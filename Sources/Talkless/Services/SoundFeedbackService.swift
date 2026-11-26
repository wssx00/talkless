import AppKit
import Foundation

/// Reproduce sonidos sutiles nativos de macOS al invocar y al finalizar el dictado.
@MainActor
final class SoundFeedbackService {
    static let availableSounds: [String] = [
        "Tink",
        "Pop",
        "Glass",
        "Ping",
        "Purr",
        "Blow",
        "Morse",
        "Hero",
        "Submarine"
    ]

    func play(named name: String, volume: Float = 0.45) {
        let sound: NSSound?
        if let namedSound = NSSound(named: NSSound.Name(name)) {
            sound = namedSound.copy() as? NSSound ?? namedSound
        } else {
            let path = "/System/Library/Sounds/\(name).aiff"
            sound = NSSound(contentsOfFile: path, byReference: true)
        }
        guard let sound else { return }
        sound.volume = volume
        sound.play()
    }
}
