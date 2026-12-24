import Foundation

enum AppGroup {
  static let identifier: String = {
    let configured = Bundle.main.object(forInfoDictionaryKey: "OpenStrapAppGroupIdentifier") as? String
      ?? "group.com.example.openstrap"
    // SideStore re-signs with the installer's own team and appends its id to the
    // group, publishing the real name under ALTAppGroups. Without this the app
    // and the widget open a container neither is entitled to. Absent on every
    // other kind of build, where the configured name is already right.
    let provisioned = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    return provisioned.first { $0 == configured || $0.hasPrefix(configured + ".") } ?? configured
  }()
}
