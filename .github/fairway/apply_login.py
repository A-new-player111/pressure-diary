# Apply the SideStore login metadata fix to the pinned Fairway SideSign source.
import hashlib
import sys
from pathlib import Path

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
source.write_text(text[:pos] + insertion + text[pos:])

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
Path(sys.argv[2]).write_text(test)
