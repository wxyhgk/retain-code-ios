import CommonCrypto
import CryptoKit
import Foundation

/// The keys of an account on a self-hosted service, which signs in with a password, as the hosts'
/// `src/common/shared/account-key.ts` makes them. The account has one random key only its clients
/// hold: the service keeps it sealed with a key made from the password. The password never leaves
/// this device; the service gets another key made from it, which opens nothing.
public enum AccountKey {
  /// The longest password taken, in UTF-16 code units, so a form cannot ask for endless work.
  public static let maxPassword = 256
  static let maxEmail = 254
  private static let sealedVersion: UInt8 = 1
  private static let sealedBytes = 1 + 12 + 32 + 16

  /// What a password opens: the key sent in its place, and the one that seals the account key,
  /// which is sent nowhere.
  struct PasswordKeys: Sendable {
    var signInKey: String
    var sealingKey: Data
  }

  /// An email address as an account is named by it; nil when it is none.
  public static func normalizedEmail(_ text: String) -> String? {
    let email = trimmed(text.precomposedStringWithCompatibilityMapping).lowercased()
    guard email.utf16.count <= maxEmail else { return nil }
    let parts = email.unicodeScalars.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }),
      !email.unicodeScalars.contains(where: { isSpace($0) || $0.properties.generalCategory == .control })
    else { return nil }
    return email
  }

  /// Stretches the password, which takes a moment and 64 MB on purpose; nil for no email address.
  static func passwordKeys(email: String, password: String) -> PasswordKeys? {
    guard let name = normalizedEmail(email) else { return nil }
    let salt = Data(SHA256.hash(data: Data("kettu-account/password/1\0".utf8) + Data(name.utf8)))
    // Fixed here and never read from the service, which could otherwise ask for a cheap one.
    guard
      let stretched = Scrypt.key(
        password: Data(password.precomposedStringWithCompatibilityMapping.utf8), salt: salt, n: 1 << 16, r: 8, p: 2,
        length: 32)
    else { return nil }
    return PasswordKeys(
      signInKey: base64URL(derive(stretched, "kettu-account/sign-in/1")),
      sealingKey: derive(stretched, "kettu-account/seal/1"))
  }

  /// The account key the service kept; nil when the password is not the one it was sealed with.
  static func open(_ sealed: String, sealingKey: Data, email: String) -> Data? {
    guard sealed.utf8.count <= 128, let bytes = Discovery.fromBase64URL(sealed), bytes.count == sealedBytes,
      bytes.first == sealedVersion, let name = normalizedEmail(email),
      let box = try? AES.GCM.SealedBox(combined: Data(bytes.dropFirst()))
    else { return nil }
    return try? AES.GCM.open(
      box, using: SymmetricKey(data: sealingKey), authenticating: Data("kettu-account/key/1\0".utf8) + Data(name.utf8))
  }

  /// The key two devices of the account recognize each other by. The account key itself is not kept.
  static func pairing(_ accountKey: Data) -> Data { derive(accountKey, "kettu-account/pairing/1") }

  /// Which side of a pairing a proof speaks for, so neither can send the other's back.
  public enum Side: String, Sendable { case device, host }

  /// Proves on one exchange that its sender holds the account's pairing key. Someone in the middle,
  /// as a relay that listed a key of its own, has another handshake on each side, so a proof is
  /// worth nothing on the other.
  public static func proof(_ pairing: Data, side: Side, transcript: DiscoveryTranscript) -> String? {
    guard transcript.isWhole else { return nil }
    return base64URL(
      Data(HMAC<SHA256>.authenticationCode(for: said(side, transcript), using: SymmetricKey(data: pairing))))
  }

  /// Whether `proof` is the one `side` makes on this exchange with this account's key.
  public static func proves(_ proof: String?, _ pairing: Data, side: Side, transcript: DiscoveryTranscript) -> Bool {
    guard transcript.isWhole, let proof, let code = Discovery.fromBase64URL(proof), code.count == 32 else {
      return false
    }
    // Compares in constant time.
    return HMAC<SHA256>.isValidAuthenticationCode(
      code, authenticating: said(side, transcript), using: SymmetricKey(data: pairing))
  }

  private static func said(_ side: Side, _ transcript: DiscoveryTranscript) -> Data {
    Data("kettu-account/proof/1\0\(side.rawValue)\0".utf8) + transcript.handshakeHash + transcript.hostNonce
      + transcript.deviceNonce
  }

  private static func derive(_ key: Data, _ purpose: String) -> Data {
    HKDF<SHA256>.deriveKey(
      inputKeyMaterial: SymmetricKey(data: key), info: Data(purpose.utf8), outputByteCount: 32
    ).withUnsafeBytes { Data($0) }
  }

  /// What JavaScript's `\s` and `trim()` take for white space.
  private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x09...0x0d, 0x20, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff: true
    default: false
    }
  }

  private static func trimmed(_ text: String) -> String {
    let scalars = Array(text.unicodeScalars)
    guard let first = scalars.firstIndex(where: { !isSpace($0) }), let last = scalars.lastIndex(where: { !isSpace($0) })
    else { return "" }
    var kept = String.UnicodeScalarView()
    kept.append(contentsOf: scalars[first...last])
    return String(kept)
  }
}

