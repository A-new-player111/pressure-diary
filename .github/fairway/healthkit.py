"""Apply after the Fairway overlays. Keep the capability opt-in per executable."""
from pathlib import Path
import sys

store, sign = map(Path, sys.argv[1:])
models = sign/'Sources/Models'
core = store/'SideStore/Core'

def before(file, anchor, code, count=1):
    text = file.read_text()
    if text.count(anchor) != count:
        raise RuntimeError(f'{file}: upstream changed at {anchor}')
    file.write_text(text.replace(anchor, code + anchor))

feature = models/'Feature.swift'
before(feature, '        case .appGroups: ', '        case .healthKit: self = .healthKit\n')
before(feature, '    static let appGroups:', '    static let healthKit: Feature = "HK421J6T7P"\n')
before(feature, '        .appGroups,', '        .healthKit,\n', 2)
before(models/'Entitlement.swift', '        .appGroups,\n        .interAppAudio,\n        .getTaskAllow,\n        .increasedMemoryLimit,\n        .increasedDebuggingMemoryLimit,\n        .extendedVirtualAddressing,\n        .teamIdentifier,\n        .keychainAccessGroups,\n        .applicationIdentifier\n', '        .healthKit,\n')
watch = models/'WatchBundleSupport.swift'
before(watch, 'name: String, team: Team, session: Session) async throws -> ProvisioningProfile', 'healthKit: Bool = false, ')
before(watch, '        let result: ProfileResponse', '''        if healthKit {
            let _: AppIDResponse = try await sendRequest(url: Constants.URLs.updateAppID,
                additionalParameters: ["DTDK_Platform": "watchos", "appIdId": appID.identifier,
                                       Feature.healthKit.rawValue: true], session: session, team: team)
        }
''')
settings = core/'WatchSupportSettings.swift'
before(settings, '            let profile = try await ALTAppleAPI.shared.watchProfile(bundleID: id,', '''            let needsHealth = app.entitlements["com.apple.developer.healthkit"] as? Bool == true
''')
before(settings, 'name: "Fairway Watch", team: team, session: session)', 'healthKit: needsHealth, ')
before(settings, '            try WatchBundleSupport.validate(profile, bundleID: id,', '''            if needsHealth && (profile.entitlements["com.apple.developer.healthkit"] as? Bool != true) {
                throw WatchSupportError.invalid("Apple Watch profile lacks HealthKit. Check the watchOS App ID and regenerate its profile.")
            }
''')
before(core/'Operations/PipelineOperations/FetchProvisioningProfilesOperation.swift', '        self.debugLog("[FetchProvisioningProfiles] Provisioning profile fetched', '''        if targetAppBundle.entitlements["com.apple.developer.healthkit"] as? Bool == true &&
            (profile.entitlements["com.apple.developer.healthkit"] as? Bool != true) {
            throw OperationError.invalidParameters("iOS profile lacks HealthKit. Check the iOS App ID and regenerate its profile.")
        }
''')
before(sign/'Sources/CodeSigning/CodeSignerAPI.swift', '        var entitlementsByURL:', '''        let healthRequired = Set(([appBundle] + appBundle.watchSigningBundles).filter {
            $0.entitlements["com.apple.developer.healthkit"] as? Bool == true
        }.map { $0.fileURL.resolvingSymlinksInPath() })
''')
before(sign/'Sources/CodeSigning/CodeSignerAPI.swift', '            verboseLog("[SideSign] Filtered entitlements', '''            if healthRequired.contains(app.fileURL.resolvingSymlinksInPath()) &&
                (filteredEntitlements["com.apple.developer.healthkit"] as? Bool != true) {
                throw WatchSupportError.invalid("HealthKit was lost before signing.")
            }
''')
before(sign/'Sources/CodeSigning/CodeSignerAPI.swift', '            debugLog("[SideSign] AppBundleSigner.signApp completed successfully")', '''            for url in healthRequired {
                guard let signed = AppBundle(fileURL: url),
                      signed.entitlements["com.apple.developer.healthkit"] as? Bool == true else {
                    throw SignerError.invalidApp(cause: "Missing HealthKit after signing.")
                }
            }
''')
