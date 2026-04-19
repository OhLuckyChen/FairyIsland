import Foundation
import Darwin

public enum AppBrand {
    public static let appName = "fairyisland"
    public static let lowercasedName = "fairyisland"
    public static let helperExecutableName = "fairyisland-bridge"
    public static let hookScriptName = "fairyisland-hook.sh"
    public static let remoteHookFileName = "fairyisland-remote-hook.py"
    public static let opencodePluginFileName = "fairyisland.js"
    public static let bundleIdentifier = "com.fairyisland.app"
    public static let resourceBundleName = "FairyIsland_FairyIsland"

    public static let socketEnvKey = "FAIRYISLAND_SOCKET_PATH"
    public static let remoteHostIdEnvKey = "FAIRYISLAND_REMOTE_HOST_ID"
    public static let remoteHostNameEnvKey = "FAIRYISLAND_REMOTE_HOST_NAME"
    public static let sourceEnvKey = "FAIRYISLAND_SOURCE"
    public static let debugEnvKey = "FAIRYISLAND_DEBUG"
    public static let skipEnvKey = "FAIRYISLAND_SKIP"

    public static let supportDirectoryName = ".fairyisland"

    public static func supportDirectory(home: String = NSHomeDirectory()) -> String {
        home + "/\(supportDirectoryName)"
    }

    public static func supportFile(_ fileName: String, home: String = NSHomeDirectory()) -> String {
        supportDirectory(home: home) + "/\(fileName)"
    }

    public static func socketPath(uid: uid_t = getuid()) -> String {
        "/tmp/\(lowercasedName)-\(uid).sock"
    }

    public static let remoteSocketPath = "/tmp/fairyisland.sock"

    public static func normalizeBranding(in text: String) -> String {
        text
            .replacingOccurrences(of: "FairyIsland", with: appName)
            .replacingOccurrences(of: "fairyisland", with: lowercasedName)
    }
}
