# Extension toolbar popup (feat #51)

## Intent

Clicking the browser extension's icon opens a small window like Bitwarden's. It shows the active tab's logins, ready to fill or copy, and a generator. It is for quick use on the open page. Searching the whole vault is out of scope and would be a separate feature, because the app would need a new command that shows the extension every item name.

## Design

- **This site tab.** It lists the page's logins from the same names-only `match` that the right-click menu uses. "Sign in with" logins are left out.
  - Each row has an icon, a name, a username, a **Fill** button and a **⋯** menu.
  - **Fill** sends `trigger: fill` to the page, the same way the right-click Autofill does. The popup then closes.
  - The **⋯** menu offers Copy username, Copy password and Copy verification code. Copying is done by the app through `copy`, after its approval, so no secret reaches the extension.
- **Generator tab.** It gets a password or passphrase from the app's `generate`, using the app's saved options.
  - The length slider sends only `length`.
  - Copy writes the fresh, unsaved value, as the in-page generator already does.
- **Locked vault.** The popup says the vault is locked and shows **Unlock in Triwarden**, which sends a non-silent `match` with `foreground`. The popup checks again every 1.5 s, so the list appears once the vault opens.
- **App unreachable.** The popup shows the same message as in the page (`bridgeDownMessage`).
- **No logins.** The popup says "No logins for this site". On pages where the extension doesn't run, it says that logins appear on websites.
- **Messages.** The popup sends `{ popup, tabId }` messages to the background script. The background script accepts them only from extension pages, meaning `sender.tab` is unset and `sender.id` is the extension's. The page address comes from the tab's top frame, never from the popup.
- **Scope.** Chromium and Firefox only; Safari is excluded (`manifest.exclude`). There are no new permissions and no new app commands. The #50 badge stays.
- **Strings.** `popup.*` keys in en, pl, es and el.
