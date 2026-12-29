import AVFoundation

@MainActor
enum WatchRepTempoCue {
    private static let lift = player(named: "RepTempoClick")
    private static let drop = player(named: "RepTempoDrop")

    static func play(_ phase: RepTempo.Phase) {
        let audio = AVAudioSession.sharedInstance()
        if audio.category == .soloAmbient { try? audio.setCategory(.ambient) }
        guard let cue = phase == .lift ? lift : drop else { return }
        cue.currentTime = 0
        cue.play()
    }

    private static func player(named name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }
}
