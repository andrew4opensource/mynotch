import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ImageTools {
    static func recognizedText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        guard !lines.isEmpty else { throw ConversionError("No text found in this picture") }
        return lines.joined(separator: "\n")
    }

    static func removeBackground(of image: CGImage, writingTo output: URL) throws {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let mask = request.results?.first, !mask.allInstances.isEmpty else {
            throw ConversionError("No subject found in this picture")
        }
        let pixels = try mask.generateMaskedImage(ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: false)
        let masked = CIImage(cvPixelBuffer: pixels)
        guard let cutout = CIContext().createCGImage(masked, from: masked.extent),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw ConversionError("The cutout could not be written") }
        CGImageDestinationAddImage(destination, cutout, nil)
        guard CGImageDestinationFinalize(destination) else { throw ConversionError("The cutout could not be written") }
    }
}
