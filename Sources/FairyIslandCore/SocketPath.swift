import Foundation
import Darwin

public enum SocketPath {
    public static var path: String {
        let env = ProcessInfo.processInfo.environment
        if let env = env[AppBrand.socketEnvKey] {
            return env
        }
        return AppBrand.socketPath()
    }
}
