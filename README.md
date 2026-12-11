# omarchy-notifications

The stock Omarchy notification daemon (`omarchy.notifications` 4.6) with a glass look, positions, a floating notification center behind a bell in the bar, settings, per-app rules and snooze on top. It's a drop-in for `omarchy.notifications`: same `history.json`/`live.json`/`quiet.json`, same `omarchy-shell notifications …` commands, so `SUPER + ,` and friends keep working.

Stock code is MIT, © Basecamp / Omarchy contributors (the engine began as Omapager, © Neil Jagdish Patel).

## Install

```bash
./install.sh
```

Symlinks the repo to `~/.config/omarchy/plugins/eduardo.notifications`, enables it (Omarchy turns the stock plugin off while this one is on), puts the bell before the power button and binds `SUPER + N` to the center.

Rollback: `omarchy plugin disable eduardo.notifications` (or `./uninstall.sh`). The stock plugin comes back on its own and reads the same history.

## How it's built

- `Service.qml`, `Toast.qml`, `Store.js` and the other stock files are stock 4.6 with small hooks, each marked `eduardo:`. Everything they call lives in `Extras.qml` (settings, center, rules, snooze, web apps, history images, positions, the upstream watcher) and `components/`.
- `upstream/` is the untouched stock copy those files came from, `upstream.version` its Omarchy version. `diff -ru upstream .` is exactly what we changed.

From stock you get decks per app or site, the button bar (sender actions, `--action` buttons, copy a verification code), keyboard mode (`SUPER + CTRL + ,`), clickable links, duplicate collapsing, codes redacted in history, and a click on a web notification focusing the browser window that has that site.

## What we add

- **Toasts**: glass style (black, near-opaque, blurred) or the stock look, adjustable card width, padding and text size, app label, timer bar or ring, optional footer buttons (App, Open, Snooze, Dismiss), six positions, focused or primary monitor, max decks on screen with a `+N more` pill.
- **Center**: click the bell or press `SUPER + N`. Live toasts and the last 24 h of history (stock keeps 24 h / 100), grouped per app, clear per app or all. `esc` or a click outside closes it. Right click on the bell toggles do not disturb. `showHistory` opens it.
- **History images**: stock never stores images in history; we keep a copy of each local image when it arrives (`~/.local/state/omarchy/eduardo-notifications/images`) so screenshots and avatars still show in the center. Pictures sent as raw pixels (`image://qsimage`) can't be copied, and images of notifications with verification codes are never kept.
- **Settings**: gear in the center. Everything is also in `~/.config/omarchy/notifications.json` and reloads live.

| Setting | Default |
|---|---|
| Style: glass / omarchy (stock look) | glass |
| Footer with App, Open, Snooze, Dismiss | off |
| Timer (bar / ring / none), hide after | bar, 8 s |
| Critical stays or auto-hides | stays |
| Position (6 spots) and monitor (focused / primary), max decks on screen | top right, focused, 4 |
| Snooze for | 10 min |
| Center shortcut, bar badge (count / dot / none) | `SUPER + N`, count |
| Do not disturb schedule, silence over fullscreen | off, off |
| Card width, padding (sides), text size over stock | 513 px, 30 px, +2 px |
| Site icon for web apps, glass opacity, blur | on, 97 %, on |
| Per-app rules: normal / center only / mute, hide text in toasts | — |

Muted apps never reach history; center-only ones go there like Do Not Disturb does. Omarchy's own action toasts and critical `notify-send` alerts get through both.

## Web apps

Chrome-family browsers put the site in the notification, so toasts from `app.slack.com` show the installed web app's name and icon, or the site's own favicon (fetched once from that site, cached in `~/.cache/eduardo-notifications/favicons`). Firefox-family browsers (Zen) don't send the site at all.

## Shortcut and blur

The shortcut and the blur layer rule live in `~/.local/state/omarchy/toggles/hypr/eduardo-notifications.lua`, which Hyprland loads after `bindings.lua`. `bin/eduardo-notifications-hypr` writes it, reloads Hyprland and puts the old file back if the reload reports errors. Your `bindings.lua` is never edited.

## When Omarchy updates

On start the plugin compares `upstream/` with the installed stock plugin. If they differ you get a sticky notification; clicking it shows the diff. To port it:

```bash
bin/eduardo-notifications-upstream-diff --merge   # 3-way merge into our copies, refresh upstream/
omarchy-restart-shell
```

Conflicts are left as `<<<<<<<` markers in the files it names, usually next to an `eduardo:` hook.

## Developing

The plugin is `keepLoaded`, so the shell doesn't hot-reload it: run `omarchy-restart-shell` after a change and read errors with `qs log -p "$OMARCHY_PATH/shell"`.

## Tests

```bash
node test/model-test.js
node test/store-test.js
```
