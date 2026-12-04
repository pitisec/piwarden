import Foundation

/// The user's real home directory, also in a sandboxed app, where `homeDirectoryForCurrentUser`
/// and `NSHomeDirectory()` point into the app's container.
public enum RealHome {
    /// From the user database; `NSHomeDirectory()` when it has no entry.
    public static var path: String {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return String(cString: directory)
        }
        return NSHomeDirectory()
    }
}
