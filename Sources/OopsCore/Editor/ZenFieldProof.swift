import CryptoKit
import Foundation

/// A pending proof must be issued and held exclusively by a trusted local broker. This verifier
/// accepts no ambient proof and does not provide any transport or registration API.
public actor ZenFieldProof {
    private var challenge: Data?
    private let issuedAt: ContinuousClock.Instant

    public init?(challenge: Data, issuedAt: ContinuousClock.Instant) {
        guard challenge.count == 32 else { return nil }
        self.challenge = challenge
        self.issuedAt = issuedAt
    }

    /// The first attempt consumes the local challenge, even when it fails. Offsets are UTF-16
    /// code-unit offsets, while the length-prefixed page and value are UTF-8 bytes.
    public func consume(proof: Data, page: String, value: String, selection: NSRange,
                        now: ContinuousClock.Instant) -> Bool {
        guard let challenge else { return false }
        self.challenge = nil
        guard now >= issuedAt, now - issuedAt < .seconds(2), proof.count == 32,
              !page.isEmpty, page.utf16.count <= 4_000, value.utf16.count <= 20_000,
              selection.location >= 0, selection.location <= value.utf16.count,
              selection.length >= 0, selection.length <= value.utf16.count - selection.location else { return false }
        let pageBytes = Data(page.utf8), valueBytes = Data(value.utf8)
        var payload = Data()
        for word in [pageBytes.count, valueBytes.count, selection.location, NSMaxRange(selection)] {
            var word = UInt32(word).bigEndian
            withUnsafeBytes(of: &word) { payload.append(contentsOf: $0) }
        }
        payload.append(pageBytes)
        payload.append(valueBytes)
        return HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: payload, using: SymmetricKey(data: challenge))
    }
}