/// scrypt (RFC 7914), which CryptoKit and CommonCrypto do not have.
enum Scrypt {
  /// - Parameter n: a power of two above 1. The work takes `128 * r * n` bytes.
  static func key(password: Data, salt: Data, n: Int, r: Int, p: Int, length: Int) -> Data? {
    guard n > 1, n & (n - 1) == 0, r > 0, p > 0, length > 0 else { return nil }
    let words = 32 * r
    guard var blocks = pbkdf2(password: password, salt: salt, length: p * words * 4) else { return nil }
    let table = UnsafeMutablePointer<UInt32>.allocate(capacity: n * words)
    let x = UnsafeMutablePointer<UInt32>.allocate(capacity: words)
    let y = UnsafeMutablePointer<UInt32>.allocate(capacity: words)
    defer {
      // What is left would let the password be guessed at without the stretching.
      memset_s(table, n * words * 4, 0, n * words * 4)
      memset_s(x, words * 4, 0, words * 4)
      memset_s(y, words * 4, 0, words * 4)
      table.deallocate()
      x.deallocate()
      y.deallocate()
    }
    blocks.withUnsafeMutableBytes { bytes in
      for lane in 0..<p {
        let start = lane * words * 4
        for i in 0..<words {
          x[i] = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: start + i * 4, as: UInt32.self))
        }
        mix(x, y, table, n: n, r: r)
        for i in 0..<words { bytes.storeBytes(of: x[i].littleEndian, toByteOffset: start + i * 4, as: UInt32.self) }
      }
    }
    defer { blocks.resetBytes(in: 0..<blocks.count) }
    return pbkdf2(password: password, salt: blocks, length: length)
  }

  /// ROMix, two rounds at a time so `x` and `y` swap without a copy.
  private static func mix(
    _ x: UnsafeMutablePointer<UInt32>, _ y: UnsafeMutablePointer<UInt32>, _ table: UnsafeMutablePointer<UInt32>,
    n: Int, r: Int
  ) {
    let words = 32 * r
    for i in stride(from: 0, to: n, by: 2) {
      (table + i * words).update(from: x, count: words)
      blockMix(x, into: y, r: r)
      (table + (i + 1) * words).update(from: y, count: words)
      blockMix(y, into: x, r: r)
    }
    let last = words - 16
    for _ in stride(from: 0, to: n, by: 2) {
      var row = table + Int(x[last] & UInt32(n - 1)) * words
      for k in 0..<words { x[k] ^= row[k] }
      blockMix(x, into: y, r: r)
      row = table + Int(y[last] & UInt32(n - 1)) * words
      for k in 0..<words { y[k] ^= row[k] }
      blockMix(y, into: x, r: r)
    }
  }

  private static func blockMix(
    _ from: UnsafeMutablePointer<UInt32>, into: UnsafeMutablePointer<UInt32>, r: Int
  ) {
    var state = UnsafeRawPointer(from + (2 * r - 1) * 16).loadUnaligned(as: SIMD16<UInt32>.self)
    for i in 0..<(2 * r) {
      state ^= UnsafeRawPointer(from + i * 16).loadUnaligned(as: SIMD16<UInt32>.self)
      salsa(&state)
      let place = (i & 1 == 0 ? i / 2 : r + i / 2) * 16
      UnsafeMutableRawPointer(into + place).storeBytes(of: state, as: SIMD16<UInt32>.self)
    }
  }

  /// Salsa20/8.
  @inline(__always)
  private static func salsa(_ block: inout SIMD16<UInt32>) {
    // The words by diagonals, so each quarter round runs on four columns, then four rows, at once.
    var a = SIMD4(block[0], block[5], block[10], block[15])
    var b = SIMD4(block[4], block[9], block[14], block[3])
    var c = SIMD4(block[8], block[13], block[2], block[7])
    var d = SIMD4(block[12], block[1], block[6], block[11])
    let (a0, b0, c0, d0) = (a, b, c, d)
    for _ in 0..<4 {
      quarter(&a, &b, &c, &d)
      (b, c, d) = (
        SIMD4(b[3], b[0], b[1], b[2]), SIMD4(c[2], c[3], c[0], c[1]), SIMD4(d[1], d[2], d[3], d[0])
      )
      quarter(&a, &d, &c, &b)
      (b, c, d) = (
        SIMD4(b[1], b[2], b[3], b[0]), SIMD4(c[2], c[3], c[0], c[1]), SIMD4(d[3], d[0], d[1], d[2])
      )
    }
    a &+= a0
    b &+= b0
    c &+= c0
    d &+= d0
    block = SIMD16(
      a[0], d[1], c[2], b[3], b[0], a[1], d[2], c[3], c[0], b[1], a[2], d[3], d[0], c[1], b[2], a[3])
  }

  @inline(__always)
  private static func quarter(
    _ a: inout SIMD4<UInt32>, _ b: inout SIMD4<UInt32>, _ c: inout SIMD4<UInt32>, _ d: inout SIMD4<UInt32>
  ) {
    b ^= rotated(a &+ d, 7)
    c ^= rotated(b &+ a, 9)
    d ^= rotated(c &+ b, 13)
    a ^= rotated(d &+ c, 18)
  }

  @inline(__always)
  private static func rotated(_ value: SIMD4<UInt32>, _ bits: UInt32) -> SIMD4<UInt32> {
    (value &<< SIMD4(repeating: bits)) | (value &>> SIMD4(repeating: 32 - bits))
  }

  /// PBKDF2-HMAC-SHA256 with one round, as scrypt uses it.
  private static func pbkdf2(password: Data, salt: Data, length: Int) -> Data? {
    var out = Data(count: length)
    let status = out.withUnsafeMutableBytes { out in
      password.withUnsafeBytes { password in
        salt.withUnsafeBytes { salt in
          CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password.bindMemory(to: CChar.self).baseAddress, password.count,
            salt.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 1,
            out.bindMemory(to: UInt8.self).baseAddress, length)
        }
      }
    }
    return status == kCCSuccess ? out : nil
  }
}
