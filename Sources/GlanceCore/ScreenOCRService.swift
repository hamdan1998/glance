import Foundation
import CoreGraphics
import Vision

public struct ScreenOCRResult: Equatable, Sendable {
    public let fullText: String
    public let lineCount: Int
    public let detectedOTP: String?

    public init(fullText: String, lineCount: Int, detectedOTP: String?) {
        self.fullText = fullText
        self.lineCount = lineCount
        self.detectedOTP = detectedOTP
    }
}

/// Runs fast, 100% offline Apple Vision OCR directly on the latest mirrored GPU frame
/// so users can copy any non-selectable text or 2FA code from their Android screen in one click.
public enum ScreenOCRService {
    public static func recognizeText(in image: CGImage) async throws -> ScreenOCRResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }

                    let joined = lines.joined(separator: "\n")
                    let otp = extractLikelyOTP(from: lines)
                    continuation.resume(returning: ScreenOCRResult(
                        fullText: joined,
                        lineCount: lines.count,
                        detectedOTP: otp
                    ))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Detects common 6-digit (or `123 456` / `123-456`) 2FA/OTP codes when present on screen.
    public static func extractLikelyOTP(from lines: [String]) -> String? {
        let joined = lines.joined(separator: " ")
        let lower = joined.lowercased()
        let hasAuthContext = lower.contains("code")
            || lower.contains("verif")
            || lower.contains("otp")
            || lower.contains("authent")
            || lower.contains("passcode")
            || lower.contains("security")
            || lower.contains("login")
            || lower.contains("sign in")

        // Standalone 6-digit or "123 456" line (e.g. Google Authenticator / Authy)
        let standaloneRegex = try? NSRegularExpression(pattern: #"^(\d{3})[\s\-]?(\d{3})$"#)
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            if let match = standaloneRegex?.firstMatch(in: line, range: range),
               match.numberOfRanges == 3,
               let r1 = Range(match.range(at: 1), in: line),
               let r2 = Range(match.range(at: 2), in: line) {
                return "\(line[r1])\(line[r2])"
            }
        }

        // Inline 6-digit code only when surrounded by verification context
        if hasAuthContext, let inlineRegex = try? NSRegularExpression(pattern: #"\b(\d{3})[\s\-]?(\d{3})\b"#) {
            let range = NSRange(joined.startIndex..., in: joined)
            if let match = inlineRegex.firstMatch(in: joined, range: range),
               match.numberOfRanges == 3,
               let r1 = Range(match.range(at: 1), in: joined),
               let r2 = Range(match.range(at: 2), in: joined) {
                return "\(joined[r1])\(joined[r2])"
            }
        }

        return nil
    }
}
