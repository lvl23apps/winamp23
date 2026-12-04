//
//  Equalizer.swift
//  Winamp23
//
//  Observable 10-band graphic equalizer backed by an AVAudioUnitEQ, inserted
//  into the AudioPlayer graph between the player node and the mixer. Band
//  centers and the ±12 dB range match classic Winamp.
//

import AVFoundation
import Observation

@MainActor
@Observable
final class Equalizer {
    /// Winamp's ten graphic-EQ band centers (Hz).
    static let frequencies: [Float] = [60, 170, 310, 600, 1_000, 3_000, 6_000, 12_000, 14_000, 16_000]
    /// Gain range shared by the preamp and every band (dB).
    static let gainRange: ClosedRange<Float> = -12...12

    /// The audio node; attached/connected by the AudioPlayer that owns this.
    let unit = AVAudioUnitEQ(numberOfBands: 10)

    private(set) var enabled = false
    /// Preamp gain in dB.
    var preamp: Float = 0 { didSet { applyPreamp() } }
    /// Per-band gains in dB (index matches `frequencies`).
    private(set) var gains = [Float](repeating: 0, count: 10)
    /// Auto-preamp: drops the preamp to keep the loudest boosted band from
    /// clipping. Recomputed whenever a band changes while enabled.
    var autoGain = false { didSet { if autoGain { applyAutoPreamp() } } }

    init() {
        for (i, freq) in Self.frequencies.enumerated() {
            let band = unit.bands[i]
            band.filterType = .parametric
            band.frequency = freq
            band.bandwidth = 1.0 // octaves
            band.gain = 0
            band.bypass = false
        }
        unit.globalGain = 0
        unit.bypass = true // bypassed until switched on
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        unit.bypass = !on
    }

    func toggleEnabled() { setEnabled(!enabled) }

    func gain(at index: Int) -> Float {
        gains.indices.contains(index) ? gains[index] : 0
    }

    func setGain(_ gain: Float, at index: Int) {
        guard gains.indices.contains(index) else { return }
        let clamped = min(max(Self.gainRange.lowerBound, gain), Self.gainRange.upperBound)
        gains[index] = clamped
        unit.bands[index].gain = clamped
        if autoGain { applyAutoPreamp() }
    }

    /// Flattens the preamp and all bands to 0 dB.
    func reset() {
        preamp = 0
        for i in gains.indices { setGain(0, at: i) }
    }

    private func applyPreamp() {
        unit.globalGain = min(max(Self.gainRange.lowerBound, preamp), Self.gainRange.upperBound)
    }

    private func applyAutoPreamp() {
        let maxBoost = max(0, gains.max() ?? 0)
        preamp = -maxBoost
    }

    // MARK: - .eqf preset files

    private static let eqfHeader = "Winamp EQ library file v1.1"

    /// Serializes the current preamp/bands as a single-preset Winamp `.eqf`.
    func exportEQF(name: String) -> Data {
        var data = Data()
        data.append(contentsOf: Array(Self.eqfHeader.utf8))
        data.append(0x1A)
        data.append(contentsOf: Array("!--".utf8))
        // 257-byte, null-padded preset name.
        var nameBytes = Array(name.utf8.prefix(256))
        while nameBytes.count < 257 { nameBytes.append(0) }
        data.append(contentsOf: nameBytes)
        // Ten bands then preamp, each 0...63.
        for gain in gains { data.append(eqfByte(for: gain)) }
        data.append(eqfByte(for: preamp))
        return data
    }

    /// Loads the first preset from a Winamp `.eqf` into the bands/preamp.
    func importEQF(data: Data) {
        let valuesOffset = Self.eqfHeader.utf8.count + 1 + 3 + 257
        guard data.count >= valuesOffset + 11 else { return }
        let values = Array(data[data.startIndex + valuesOffset ..< data.startIndex + valuesOffset + 11])
        for i in 0..<10 { setGain(eqfGain(values[i]), at: i) }
        preamp = eqfGain(values[10])
    }

    /// dB (±20 range, 0...63 byte where 0 = max boost, 63 = max cut).
    private func eqfByte(for dB: Float) -> UInt8 {
        let v = (31.5 - (dB / 20) * 31.5).rounded()
        return UInt8(min(63, max(0, v)))
    }

    private func eqfGain(_ byte: UInt8) -> Float {
        let dB = (31.5 - Float(byte)) / 31.5 * 20
        return min(Self.gainRange.upperBound, max(Self.gainRange.lowerBound, dB))
    }
}
