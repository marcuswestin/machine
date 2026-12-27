import AVFoundation

enum ClipPlayback {
    /// Only configure the session in response to an explicit Play action.
    /// Media playback works in Silent Mode and leaves other audio undisturbed.
    static func play(_ url: URL, from offset: TimeInterval = 0) throws -> AVAudioPlayer {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        let player = try AVAudioPlayer(contentsOf: url)
        player.currentTime = offset
        guard player.play() else {
            throw NSError(domain: "ClipPlayback", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Playback unavailable. Check your audio output."])
        }
        return player
    }
}
