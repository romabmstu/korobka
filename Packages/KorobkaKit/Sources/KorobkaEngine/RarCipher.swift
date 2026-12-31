import CommonCrypto
import KorobkaCore

/// AES-256 the way RAR 5.0 uses it: CBC, with a key made from the password by
/// PBKDF2 with HMAC-SHA256.
struct RarCipher {
    let salt: [UInt8]
    private let key: [UInt8]

    init(password: String) throws(ArchiveError) {
        let salt = Self.random(16)
        let secret = Array(password.utf8)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES256)
        let status = secret.withUnsafeBytes { secret in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), secret.bindMemory(to: CChar.self).baseAddress, secret.count,
                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                1 << UInt32(RarFormat.Encryption.iterationsLog2), &key, key.count)
        }
        guard status == kCCSuccess else { throw .failed("PBKDF2: \(status)") }
        self.salt = salt
        self.key = key
    }

    /// A header on its own: a fresh initialization vector, then the padded ciphertext.
    func seal(_ header: [UInt8]) throws(ArchiveError) -> [UInt8] {
        let vector = Self.random(RarFormat.blockSize)
        let stream = try Stream(key: key, vector: vector)
        var padded = header + [UInt8](repeating: 0, count: Self.padding(for: header.count))
        try stream.encrypt(&padded, count: padded.count)
        return vector + padded
    }

    func stream(vector: [UInt8]) throws(ArchiveError) -> Stream {
        try Stream(key: key, vector: vector)
    }

    static func padding(for count: Int) -> Int {
        (RarFormat.blockSize - count % RarFormat.blockSize) % RarFormat.blockSize
    }

    static func random(_ count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    /// Encrypts one file from start to end, block after block.
    final class Stream {
        private var cryptor: CCCryptorRef?

        init(key: [UInt8], vector: [UInt8]) throws(ArchiveError) {
            let status = CCCryptorCreate(
                CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), 0, key, key.count, vector, &cryptor)
            guard status == kCCSuccess else { throw .failed("AES: \(status)") }
        }

        deinit { CCCryptorRelease(cryptor) }

        /// In place. `count` must be a multiple of the block size.
        func encrypt(_ buffer: inout [UInt8], count: Int) throws(ArchiveError) {
            var moved = 0
            let status = buffer.withUnsafeMutableBytes { bytes in
                CCCryptorUpdate(cryptor, bytes.baseAddress, count, bytes.baseAddress, bytes.count, &moved)
            }
            guard status == kCCSuccess, moved == count else { throw .failed("AES: \(status)") }
        }
    }
}
