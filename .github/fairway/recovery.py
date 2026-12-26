"""Scoped recovery for an explicitly rejected remote Anisette registration.

Reference: https://github.com/FrizzleM/SideInstaller/releases/tag/v2.7.0
Keep the normal provider and authentication path. Only an interactive login
can invalidate its own rejected registration and request one fresh fetch.
"""
import hashlib
from textwrap import indent

MISMATCH = '''
public struct FairwayInitMismatch: LocalizedError, CustomStringConvertible {
    @TaskLocal public static var interactive = false
    public let rejectedID: UUID
    public var description: String { "Possible environment mismatch (-29004)." }
    public var errorDescription: String? { description }

    static func matches(_ code: Int, operation: String?) -> Bool {
        interactive && operation == "init" && code == -29004
    }
}
'''

CLASSIFY = '''
            if FairwayInitMismatch.matches(errorCode, operation: requestParameters["o"] as? String),
               let rejectedID = UUID(uuidString: anisetteData.deviceID) {
                throw FairwayInitMismatch(rejectedID: rejectedID)
            }
'''

CLEANUP = '''
extension Keychain {
    // The provider also accepts older, base64-encoded UUIDs.
    private func matchesRegistration(_ value: String, _ expected: UUID) -> Bool {
        if let uuid = UUID(uuidString: value) { return uuid == expected }
        var raw = expected.uuid
        return withUnsafeBytes(of: &raw) { Data($0) == Data(base64Encoded: value) }
    }

    func discardRejectedRegistration(_ rejectedID: UUID) -> Bool {
        do {
            guard let stored = try keychain.getString("identifier"),
                  matchesRegistration(stored, rejectedID),
                  try keychain.getData("appleIDPassword") == nil,
                  try keychain.getData("appleIDXcodeToken") == nil else { return false }

            // Never associate an old blob with a newly resolved identifier.
            defer { AnisetteDataManager.shared.clearCache() }
            try keychain.remove("adiPb")
            guard try keychain.getString("adiPb") == nil else { return false }
            try keychain.remove("identifier")
            return try keychain.getString("identifier") == nil
        } catch {
            return false
        }
    }
}
'''

LOGIN = '''
    private func signInWithRecovery(appleID: String, password: String) async throws -> (ALTAccount, ALTAppleAPISession) {
        do {
            return try await FairwayInitMismatch.$interactive.withValue(true) {
                try await self.signIn(appleID: appleID, password: password)
            }
        } catch let mismatch as FairwayInitMismatch {
            let config = await AnisetteConfigManager.shared.loadConfig()
            guard !self.isCancelled, !Task.isCancelled,
                  !UserDefaults.standard.useOnDeviceAnisette,
                  config.customDeviceID?.isEmpty != false,
                  Keychain.shared.discardRejectedRegistration(mismatch.rejectedID) else {
                self.debugLog("[FW29004] Registration left alone or cleanup incomplete. No retry.")
                throw mismatch
            }

            // Re-enter the standard remote provider once, outside the task-local scope.
            self.debugLog("[FW29004] Rejected remote registration cleared. Fetching once.")
            try Task.checkCancellation()
            if self.isCancelled { throw OperationError.cancelled }
            return try await self.signIn(appleID: appleID, password: password)
        }
    }
'''


def pinned(path, digest):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != digest:
        raise SystemExit(f"Unrecognized {path.name}. Review before applying recovery.")
    return raw.decode()


def once(text, before, after):
    if text.count(before) != 1:
        raise SystemExit(f"Expected one recovery anchor: {before[:55]}")
    return text.replace(before, after)


def apply_recovery(source, manager):
    root = manager.parents[3]
    operation = root / "SideStore/Core/Operations/StandaloneOperations/SignInOperation.swift"
    storage = root / "AltStore/Core/Components/Keychain.swift"
    op = pinned(operation, "7ba3455fc743ae91db46e115809636e8228a6d2ad45bfeb95fbac38e05b908e5")
    keys = pinned(storage, "20e2d02e5cf16291c88f802da6c5f67f7f190159f6dbe22a107f1e1ebcae00bd")
    auth = source.read_text()
    marker = "private enum PushedCodeState {"
    auth = once(auth, marker, MISMATCH + "\n" + marker)
    switch = "            switch errorCode {"
    auth = once(auth, switch, CLASSIFY + switch)

    # A new init after a verification code must never restart the login.
    start = auth.index("                return try await PushedCodeState.$handled.withValue(")
    end = auth.index('\n\n            case "repair":', start)
    auth = (auth[:start] + "                return try await FairwayInitMismatch.$interactive.withValue(false) {\n"
            + indent(auth[start:end], "    ") + "\n                }" + auth[end:])
    call = "let (account, session) = try await self.signIn(appleID: appleID, password: password)"
    op = once(op, call, call.replace("self.signIn(", "self.signInWithRecovery("))
    method = "    private func signIn(appleID:"
    op = once(op, method, LOGIN + "\n" + method)
    source.write_text(auth)
    operation.write_text(op)
    storage.write_text(keys + CLEANUP)
    return MISMATCH + MOCKS + CLEANUP + "\nextension TestLogin {\n" + LOGIN + CHECKS


