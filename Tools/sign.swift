import CryptoKit
import Foundation
// sign key            → створює ключ, якщо його немає, і друкує публічну частину
// sign file <шлях>    → друкує підпис файлу
let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Cheky-release")
let file = dir.appendingPathComponent("signing.key")
let args = CommandLine.arguments
if args[1] == "key", !FileManager.default.fileExists(atPath: file.path) {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    FileManager.default.createFile(atPath: file.path, contents: Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedData(), attributes: [.posixPermissions: 0o600])
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: Data(contentsOf: file))!)
if args[1] == "key" { print(key.publicKey.rawRepresentation.base64EncodedString()) }
else { print(try key.signature(for: Data(contentsOf: URL(fileURLWithPath: args[2]))).base64EncodedString()) }
