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

    private struct Voice {
        let player: AVAudioPlayerNode
        let varispeed: AVAudioUnitVarispeed
    }

    private let engine = AVAudioEngine()
    private let policy: SoundPolicy
    private var voices: [Voice] = []
    private var clickBuffers: [AVAudioPCMBuffer] = []
    private var bedBuffer: AVAudioPCMBuffer?
    private var bedPlayer = AVAudioPlayerNode()

    private var nextVoice = 0
    private var activeVoices = 0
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
        startEngine()
    }

    /// Release the audio hardware while the board isn't frontmost. The graph
    /// and decoded buffers are kept — `isPrepared` means "built", not
    /// "running", so returning to the app restarts rather than rebuilds.
    func stop() {
        guard isPrepared else { return }
        engine.stop()
        #if !os(macOS)
        try? AVAudioSession.sharedInstance().setActive(false)
        #endif
    }

    /// Restart after backgrounding or an interruption from another app.
    func resumeAfterInterruption() {
        // If the graph was never built (or failed to build), build it now.
        guard isPrepared else {
            prepare()
            return
        }
        guard !engine.isRunning else { return }
        startEngine()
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
            voices.forEach { $0.player.play() }
            bedPlayer.play()
        } catch {
            // Audio is a nicety; never take the board down with it.
        }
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
        guard policy.canStartVoice(active: activeVoices) else { return }

        let strike = policy.strike(step: impactCount)
        impactCount &+= 1

        let voice = voices[nextVoice % voices.count]
        nextVoice = (nextVoice + 1) % voices.count
        let buffer = clickBuffers[min(strike.sampleIndex, clickBuffers.count - 1)]

        voice.varispeed.rate = strike.rate
        voice.player.volume = strike.gain

        activeVoices += 1
        voice.player.scheduleBuffer(buffer, at: nil, options: .interrupts) { [weak self] in
            Task { @MainActor in
                self?.activeVoices = max(0, (self?.activeVoices ?? 1) - 1)
            }
        }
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
