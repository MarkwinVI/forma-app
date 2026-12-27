import AVFoundation
import Flutter

/// Plays the rest-over chime as audio rather than as a notification sound,
/// over the `forma/rest_chime` method channel (`schedule`, `cancel`).
///
/// A notification sound is muted by the ring/silent switch. Audio in the
/// playback category is not, and it mixes over whatever is already playing,
/// so the chime reaches headphones on top of the user's music. The chime is
/// queued on the audio clock when rest starts; with the `audio` background
/// mode that pending playback is what lets it sound with the phone locked.
final class RestChimePlayer: NSObject, AVAudioPlayerDelegate {
    private let channel: FlutterMethodChannel
    private var player: AVAudioPlayer?

    /// The audio session as the app had it before the chime borrowed it,
    /// put back afterwards so nothing else in the app changes how it plays.
    private var savedCategory: AVAudioSession.Category?
    private var savedMode: AVAudioSession.Mode = .default
    private var savedOptions: AVAudioSession.CategoryOptions = []

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(
            name: "forma/rest_chime",
            binaryMessenger: messenger
        )
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in
            switch call.method {
            case "schedule":
                let args = call.arguments as? [String: Any]
                let endsAtMs = (args?["endsAtMs"] as? NSNumber)?.doubleValue
                result(self?.schedule(endsAtMs: endsAtMs) ?? false)
            case "cancel":
                self?.stop()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    /// Queues the chime for the given wall-clock time. Returns whether it
    /// is queued; on false the caller keeps its own sound.
    private func schedule(endsAtMs: Double?) -> Bool {
        player?.stop()
        player = nil
        guard let endsAtMs = endsAtMs,
              let url = Bundle.main.url(
                forResource: "rest_over",
                withExtension: "caf"
              )
        else {
            stop()
            return false
        }
        let delay = Date(timeIntervalSince1970: endsAtMs / 1000)
            .timeIntervalSinceNow
        guard delay > 0 else {
            stop()
            return false
        }

        let session = AVAudioSession.sharedInstance()
        do {
            if savedCategory == nil {
                savedCategory = session.category
                savedMode = session.mode
                savedOptions = session.categoryOptions
            }
            try session.setCategory(
                .playback,
                mode: .default,
                options: [.mixWithOthers]
            )
            try session.setActive(true)
            let next = try AVAudioPlayer(contentsOf: url)
            next.delegate = self
            next.prepareToPlay()
            guard next.play(atTime: next.deviceCurrentTime + delay) else {
                stop()
                return false
            }
            player = next
            return true
        } catch {
            stop()
            return false
        }
    }

    /// Drops any queued chime and hands the audio session back.
    private func stop() {
        player?.stop()
        player = nil
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        if let category = savedCategory {
            try? session.setCategory(
                category,
                mode: savedMode,
                options: savedOptions
            )
            savedCategory = nil
        }
    }

    func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer,
        successfully flag: Bool
    ) {
        guard player === self.player else { return }
        stop()
    }
}
