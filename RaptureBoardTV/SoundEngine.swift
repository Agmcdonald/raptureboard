import AVFoundation
import Foundation
import RaptureBoardCore

/// Plays the board's mechanical audio. All *decisions* live in
/// `SoundPolicy` (pure, unit-tested); this type is only the AVAudioEngine
/// plumbing that obeys them.
///
/// Design notes:
///  * Buffers are decoded once at startup and reused. Creating an
///    `AVAudioPlayer` per click would allocate and hit the filesystem 132
///    times a transition.
///  * A fixed voice pool with a polyphony cap keeps a full-board transition
///    from turning into a machine-gun of clipping clicks.
///  * When a transition changes many tiles at once, one recorded dense bed
///    replaces the per-step clicks entirely — cheaper and more convincing
///    than stacking a hundred one-shots.
@MainActor
final class SoundEngine {

    private final class Voice {
        let player: AVAudioPlayerNode
        let varispeed: AVAudioUnitVarispeed
        /// When this voice's current sample finishes.
        ///
        /// Occupancy is tracked by the clock rather than by `scheduleBuffer`
        /// completion handlers. Those handlers are not guaranteed to fire for a
        /// buffer that gets interrupted, and a single missed callback used to
        /// leak the active count upward permanently — after enough leaks the
        /// polyphony cap silenced everything, which is exactly why audio stopped
        /// partway through a long reel while tiles kept flipping. Sample
        /// durations are known exactly, so no callback is needed.
        var busyUntil: Date = .distantPast

        init(player: AVAudioPlayerNode, varispeed: AVAudioUnitVarispeed) {
            self.player = player
            self.varispeed = varispeed
        }
    }

    private let engine = AVAudioEngine()
    private let policy: SoundPolicy
    private var voices: [Voice] = []
    private var clickBuffers: [AVAudioPCMBuffer] = []
    private var bedBuffer: AVAudioPCMBuffer?
    private var bedPlayer = AVAudioPlayerNode()

    private var impactCount = 0
    private var isPrepared = false

    /// TV-local preference; the board still animates when sound is off.
    var isEnabled = true

    /// Buffers scheduled onto a stopped engine are discarded, so every trigger
    /// checks the engine is actually running rather than merely built.
    private var isReadyToPlay: Bool { isPrepared && engine.isRunning }

    init(policy: SoundPolicy = .standard) {
        self.policy = policy
    }

    // MARK: - Lifecycle

    /// Decode assets and build the audio graph. Safe to call more than once.
    func prepare() {
        guard !isPrepared else { return }
        configureSession()

        clickBuffers = (1...5).compactMap { loadBuffer(named: "flap_\($0)") }
        bedBuffer = loadBuffer(named: "board_transition_bed")

        guard let format = clickBuffers.first?.format else {
            // No audio assets in the bundle: run silent rather than crash.
            return
        }

        for _ in 0..<policy.maxVoices {
            let player = AVAudioPlayerNode()
            let varispeed = AVAudioUnitVarispeed()
            engine.attach(player)
            engine.attach(varispeed)
            engine.connect(player, to: varispeed, format: format)
            engine.connect(varispeed, to: engine.mainMixerNode, format: format)
            voices.append(Voice(player: player, varispeed: varispeed))
        }

        engine.attach(bedPlayer)
        engine.connect(bedPlayer, to: engine.mainMixerNode, format: bedBuffer?.format ?? format)

        isPrepared = true
        observeInterruptions()
        startEngine()
    }

    /// Tear down for good (the board is going away).
    ///
    /// Deliberately *not* called when the app merely goes to the background.
    /// Stopping and restarting the engine around every trip to the Home screen
    /// proved fragile — the restart can fail quietly and leave the board
    /// looking alive but silent. tvOS suspends a background app anyway, so
    /// there is nothing to gain by tearing down first.
    func stop() {
        guard isPrepared else { return }
        engine.stop()
        voices.forEach { $0.busyUntil = .distantPast }
    }

    /// Make the engine playable again. Idempotent and safe to call on every
    /// foreground, whether or not anything actually went wrong.
    func resumeAfterInterruption() {
        guard isPrepared else {
            // Never built, or the build failed. Try again now.
            prepare()
            return
        }
        // The session is deactivated for us while another app holds audio, and
        // player nodes stop with the engine, so both need restoring — checking
        // isRunning alone is not enough.
        if !engine.isRunning {
            startEngine()
        } else {
            configureSession()
            restartPlayers()
        }
        voices.forEach { $0.busyUntil = .distantPast }
    }

