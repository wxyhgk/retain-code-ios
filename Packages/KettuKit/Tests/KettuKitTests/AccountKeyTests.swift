import Foundation
import Testing

@testable import KettuKit

/// The keys and proofs as the hosts' own `account-key.ts` makes them, written by
/// tools/channel-fixtures/account.mjs.
private struct AccountVectors: Decodable {
  struct Password: Decodable {
    var email: String
    var password: String
    var signInKey: String
    var sealingKey: String
    var sealedKey: String
  }
  struct Proofs: Decodable {
    var device: String
    var host: String
  }

  var accountKey: String
  var pairing: String
  var passwords: [Password]
  var proofs: Proofs

  static func read() throws -> AccountVectors {
    try JSONDecoder().decode(AccountVectors.self, from: resource("account-vectors"))
  }
}

@Suite struct AccountKeys {
  /// RFC 7914's vectors with more than one block and more than one lane.
  @Test func stretchesAsTheStandardSays() throws {
    let key = Scrypt.key(password: Data("password".utf8), salt: Data("NaCl".utf8), n: 1024, r: 8, p: 16, length: 64)
    #expect(
      try #require(key).map { String(format: "%02x", $0) }.joined()
        == "fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b373162"
        + "2eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640")
  }

  @Test func opensWhatTheHostsSealed() throws {
    let vectors = try AccountVectors.read()
    #expect(vectors.passwords.count == 2)
    for vector in vectors.passwords {
      let keys = try #require(AccountKey.passwordKeys(email: vector.email, password: vector.password))
      #expect(keys.signInKey == vector.signInKey)
      #expect(toHex(keys.sealingKey) == vector.sealingKey)
      let key = try #require(AccountKey.open(vector.sealedKey, sealingKey: keys.sealingKey, email: vector.email))
      #expect(toHex(key) == vectors.accountKey)
      #expect(toHex(AccountKey.pairing(key)) == vectors.pairing)
      // Another account's address, another key and a cut one open nothing.
      #expect(AccountKey.open(vector.sealedKey, sealingKey: keys.sealingKey, email: "eve@example.com") == nil)
      #expect(AccountKey.open(vector.sealedKey, sealingKey: Data(count: 32), email: vector.email) == nil)
      #expect(
        AccountKey.open(String(vector.sealedKey.dropLast(2)), sealingKey: keys.sealingKey, email: vector.email) == nil)
    }
  }

  @Test func provesTheAccountOnItsSideOfItsExchangeAlone() throws {
    let vectors = try AccountVectors.read()
    let pairing = fromHex(vectors.pairing)
    let filled = { (value: UInt8) in Data(repeating: value, count: 32) }
    let transcript = DiscoveryTranscript(handshakeHash: filled(1), hostNonce: filled(2), deviceNonce: filled(3))
    #expect(AccountKey.proof(pairing, side: .device, transcript: transcript) == vectors.proofs.device)
    #expect(AccountKey.proof(pairing, side: .host, transcript: transcript) == vectors.proofs.host)
    #expect(AccountKey.proves(vectors.proofs.host, pairing, side: .host, transcript: transcript))
    #expect(!AccountKey.proves(vectors.proofs.device, pairing, side: .host, transcript: transcript))
    #expect(!AccountKey.proves(vectors.proofs.host, filled(8), side: .host, transcript: transcript))
    #expect(!AccountKey.proves(nil, pairing, side: .host, transcript: transcript))
    #expect(!AccountKey.proves("short", pairing, side: .host, transcript: transcript))
    var other = transcript
    other.handshakeHash = filled(7)
    #expect(!AccountKey.proves(vectors.proofs.host, pairing, side: .host, transcript: other))
  }

  @Test func takesOnlyEmailAddresses() {
    #expect(AccountKey.normalizedEmail(" Ada@Example.com\n") == "ada@example.com")
    for text in ["", "ada", "@example.com", "ada@", "a@b@c", "a da@example.com", "ada@exa\u{7}mple.com"] {
      #expect(AccountKey.normalizedEmail(text) == nil)
    }
    #expect(AccountKey.normalizedEmail(String(repeating: "a", count: 250) + "@b.co") == nil)
  }
}

