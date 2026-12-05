import Foundation

/// Pure level maths, kept separate from the recorder so it can be unit-tested.
public enum AudioLevel {
    /// Root mean square of the samples; 0 for an empty buffer.
    public static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sumOfSquares = samples.reduce(Float(0)) { $0 + $1 * $1 }
        return (sumOfSquares / Float(samples.count)).squareRoot()
    }

    /// RMS in dBFS, floored at -100 dB for silence.
    public static func decibels(_ rms: Float) -> Float {
        guard rms > 0 else { return -100 }
        return max(-100, 20 * log10(rms))
    }
}