# Exercise the exact inserted Swift with in-memory storage and scripted results.
MOCKS = '''
final class MemoryStore {
    var items = [String: String]()
    var failRemoval = false
    func getString(_ key: String) throws -> String? { items[key] }
    func getData(_ key: String) throws -> Data? { items[key]?.data(using: .utf8) }
    func remove(_ key: String) throws {
        if failRemoval { throw OperationError.storage }
        items[key] = nil
    }
}
final class Keychain {
    static let shared = Keychain()
    let keychain = MemoryStore()
}
final class AnisetteDataManager {
    static let shared = AnisetteDataManager()
    var clears = 0
    func clearCache() { clears += 1 }
}
struct AnisetteConfigManager {
    static let shared = AnisetteConfigManager()
    var customDeviceID: String? { nil }
    func loadConfig() async -> Self { self }
}
extension UserDefaults {
    var useOnDeviceAnisette: Bool { false }
}
typealias ALTAccount = Int
typealias ALTAppleAPISession = Int
enum OperationError: Error { case cancelled, storage, original }
final class TestLogin {
    let rejected = UUID()
    var isCancelled = false
    var attempts = 0
    var failAgain = false
    func debugLog(_ message: String) {}
    func signIn(appleID: String, password: String) async throws -> (Int, Int) {
        attempts += 1
        if attempts == 1 {
            precondition(FairwayInitMismatch.interactive)
            throw FairwayInitMismatch(rejectedID: rejected)
        }
        precondition(!FairwayInitMismatch.interactive && attempts == 2)
        precondition(Keychain.shared.keychain.items == ["signingCertificate": "untouched"])
        if failAgain { throw OperationError.original }
        return (7, 8)
    }
    func run() async throws -> (Int, Int) {
        try await signInWithRecovery(appleID: "", password: "")
    }
}
'''

CHECKS = '''
}
precondition(!FairwayInitMismatch.matches(-29004, operation: "init"))
FairwayInitMismatch.$interactive.withValue(true) {
    precondition(FairwayInitMismatch.matches(-29004, operation: "init"))
    for op in ["complete", "apptokens", ""] {
        precondition(!FairwayInitMismatch.matches(-29004, operation: op))
    }
    for code in [-20094, -20970, -1005, 401, 403, 503, 0] {
        precondition(!FairwayInitMismatch.matches(code, operation: "init"))
    }
    FairwayInitMismatch.$interactive.withValue(false) {
        precondition(!FairwayInitMismatch.matches(-29004, operation: "init"))
    }
}
let memory = Keychain.shared.keychain
let cache = AnisetteDataManager.shared
let login = TestLogin()
let originalRegistration = ["identifier": login.rejected.uuidString, "adiPb": "stale",
                            "signingCertificate": "untouched"]
memory.items = originalRegistration
precondition(!Keychain.shared.discardRejectedRegistration(UUID()))
for key in ["appleIDPassword", "appleIDXcodeToken"] {
    memory.items[key] = "exists"
    let before = memory.items
    precondition(!Keychain.shared.discardRejectedRegistration(login.rejected))
    precondition(memory.items == before)
    memory.items[key] = nil
}
precondition(cache.clears == 0 && memory.items == originalRegistration)
memory.failRemoval = true
precondition(!Keychain.shared.discardRejectedRegistration(login.rejected))
precondition(memory.items == originalRegistration)
memory.failRemoval = false
let clearsBeforeLogin = cache.clears
let result = try await login.run()
precondition(result.0 == 7 && login.attempts == 2 && cache.clears == clearsBeforeLogin + 1)
let denied = TestLogin()
var legacyUUID = denied.rejected.uuid
memory.items["identifier"] = withUnsafeBytes(of: &legacyUUID) { Data($0).base64EncodedString() }
denied.failAgain = true
do {
    _ = try await denied.run()
    fatalError("Must propagate the second error")
} catch OperationError.original {
    precondition(denied.attempts == 2)
}
print("Interactive registration recovery tests passed")
'''
