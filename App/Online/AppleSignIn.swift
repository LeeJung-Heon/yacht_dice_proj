import CryptoKit
import Foundation

/// Sign in with Apple 요청에는 원문의 SHA-256을 싣고, Supabase에는 원문을 보내 두 값이 이어짐을 보인다.
enum AppleNonce {
    static func make() -> (raw: String, hashed: String) {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        let raw = bytes.map { String(format: "%02x", $0) }.joined()
        let hashed = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        return (raw, hashed)
    }
}
