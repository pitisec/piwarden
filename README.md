<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="piWarden app icon">
</p>

<h1 align="center">piWarden</h1>

<p align="center">
  A native Mac password manager for <a href="https://github.com/dani-garcia/vaultwarden">Vaultwarden</a> and Bitwarden.<br>
  Swift and SwiftUI, built for macOS 26.
</p>

> [!NOTE]
> **This is a personal fork** of [sinhong2011/triwarden](https://github.com/sinhong2011/triwarden), not the official
> Triwarden. The `develop` branch carries the fork's own changes; `main` mirrors upstream. For the official app,
> its releases and its issue tracker, go to the upstream repository.

<p align="center">
  <a href="https://github.com/sinhong2011/triwarden/releases/latest/download/Triwarden.dmg"><img src="https://img.shields.io/badge/Download-for%20macOS-000000?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="Download the latest Triwarden DMG for macOS"></a>
</p>

<p align="center">
  <a href="https://github.com/sinhong2011/triwarden/actions/workflows/ci.yml"><img src="https://github.com/sinhong2011/triwarden/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License: GPL-3.0"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
</p>

## Features

**Your vault, natively**
- Logins, secure notes, cards, identities, SSH keys, bank accounts, driver's licences and passports, with folders, favorites, custom fields, Archive and Trash;
  password history, clone, and "ask for master password" on sensitive items. Add, rename, replace, download and remove attachments in the item editor.
- Several accounts at once, across servers: self-hosted Vaultwarden or Bitwarden, and Bitwarden cloud (US and EU).
  Password, two-step and single sign-on (SSO) login are supported.
- Shared vaults (Bitwarden organizations) and their shared folders (collections): a Vaults section (My vault and
  each shared vault; ⌘-click to see several together), shared folders nested like your own, move items into a shared vault, change shared folders, event logs for admins; live
  sync over WebSocket.
- Pick many items (⌘-click, ⇧-click, ⌘A) to move, archive, trash or restore them at once.
- Item history: when it was created and last edited, when its password changed, and its earlier passwords.
- Works offline from the encrypted cache; edits go straight to the server.
- Future item types remain visible and read-only, with their encrypted data preserved. Writes and exports
  that cannot safely handle them stop with an explanation.

**Fast to reach**
- One search over every vault (⌘F), with filters that stay on between launches: type, folder, vault, favorites,
  one-time code, passkey and Watchtower issue. Pick them from the filter menu or type them — `type:card`, `has:otp`,
  `#Work` — with suggestions as you type; ⌫ takes the last one off. See [Search](docs/search.md).
- Every shortcut on one page: Help › Keyboard Shortcuts (⌃⇧/).
- A command palette from anywhere (⇧⌘Space in any app, piWarden included, or a shortcut you choose) to find any item or run any
  command. Called over a browser or an app, it puts that page's (or app's) logins first, and ↵ types the username
  and password in, like KeePass auto-type (⌃↵ username, ⌥↵ password, ⇧ also submits). The menu bar panel shows the
  page's logins too.
- Global shortcuts you set in Settings › Shortcuts: the palette, fill the page or app you're in (⌥⌘\\ types its
  only login), show the window, copy a new password, lock. Menu shortcuts change in System Settings like any app's.
- A menu bar panel with the item you need, one-time codes and the generator.
- Create a login from the active browser tab to prefill its name and website.
- Two-finger swipes between sidebar, list and item on narrow windows.

**Deep macOS integration**
- System AutoFill for passwords, **passkeys** and one-time codes, in Safari, Chrome and apps; equivalent domains
  (a google.com login fills on youtube.com).
- Touch ID or PIN unlock, one touch for every account; a lock timeout per account, and log out instead of lock if you
  prefer.
- Copied secrets clear themselves from the clipboard, with a countdown in the window's footer.
- An SSH agent backed by your vault's SSH keys (sign git commits too).
- A browser extension that fills and saves logins with approval in the app: Safari, Chrome, Edge, Brave, Arc and
  Firefox, plus Vivaldi, Opera, Helium, Zen, LibreWolf and most other Chromium- or Firefox-based browsers
  (connect them in Settings). On sign-up forms it suggests a strong password and your email or a private
  `you+tag@` address, then asks "Save this login?" in the page.
  Passkey sign-in uses macOS System AutoFill; it is not yet handled by the browser extension.
- App Intents and Shortcuts; a `tw` command-line tool; and an option to hide piWarden from screenshots, recordings and screen sharing.

