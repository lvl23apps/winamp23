//
//  AudioPlayer.swift
//  Winamp23
//
//  Observable audio playback built on AVAudioEngine + AVAudioPlayerNode. The
//  player node (rather than the simpler AVAudioPlayer) is used so a later
//  milestone can insert an AVAudioUnitEQ and tap the output for the FFT
//  visualizer. Exposes transport, volume/balance, seek, and the metadata the
//  main window displays.
//

import Foundation
import AVFoundation
import Accelerate
import Observation

@MainActor
@Observable
final class AudioPlayer {

    // Observable playback state.
    private(set) var isPlaying = false
    private(set) var isPaused = false
    private(set) var duration: TimeInterval = 0
    private(set) var currentTime: TimeInterval = 0
    private(set) var isStereo = true
    private(set) var sampleRateHz = 44100
    private(set) var bitrateKbps = 0
    private(set) var trackTitle = ""
    private(set) var hasTrack = false

    /// 0...1
    var volume: Float = 0.78 {
        didSet { player.volume = volume }
    }
    /// -1 (left) ... +1 (right)
    var balance: Float = 0 {
        didSet { player.pan = balance }
    }

    /// Repeat the playlist when the last track ends.
    var repeatEnabled = false
    /// Pick the next/previous track at random.
    var shuffleEnabled = false

    /// Invoked when a track plays all the way to its end, so a coordinator can
    /// advance the playlist. Not called for manual stop/seek.
    var onTrackFinished: (() -> Void)?

    /// Number of bars in the spectrum visualizer.
    nonisolated static let visualizerBarCount = 19
    /// Smoothed spectrum magnitudes (0...1 per bar) driven by the output tap.
    private(set) var spectrum = [Float](repeating: 0, count: AudioPlayer.visualizerBarCount)

    /// 10-band EQ inserted between the player node and the mixer.
    let equalizer = Equalizer()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var file: AVAudioFile?
    private var seekFrame: AVAudioFramePosition = 0
    private var fileSampleRate: Double = 44100
    private var timer: Timer?
    /// Bumped whenever we intentionally stop/reschedule so a stale completion
    /// handler (which `AVAudioPlayerNode.stop()` also fires) can be ignored.
    private var playbackGeneration = 0

    /// FFT analyzer shared with the realtime tap thread. Immutable setup plus
    /// per-call local buffers make it safe to use off the main actor.
    nonisolated private let analyzer = SpectrumAnalyzer(
        fftSize: 1024, barCount: AudioPlayer.visualizerBarCount)

