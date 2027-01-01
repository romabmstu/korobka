// Writes the signed description of a release:
//
//     UPDATE_KEY=<base64> swift run sign-update <Korobka.zip> <Korobka.app> <update.json>
import CryptoKit
import Foundation
import KorobkaCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count == 3 else { fail("usage: sign-update <Korobka.zip> <Korobka.app> <update.json>") }
let archive = try Data(contentsOf: arguments[0])
let plist = try Data(contentsOf: arguments[1].appendingPathComponent("Contents/Info.plist"))
let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]

guard let version = info?["CFBundleShortVersionString"] as? String,
    let build = (info?["CFBundleVersion"] as? String).flatMap({ Int($0) }),
    let minimumSystem = info?["LSMinimumSystemVersion"] as? String,
    let publicKey = info?["UpdatePublicKey"] as? String
else { fail("The app does not say its version or its update key") }

guard let encoded = ProcessInfo.processInfo.environment["UPDATE_KEY"],
    let key = Data(base64Encoded: encoded.filter { !$0.isWhitespace })
        .flatMap({ try? Curve25519.Signing.PrivateKey(rawRepresentation: $0) })
else { fail("UPDATE_KEY is missing or is not an Ed25519 key") }

let update = Update(version: version, build: build, minimumSystem: minimumSystem, archive: archive)
let file = try update.signedFile(with: key)
// Installed copies trust the key inside the app, so a wrong secret must not go unnoticed.
guard (try? Update(signedFile: file, publicKey: publicKey)) == update else {
    fail("UPDATE_KEY does not match UpdatePublicKey in the app")
}
try file.write(to: arguments[2])