@Suite struct PasswordSignIns {
  private static let password = "correct horse battery"

  private static func setUp() throws -> (FakeAccountService, MemorySecrets, @Sendable () -> KettuAccount) {
    let vector = try #require(try AccountVectors.read().passwords.first)
    let service = FakeAccountService()
    service.state.withLock { $0.password = (vector.signInKey, vector.sealedKey) }
    let secrets = MemorySecrets()
    return (
      service, secrets,
      {
        KettuAccount(
          service: service.service, store: AccountStore(server: service.base, store: secrets),
          client: AccountClientInfo(name: "iPhone", os: "iOS 26.1", arch: "arm64", version: "0.3.0"),
          language: { "en" })
      }
    )
  }

  @Test func sendsAKeyInPlaceOfThePasswordAndKeepsThePairingKey() async throws {
    let (service, secrets, account) = try Self.setUp()
    let signedIn = account()
    #expect(await signedIn.signIn(email: " Ada@Example.com", password: Self.password).account != nil)
    let form = service.state.withLock { $0.lastForm }
    #expect(!form.values.contains { $0.contains("horse") })
    let pairing = fromHex(try AccountVectors.read().pairing)
    #expect(await signedIn.pairingKey == pairing)
    // The next launch has it too, and Kettu's own service has nothing of it.
    #expect(await account().pairingKey == pairing)
    #expect(try secrets.read(account: "kettu-account") == nil)
    await signedIn.signOut()
    #expect(await signedIn.pairingKey == nil)
    #expect(await account().status == .signedOut)
  }

  @Test func saysWhyAPasswordDidNotSignIn() async throws {
    let (service, secrets, account) = try Self.setUp()
    let wrong = await account().signIn(email: "ada@example.com", password: "correct horse batterz")
    #expect(wrong == .signedOut(reason: nil, failure: .password))
    #expect(
      await account().signIn(email: "ada", password: Self.password) == .signedOut(reason: nil, failure: .password))

    // A key that does not open with the password the service took ends the sign-in there too.
    service.state.withLock { $0.password?.sealedKey = "AR" + String(repeating: "A", count: 80) }
    let unreadable = await account().signIn(email: "ada@example.com", password: Self.password)
    #expect(unreadable == .signedOut(reason: nil, failure: .unreadableKey))
    try await Task.sleep(for: .milliseconds(200))
    #expect(service.state.withLock { $0.revokes.count } == 1)

    service.state.withLock { $0.password = nil }
    let website = await account().signIn(email: "ada@example.com", password: Self.password)
    #expect(website == .signedOut(reason: nil, failure: .notAServer))
    #expect(try secrets.read(account: "kettu-account \(service.base.absoluteString)") == nil)
  }

  @Test func takesOnlyAddressesASignInMayGoTo() {
    let origin = { (text: String) in AccountService.ownServer(from: text)?.absoluteString }
    #expect(origin(" account.example.com ") == "https://account.example.com")
    #expect(origin("https://Account.example.com:8443/") == "https://account.example.com:8443")
    #expect(origin("http://192.168.1.20:47870") == "http://192.168.1.20:47870")
    #expect(origin("http://localhost:47870") == "http://localhost:47870")
    // Without a scheme, an address on a network of the user's own is plain http, and any other https.
    #expect(origin("192.168.1.20:47870") == "http://192.168.1.20:47870")
    #expect(origin("127.0.0.1:47870") == "http://127.0.0.1:47870")
    #expect(origin("localhost:47870") == "http://localhost:47870")
    #expect(origin("8.8.8.8:47870") == "https://8.8.8.8:47870")
    for text in [
      "", "http://account.example.com", "http://8.8.8.8", "ftp://example.com", "https://ada:x@example.com",
      "https://example.com/path", "https://example.com?x=1", "https://www.kettu.sh", "kettu.sh",
    ] {
      #expect(origin(text) == nil, "\(text)")
    }
  }
}
