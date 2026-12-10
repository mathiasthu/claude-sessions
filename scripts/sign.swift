// Release signing (Ed25519, CryptoKit).
//   swift scripts/sign.swift keygen            -> prints private key (base64) and public key (base64)
//   SIGNING_KEY=<base64> swift scripts/sign.swift sign <file>   -> writes <file>.sig (base64 signature)
import CryptoKit
import Foundation

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "keygen":
    let k = Curve25519.Signing.PrivateKey()
    print("private: \(k.rawRepresentation.base64EncodedString())")
    print("public:  \(k.publicKey.rawRepresentation.base64EncodedString())")
case "sign":
    guard args.count > 2,
          let b64 = ProcessInfo.processInfo.environment["SIGNING_KEY"],
          let raw = Data(base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    else { FileHandle.standardError.write(Data("need SIGNING_KEY and a file\n".utf8)); exit(1) }
    let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    let sig = try key.signature(for: data)
    try Data(sig.base64EncodedString().utf8).write(to: URL(fileURLWithPath: args[2] + ".sig"))
    print("signed \(args[2])")
default:
    FileHandle.standardError.write(Data("usage: sign.swift keygen | sign <file>\n".utf8)); exit(2)
}
