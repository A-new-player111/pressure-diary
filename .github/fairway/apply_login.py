# Apply the SideStore login metadata fix to the pinned Fairway SideSign source.
import hashlib
import sys
from pathlib import Path

from recovery import apply_recovery

# https://github.com/FrizzleM/SideInstaller/releases/tag/v2.7.1
# Only identify the app during the password exchange. Leave token and 2FA calls alone.
insertion = '''
        if let operation = requestParameters["o"] as? String,
           operation == "init" || operation == "complete" {
            request.setValue("SideStore", forHTTPHeaderField: "X-Apple-Client-App-Name")
            if let identifier = Bundle.main.bundleIdentifier, !identifier.isEmpty {
                request.setValue(identifier, forHTTPHeaderField: "X-Apple-I-Client-Bundle-Id")
            }
        }
'''
source = Path(sys.argv[1]) / "Sources/DeveloperPortal/Authentication.swift"
original = source.read_bytes()
if hashlib.sha256(original).hexdigest() != "590f1af0b5e6393a7cd51d6e5c02a94e8f3d22b3ff82e2a463a13912a3f166f4":
    raise SystemExit("Unrecognized Authentication.swift. Review SideSign before applying.")
text = original.decode()
anchor = '        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }'
pos = text.index(anchor, text.index("func sendAuthenticationRequest(")) + len(anchor)
# https://github.com/mahee96/AnisetteKit/pull/2
# Both remote and on-device providers call makeRequestHeaders. Normalize only
# the stock value in memory, including copies persisted before the upgrade.
manager = Path(sys.argv[1]).resolve().parents[1] / "SideStore/Core/Anisette/AnisetteConfigManager.swift"
data = manager.read_bytes()
if hashlib.sha256(data).hexdigest() != "2ae21182755709599a281d9d545044cbd6bbfa1d9ced013f2e735767d02e1cb2":
    raise SystemExit("Unrecognized AnisetteConfigManager.swift. Review before applying.")
config = data.decode()
old = "            $0.clientInfo = config.clientInfo.isEmpty ? AppConstants.Anisette.defaultClientInfo : config.clientInfo"
if config.count(old) != 1:
    raise SystemExit("Expected one client configuration assignment")
normalize = '''
            let stock = AppConstants.Anisette.defaultClientInfo
            let value = config.clientInfo
            $0.clientInfo = (value.isEmpty || value == stock)
                ? stock.replacingOccurrences(of: "<macOS;", with: "<Mac OS X;")
                : value
'''
manager.write_text(config.replace(old, normalize.strip("\n")))
source.write_text(text[:pos] + insertion.rstrip() + text[pos:])

# Exercise the exact inserted code with local URLRequests. Never send them.
test = '''
import Foundation
func check(_ requestParameters: [String: any Sendable], expected: Bool) {
    var request = URLRequest(url: URL(string: "https://example.invalid")!)
''' + insertion + '''
    precondition(request.value(forHTTPHeaderField: "X-Apple-Client-App-Name") == (expected ? "SideStore" : nil))
    precondition(request.value(forHTTPHeaderField: "X-Apple-I-Client-Bundle-Id") == (expected ? Bundle.main.bundleIdentifier : nil))
}
check(["o": "init"], expected: true)
check(["o": "complete"], expected: true)
check(["o": "apptokens"], expected: false)
check([:], expected: false)
'''
test += '''
enum AppConstants {
    enum Anisette {
        static let defaultClientInfo = "<Model> <macOS;26.6;25F84> <App>"
    }
}
struct Headers {
    var clientInfo: String
    mutating func update(_ body: (inout Headers) -> Void) { body(&self) }
}
func normalized(_ value: String) -> String {
    let config = Headers(clientInfo: value)
    var headers = Headers(clientInfo: "")
    headers.update {
''' + normalize + '''
    }
    return headers.clientInfo
}
let fixed = "<Model> <Mac OS X;26.6;25F84> <App>"
precondition(normalized("") == fixed)
precondition(normalized(AppConstants.Anisette.defaultClientInfo) == fixed)
precondition(normalized(fixed) == fixed)
precondition(normalized("<macOS;custom>") == "<macOS;custom>")
'''
test += apply_recovery(source, manager)
Path(sys.argv[2]).write_text(test)