**Security tools**
- Watchtower: weak, reused, breached and unsecured (http://) passwords, and sites that offer two-step login you
  haven't set up (k-anonymity for breaches; nothing leaves in the clear). The list marks each item's issue, and
  "Change on Site" opens the site's own change-password page. Reused passwords become a guided cleanup: pick the
  login to keep, then change or remove the rest.
- Account security: fingerprint phrase, two-step login (authenticator app, email, recovery code), change the master
  password or KDF, devices, sign out everywhere, and approve sign-ins from your other devices.
- Emergency access: trusted contacts who can view or take over your vault after a wait you choose.
- A generator for passwords, passphrases (EFF wordlist) and usernames, with history.
- Send: share text or files with an encrypted link; edit it later and keep the same link.
- Self-hosted-server support for private certificate authorities and extra request headers such as Cloudflare Access tokens.
- Import from Bitwarden, 1Password, LastPass, KeePass, Proton Pass, Dashlane, Apple Passwords, Chrome and Firefox;
  export in Bitwarden's formats, including password-protected JSON, or as a password-protected KeePass (.kdbx)
  database that opens in KeePassXC, KeePassium and Strongbox.

## Build from source

Requirements: macOS 26, Xcode 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Node.js and pnpm.

```bash
brew install xcodegen node pnpm
```

```bash
git clone https://github.com/sinhong2011/triwarden.git
cd triwarden
make run        # generate the project, build and open the app
```

| Command | What it does |
| --- | --- |
| `make` | List all commands |
| `make run` | Generate the project, build the Debug app and open it (quits any other running copy first) |
| `make test` | Unit tests for the crypto, API, import/export and SSH agent (`Packages/VaultCore`) |
| `make test-dev` | Integration tests against the disposable Vaultwarden environments on the configured remote Docker host |
| `make selftest` | End-to-end app self-test against that remote development environment (`DevServer/`) |
| `make selftest-compatibility` | Offline synthetic checks for future item types, cache reopen and mutation protection |
| `make selftest-secrets` | Signed-app Keychain and local API-key profile checks using isolated test data |
| `make uitest` | Click-through UI tests on a demo vault (quit any running copy first) |
| `make snapshots` | Light and dark renders of every screen into `build/snapshots` (`ONLY=login,send` for just those) |

Core logic lives in the `Packages/VaultCore` Swift package: `TriCrypto` (KDFs, EncString, keys, TOTP,
generators, passkeys), `VaultwardenAPI` (login, 2FA, SSO, sync, edits, attachments, Send, import/export),
`SSHAgent` (SSH approvals and browser native messaging), and `SecretsAgent` (approved local tool launches).
The app is in `App/`, the AutoFill extension in `AutoFill/`, browser extensions in `BrowserExtension/`.

## Command line

For vault lookups, turn on **Settings > Developer > Answer the tw command**.
Open **Terminal Helper Setup…** on that page (or **Triwarden › Install Terminal Helper…**) and choose **Copy & Open Terminal**.
Paste the command, enter your Mac password, and the sheet notices when `tw` is installed. **Show command** shows exactly what runs.

`tw status`, `tw get github | pbcopy`, `tw code github`, `tw list mail`, `tw generate --length 32`, `tw lock`.
Reading from the vault asks for Touch ID in the app.

Local API-key tools are optional developer features. New users start with these pages hidden.
Enable **Settings > Developer > Show Secrets**, then open **Secrets**.
Start with **Import from an .env file**, **Use a key already in the vault**, or **Walk me through it**.
The guide covers key storage, tool setup, helper installation, first approval, and repeat use.
It includes a dummy-key exercise that needs no provider account or API charges.

Use the copied launch command or its `tw-` alias to start the saved tool. Once remains the default approval.
While a tool has temporary access, a status at the top of the screen can show the time left and let you end it.
Use `tw run` to choose a saved tool in Terminal and `tw tools list` to see its exact launch commands.
Each API-key item shows which tools use it; **Access › Permissions** and **Access › History** show active grants and previous decisions.
The program receives the selected keys and can retain or transmit them.
Start with [Getting started](docs/local-api-keys-getting-started.md).
See the [Terminal guide](docs/local-secrets-dx.md) for commands and [Local API credentials](docs/local-secrets.md) for security limits.

## Security

Your master password and decrypted vault keys never leave the Mac; the server only ever sees encrypted vault data.
Touch ID protects a local encrypted copy of the vault key with a Secure Enclave key, while refresh tokens and custom
server headers live in the Keychain. See [SECURITY.md](SECURITY.md) for the details, the threat model, and how
to report a vulnerability privately.

## Accessibility and languages

The app provides VoiceOver labels, keyboard shortcuts, Increase Contrast and Reduce Motion support.
Validation limits and remaining gaps are documented in
[ACCESSIBILITY.md](ACCESSIBILITY.md). The app speaks English, Deutsch, 繁體中文, 粵語, 简体中文, 日本語, 한국어, Français, Español, Polski and ไทย.

## Support

Email [support@triwarden.cc](mailto:support@triwarden.cc) for purchase or product questions. For bugs, open
a [GitHub issue](https://github.com/sinhong2011/triwarden/issues); for security reports, see [SECURITY.md](SECURITY.md).

## Contributing

Issues and pull requests are welcome. Commits follow [Conventional Commits](https://www.conventionalcommits.org)
(`feat:`, `fix:`, …), which drive the changelog and releases; see [docs/RELEASING.md](docs/RELEASING.md).
The [roadmap](docs/ROADMAP.md) and [open issues](https://github.com/sinhong2011/triwarden/issues) show what's next.

## License

piWarden is free software under the [GNU General Public License v3.0](LICENSE): you may use, study, share and
change it, and anyone who distributes a modified version must publish its full source under the same license.
Third-party components and their licenses are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md); the app
shows them in Settings › About › Acknowledgements.

**Name and icon.** The license covers the code, not the name. "Triwarden" and the app icon may not be used for
modified versions or other products without permission: forks must use their own name and icon, and must not
suggest they are the official app.

piWarden is not affiliated with Bitwarden, Inc. or the Vaultwarden project. Bitwarden is a trademark of
Bitwarden, Inc.
