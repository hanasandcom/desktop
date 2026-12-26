#!/usr/bin/env swift
// macOS release station. Run "init" once, review and commit only the public PEM.
// Run "check" to sign a temporary probe, or "sign <package> <reviewed-sha256>".
import Foundation
import CryptoKit
import Security

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())
let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let pin = folder.appendingPathComponent("hanasand-linux.pem")
let tag = Data("com.hanasand.desktop.linux.release.v1".utf8)
let query: [String: Any] = [
    kSecClass as String: kSecClassKey,
    kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
    kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
    kSecAttrApplicationTag as String: tag,
    kSecReturnRef as String: true,
]

func signingKey() -> SecKey {
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecSuccess, let result { return result as! SecKey }
    guard status == errSecItemNotFound, args == ["init"],
          !FileManager.default.fileExists(atPath: pin.path) else {
        fail("Linux release key unavailable (\(status)). Do not replace a pinned identity.")
    }
    let options: [String: Any] = [
        kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
        kSecAttrKeySizeInBits as String: 256,
        kSecPrivateKeyAttrs as String: [
            kSecAttrApplicationTag as String: tag,
            kSecAttrIsPermanent as String: true,
            kSecAttrIsExtractable as String: false,
            kSecAttrLabel as String: "Hanasand Linux release signing",
        ] as [String: Any],
    ]
    var error: Unmanaged<CFError>?
    guard let key = SecKeyCreateRandomKey(options as CFDictionary, &error) else {
        fail("Key generation failed: \(String(describing: error?.takeRetainedValue()))")
    }
    return key
}

func run() throws {
    let key = signingKey()
    guard let publicKey = SecKeyCopyPublicKey(key),
          let raw = SecKeyCopyExternalRepresentation(publicKey, nil) else { fail("Missing public key") }
    let pem = try P256.Signing.PublicKey(x963Representation: raw as Data).pemRepresentation + "\n"
    if args == ["init"] && !FileManager.default.fileExists(atPath: pin.path) {
        try Data(pem.utf8).write(to: pin, options: .withoutOverwriting)
    }
    guard try String(contentsOf: pin, encoding: .utf8) == pem else { fail("Release key mismatch") }
    if args == ["init"] { return }

    let file: URL
    if args.count == 2 && args[0] == "check" {
        file = URL(fileURLWithPath: args[1]).appendingPathComponent("probe")
        try Data("Hanasand Linux signing check\n".utf8).write(to: file, options: .withoutOverwriting)
    } else if args.count == 3 && args[0] == "sign" {
        file = URL(fileURLWithPath: args[1])
        guard file.lastPathComponent == "hanasand-desktop_amd64.deb" else { fail("Unexpected filename") }
    } else { fail("Expected init, check <empty-directory>, or sign <package> <reviewed-sha256>") }
    let bytes = try Data(contentsOf: file)
    if args[0] == "sign" {
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard digest == args[2], bytes.starts(with: Data("!<arch>\n".utf8)) else { fail("Unexpected package") }
    }
    let algorithm = SecKeyAlgorithm.ecdsaSignatureMessageX962SHA256
    guard let sig = SecKeyCreateSignature(key, algorithm, bytes as CFData, nil),
          SecKeyVerifySignature(publicKey, algorithm, bytes as CFData, sig, nil) else { fail("Signing failed") }
    try (sig as Data).write(to: file.appendingPathExtension("sig"), options: .withoutOverwriting)
}
do { try run() } catch { fail(String(describing: error)) }

