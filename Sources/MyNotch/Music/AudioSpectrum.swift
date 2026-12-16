import Accelerate

struct AudioSpectrum {
    static let sampleCount = 1024
    static let bandEdges: [Double] = [40, 160, 500, 1500, 4000, 12000]
    static var bandCount: Int { bandEdges.count - 1 }

    private static let range: Float = 30
    private static let quietestPeak: Float = -30

    private let transform = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: sampleCount, isHalfWindow: false)
    private var peaks = [Float](repeating: quietestPeak, count: bandCount)

    mutating func levels(of samples: [Float], sampleRate: Double) -> [Float] {
        let decibels = bandDecibels(of: samples, sampleRate: sampleRate)
        return decibels.enumerated().map { band, value in
            // Each band follows its own recent peak, so quiet mixes and weak treble still move.
            peaks[band] = max(value, peaks[band] - 0.15, Self.quietestPeak)
            return min(1, max(0, (value - peaks[band] + Self.range) / Self.range))
        }
    }

    func bandDecibels(of samples: [Float], sampleRate: Double) -> [Float] {
        let half = Self.sampleCount / 2
        let windowed = vDSP.multiply(samples, window)
        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realBuffer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imaginaryBuffer.baseAddress!)
                windowed.withUnsafeBytes { bytes in
                    vDSP_ctoz(bytes.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                transform.forward(input: split, output: &split)
                vDSP.absolute(split, result: &magnitudes)
            }
        }
        let binWidth = sampleRate / Double(Self.sampleCount)
        return (0..<Self.bandCount).map { band in
            let first = min(half - 1, max(1, Int(Self.bandEdges[band] / binWidth)))
            let last = min(half, max(first + 1, Int(Self.bandEdges[band + 1] / binWidth)))
            let loudest = magnitudes[first..<last].max() ?? 0
            return 20 * log10(max(loudest / Float(half), 1e-7))
        }
    }
}