    init() {
        engine.attach(player)
        engine.attach(equalizer.unit)
        player.volume = volume
        player.pan = balance

        // Tap the post-mix output so the visualizer reflects what's heard.
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            self?.processTap(buffer)
        }
    }

    // MARK: - Loading

    func load(url: URL) {
        stop()
        guard let loaded = try? AVAudioFile(forReading: url) else { return }
        file = loaded
        let format = loaded.processingFormat
        fileSampleRate = format.sampleRate
        sampleRateHz = Int(format.sampleRate)
        isStereo = format.channelCount >= 2
        duration = Double(loaded.length) / fileSampleRate
        seekFrame = 0
        currentTime = 0
        hasTrack = true
        trackTitle = url.deletingPathExtension().lastPathComponent
        bitrateKbps = estimateBitrate(url: url, duration: duration)

        // player → EQ → mixer. The visualizer tap on the mixer therefore
        // reflects the post-EQ signal.
        engine.disconnectNodeOutput(player)
        engine.disconnectNodeOutput(equalizer.unit)
        engine.connect(player, to: equalizer.unit, format: format)
        engine.connect(equalizer.unit, to: engine.mainMixerNode, format: format)
    }

    // MARK: - Transport

    func play() {
        guard file != nil else { return }
        if !engine.isRunning { try? engine.start() }

        if isPaused {
            player.play()
        } else {
            scheduleFromSeek()
            player.play()
        }
        isPlaying = true
        isPaused = false
        startTimer()
    }

    func pause() {
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
        isPaused = true
        stopTimer()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func stop() {
        playbackGeneration += 1
        player.stop()
        isPlaying = false
        isPaused = false
        seekFrame = 0
        currentTime = 0
        spectrum = [Float](repeating: 0, count: spectrum.count)
        stopTimer()
    }

    func seek(to time: TimeInterval) {
        guard let file else { return }
        let resume = isPlaying
        // Invalidate the currently-playing segment so the completion handler
        // that stop() fires below doesn't end playback at the old position.
        playbackGeneration += 1
        player.stop()
        let clamped = min(max(0, time), duration)
        seekFrame = min(AVAudioFramePosition(clamped * fileSampleRate), file.length)
        currentTime = Double(seekFrame) / fileSampleRate
        if resume {
            scheduleFromSeek()
            player.play()
            isPlaying = true
            isPaused = false
        }
    }

    // MARK: - Scheduling / time

    private func scheduleFromSeek() {
        guard let file else { return }
        let remaining = file.length - seekFrame
        guard remaining > 0 else { return }
        let generation = playbackGeneration
        player.scheduleSegment(file, startingFrame: seekFrame,
                               frameCount: AVAudioFrameCount(remaining), at: nil) {
            Task { @MainActor [weak self] in self?.handleCompletion(generation: generation) }
        }
    }

    private func handleCompletion(generation: Int) {
        // Ignore completions fired by a stop()/seek() that superseded this
        // segment; only the live segment reaching its end should act here.
        guard generation == playbackGeneration, isPlaying else { return }
        currentTime = duration
        isPlaying = false
        isPaused = false
        seekFrame = 0
        stopTimer()
        // Let the coordinator advance the playlist (or stop at the end).
        onTrackFinished?()
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 1.0 / 15.0, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.updateTime() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateTime() {
        guard let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.sampleRate > 0 else { return }
        let played = Double(playerTime.sampleTime) / playerTime.sampleRate
        currentTime = min(duration, Double(seekFrame) / fileSampleRate + played)
    }

    // MARK: - Visualizer

    /// Realtime tap callback: mix down to mono and hand the frames to the FFT
    /// analyzer, then publish the result on the main actor.
    nonisolated private func processTap(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let frames = Int(buffer.frameLength)
        let samples = Array(UnsafeBufferPointer(start: channels[0], count: frames))
        let bars = analyzer.process(samples: samples)
        Task { @MainActor [weak self] in self?.updateSpectrum(bars) }
    }

    private func updateSpectrum(_ bars: [Float]) {
        guard bars.count == spectrum.count else { spectrum = bars; return }
        // Fast attack, slow decay for a lively but readable display.
        var updated = spectrum
        for i in bars.indices {
            updated[i] = bars[i] > updated[i] ? bars[i] : updated[i] * 0.80
        }
        spectrum = updated
    }

    // MARK: - Metadata

    private func estimateBitrate(url: URL, duration: TimeInterval) -> Int {
        guard duration > 0,
              let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int else {
            return 0
        }
        return Int((Double(size) * 8.0) / duration / 1000.0)
    }
}

/// Turns PCM frames into a small log-spaced magnitude spectrum using vDSP.
/// The FFT setup and window are immutable and `process(samples:)` allocates
/// only locals, so it is safe to call from the realtime audio tap thread.
nonisolated final class SpectrumAnalyzer: @unchecked Sendable {
    private let fftSize: Int
    private let halfSize: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private let window: [Float]
    private let barCount: Int

    init(fftSize: Int, barCount: Int) {
        self.fftSize = fftSize
        self.halfSize = fftSize / 2
        self.barCount = barCount
        self.log2n = vDSP_Length(log2(Double(fftSize)))
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        var w = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&w, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        self.window = w
    }

    deinit { vDSP_destroy_fftsetup(fftSetup) }

    func process(samples: [Float]) -> [Float] {
        let n = fftSize
        var windowed = [Float](repeating: 0, count: n)
        let count = min(samples.count, n)
        samples.withUnsafeBufferPointer { sp in
            vDSP_vmul(sp.baseAddress!, 1, window, 1, &windowed, 1, vDSP_Length(count))
        }

        var realp = [Float](repeating: 0, count: halfSize)
        var imagp = [Float](repeating: 0, count: halfSize)
        var magnitudes = [Float](repeating: 0, count: halfSize)

        realp.withUnsafeMutableBufferPointer { rp in
            imagp.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfSize) { cp in
                        vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(halfSize))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(halfSize))
            }
        }

        // Power → amplitude, normalized by the transform length.
        var amps = [Float](repeating: 0, count: halfSize)
        var c = Int32(halfSize)
        vvsqrtf(&amps, magnitudes, &c)
        var scale = 2.0 / Float(n)
        vDSP_vsmul(amps, 1, &scale, &amps, 1, vDSP_Length(halfSize))

        return bars(from: amps)
    }

    /// Collapses the magnitude bins into `barCount` log-spaced bars mapped onto
    /// a decibel range that keeps typical music lively without clipping.
    private func bars(from amps: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: barCount)
        let minBin = 1
        let maxBin = halfSize - 1
        guard maxBin > minBin else { return out }
        let logMin = log(Float(minBin))
        let logMax = log(Float(maxBin))
        for b in 0..<barCount {
            let lo = bin(for: Float(b) / Float(barCount), logMin, logMax)
            var hi = bin(for: Float(b + 1) / Float(barCount), logMin, logMax)
            if hi <= lo { hi = lo + 1 }
            var peak: Float = 0
            for i in lo..<min(hi, halfSize) { peak = max(peak, amps[i]) }
            let db = 20 * log10(peak + 1e-7)
            out[b] = min(1, max(0, (db + 54) / 48))
        }
        return out
    }

    private func bin(for t: Float, _ logMin: Float, _ logMax: Float) -> Int {
        Int(exp(logMin + t * (logMax - logMin)).rounded())
    }
}
