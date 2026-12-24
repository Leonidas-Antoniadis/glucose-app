import Foundation
import CryptoKit
import CommonCrypto
import Security
import GlucoseCore
import LibreProtocol

/// Everything needed to move to a new phone.
struct BackupPayload: Codable {
    var version = 1
    var createdAt: Date
    var settings: AppSettings
    var sensor: LibreSensorRecord?
    var logbook: [LogEntry]
    var fingersticks: [FingerstickEntry]
    var readings: [GlucoseReading]
}

/// Password-encrypted backup file: "GLBK", version, 16-byte salt, AES-GCM sealed JSON (version 1)
/// or zlib-compressed JSON (version 2, about a sixth of the size). The key comes from PBKDF2-SHA256
/// with 200,000 rounds.
enum BackupService {
    private static let magic = Array("GLBK".utf8)
    private static let rounds: UInt32 = 200_000

    enum BackupError: LocalizedError {
        case notABackup
        case wrongPassword
        case keyDerivationFailed

        var errorDescription: String? {
            switch self {
            case .notABackup: return "That file isn't a Glucose backup."
            case .wrongPassword: return "Wrong password, or the file is damaged."
            case .keyDerivationFailed: return "Couldn't derive the encryption key."
            }
        }
    }

    /// The encrypted backup file's contents.
    static func encrypt(_ payload: BackupPayload, password: String) throws -> Data {
        var salt = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt)
        let key = try deriveKey(password: password, salt: salt)
        let json = try JSONEncoder().encode(payload)
        // Three months of readings are about 17 MB of JSON and about 3 MB compressed.
        let packed = try (json as NSData).compressed(using: .zlib) as Data
        guard let sealed = try AES.GCM.seal(packed, using: key).combined else { throw BackupError.keyDerivationFailed }
        return Data(magic + [2] + salt) + sealed
    }

    static func write(_ payload: BackupPayload, password: String) throws -> URL {
        let data = try encrypt(payload, password: password)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let url = AppStores.exportsDirectory
            .appendingPathComponent("Glucose backup \(formatter.string(from: payload.createdAt)).glucosebackup")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func read(from url: URL, password: String) throws -> BackupPayload {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let bytes = [UInt8](data)
        guard bytes.count > 21, Array(bytes[0..<4]) == magic, [1, 2].contains(bytes[4]) else { throw BackupError.notABackup }
        let version = bytes[4]
        let salt = Array(bytes[5..<21])
        let key = try deriveKey(password: password, salt: salt)
        do {
            let box = try AES.GCM.SealedBox(combined: Data(bytes[21...]))
            let opened = try AES.GCM.open(box, using: key)
            var json = opened
            if version == 2 { json = try (opened as NSData).decompressed(using: .zlib) as Data }
            return try JSONDecoder().decode(BackupPayload.self, from: json)
        } catch {
            throw BackupError.wrongPassword
        }
    }

    private static func deriveKey(password: String, salt: [UInt8]) throws -> SymmetricKey {
        guard !password.isEmpty else { throw BackupError.wrongPassword }
        var derived = [UInt8](repeating: 0, count: 32)
        let passwordBytes = Array(password.utf8)
        let status = passwordBytes.withUnsafeBufferPointer { passwordBuffer in
            passwordBuffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: passwordBytes.count) { passwordPointer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordPointer, passwordBytes.count,
                    salt, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    rounds,
                    &derived, derived.count
                )
            }
        }
        guard status == Int32(kCCSuccess) else { throw BackupError.keyDerivationFailed }
        return SymmetricKey(data: derived)
    }
}