    /// A node that isn't playing silently swallows every buffer scheduled onto
    /// it, so this is what actually keeps the board audible after an
    /// interruption.
    private func restartPlayers() {
        for voice in voices where !voice.player.isPlaying {
            voice.player.play()
        }
        if !bedPlayer.isPlaying { bedPlayer.play() }
    }

    /// Bring the engine up and put every player node back into playback.
    ///
    /// Restarting the players is not optional: `engine.stop()` stops the nodes
    /// attached to it, and a node that isn't playing silently swallows every
    /// buffer scheduled onto it. That is exactly how the board could look alive
    /// and sound dead after returning from the Home screen.
    private func startEngine() {
        configureSession()
        do {
            engine.prepare()
            try engine.start()
            restartPlayers()
        } catch {
            // Audio is a nicety; never take the board down with it.
        }
    }

    /// Another app took the audio session (Siri, a video, AirPlay). The system
    /// tells us when it ends; without this the board stays silent until the
    /// next foreground.
    private func observeInterruptions() {
        #if !os(macOS)
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                AVAudioSession.InterruptionType(rawValue: raw) == .ended
            else { return }
            Task { @MainActor in self?.resumeAfterInterruption() }
        }
        #endif
    }

    private func configureSession() {
        #if !os(macOS)
        // .ambient: the board never interrupts the user's own music, and it
        // honours system silencing.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        #endif
    }

    private func loadBuffer(named name: String) -> AVAudioPCMBuffer? {
        // Synchronized-group resources land at the bundle root, but tolerate a
        // subdirectory in case the build phase preserves the folder.
        let url = Bundle.main.url(forResource: name, withExtension: "wav")
            ?? Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "AudioAssets")
        guard
            let url,
            let file = try? AVAudioFile(forReading: url),
            let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat,
                frameCapacity: AVAudioFrameCount(file.length)
            )
        else { return nil }
        do {
            try file.read(into: buffer)
            return buffer
        } catch {
            return nil
        }
    }

    // MARK: - Events

    /// A transition is starting. Dense changes get the bed *underneath* the
    /// clicks; clicks themselves always keep playing so the audio ends when the
    /// tiles do, however long the reel takes.
    func transitionStarted(changedTiles: Int) {
        guard isEnabled, isReadyToPlay else { return }
        if policy.voicing(changedTiles: changedTiles).playsBed {
            playBed()
        }
    }

    /// One flap struck. Called at the animation's midpoint, so the click lands
    /// with the visual impact rather than at the start of the transition.
    func impact() {
        guard isEnabled, isReadyToPlay else { return }
        guard !clickBuffers.isEmpty, !voices.isEmpty else { return }

        let now = Date()
        let active = voices.reduce(into: 0) { count, voice in
            if voice.busyUntil > now { count += 1 }
        }
        guard policy.canStartVoice(active: active) else { return }
        // Reuse the voice that has been free longest, so a still-ringing tail
        // is never cut off while an idle voice sits unused.
        guard let voice = voices.filter({ $0.busyUntil <= now }).min(by: { $0.busyUntil < $1.busyUntil })
        else { return }

        let strike = policy.strike(step: impactCount)
        impactCount &+= 1

        let buffer = clickBuffers[min(strike.sampleIndex, clickBuffers.count - 1)]

        voice.varispeed.rate = strike.rate
        voice.player.volume = strike.gain

        // Playing faster shortens the sample proportionally.
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate / Double(strike.rate)
        voice.busyUntil = now.addingTimeInterval(seconds)

        voice.player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    private func playBed() {
        guard let bedBuffer else { return }
        // The bed is texture under the clicks, not a voice competing with
        // them, so it sits well back. A dense change is loudest at its start
        // and thins out as tiles settle, which is roughly what a single
        // unlooped pass sounds like.
        bedPlayer.volume = 0.5
        bedPlayer.stop()
        bedPlayer.scheduleBuffer(bedBuffer, at: nil, options: .interrupts)
        bedPlayer.play()
    }
}
