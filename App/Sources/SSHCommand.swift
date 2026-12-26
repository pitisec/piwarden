import Foundation

enum SSHCommand {
    /// `ssh [-p port] [user@]host` for a link VaultItem.link already rebuilt from a plain user, host and port.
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

    /// A one-off `.command` script that deletes itself and runs the command. Every argument is single-quoted, so the
    /// shell reads each one as plain text.
    static func script(_ command: [String]) -> String {
        let quoted = command.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return "#!/bin/sh\nrm -f -- \"$0\"\nexec " + quoted.joined(separator: " ") + "\n"
    }
}
