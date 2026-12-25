import Foundation

enum SSHCommand {
    /// `ssh [-p port] [user@]host` for a link VaultItem.link already rebuilt from a plain user, host and port. Passed as
    /// arguments, never through a shell.
    static func arguments(_ url: URL) -> [String]? {
        guard let host = url.host(percentEncoded: false), !host.isEmpty, !host.hasPrefix("-") else { return nil }
        var command = ["ssh"]
        if let port = url.port { command += ["-p", String(port)] }
        if let user = url.user(percentEncoded: false), !user.isEmpty {
            guard !user.hasPrefix("-") else { return nil }
            command.append("\(user)@\(host)")
        } else {
            command.append(host)
        }
        return command
    }
}
