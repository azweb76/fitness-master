import AudioToolbox
import Foundation

enum PhoneRepTempoCue {
    private static let lift = sound(named: "RepTempoClick")
    private static let drop = sound(named: "RepTempoDrop")

    private static func sound(named name: String) -> SystemSoundID? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
        var id: SystemSoundID = 0
        return AudioServicesCreateSystemSoundID(url as CFURL, &id) == kAudioServicesNoError ? id : nil
    }

    static func play(_ phase: RepTempo.Phase) {
        if let sound = phase == .lift ? lift : drop { AudioServicesPlaySystemSound(sound) }
    }
}
