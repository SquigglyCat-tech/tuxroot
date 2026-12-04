# The TuxRoot desktop

## Stack

```
startx
 └─ /usr/bin/tuxroot-session
     ├─ xsetroot -solid #d9eaf9        (fallback backdrop)
     ├─ xcalc &                        (calculator — autostart, per spec)
     ├─ (sleep 3; firefox &)           (Firefox ESR — autostart, per spec)
     └─ exec jwm                       (system config: /etc/system.jwmrc)
```

* **WM:** JWM 2.4.x — a single ~300 KB binary. No compositor, no daemon,
  no settings DB. Idle footprint: a few MB.
* **Wallpaper:** `tuxroot-wallpaper.png` (your Tux on an ice gradient),
  applied by JWM's `<Background type="scale">` inside `<Desktops>`.
* **Tray:** "Tux" button (opens the root menu), window list, clock.
* **Root menu:** right-click the desktop — Firefox, Calculator, Terminal,
  Installer, About, fetch, restart/logout, reboot/poweroff. Icons come
  from `/usr/share/tuxroot/icons` via `<IconPath>`.
* **Window style:** ice-blue (`#1c71d8`) active title bars, white text.

## Autostart knobs

| Variable               | Effect                              |
|------------------------|-------------------------------------|
| `TUXROOT_NO_BROWSER=1` | skip the Firefox autostart          |
| `TUXROOT_NO_CALC=1`    | skip the calculator autostart       |

The live "Desktop" boot entry and `tuxroot-live-desktop` run the session
as an autologin kiosk (logout restarts it). On installed systems, log in
and type `desktop`.

## Keybindings (mask `4` = Super/Win)

| Key        | Action                          |
|------------|---------------------------------|
| Super+Return | xterm                          |
| Super+f    | Firefox                         |
| Super+c    | xcalc                           |
| Super+t    | xterm -e tuxroot fetch          |

## Customizing

The build installs the TuxRoot theme at `/etc/system.jwmrc`,
`/etc/jwm/system.jwmrc` and `/etc/jwmrc`. NB: the Alpine jwm binary
reads its system config from **/etc/system.jwmrc** — that's where the
jwm package ships its generic sample, so it *must* be overwritten (or
the wallpaper and Tux menu silently don't load and you get a black
root). Users override everything via `~/.jwmrc`.
JWM 2.4.x syntax notes (verified against the 2.4.6 parser):

* wallpaper lives in `<Desktops><Background type="scale|tile|solid">…</Background></Desktops>`
  (a `<StartupCommand>xsetroot -solid …</StartupCommand>` would *overwrite*
  it — don't add one);
* the taskbar is a top-level `<Tray>` (TrayButton/TaskList/Clock inside);
* key actions are plain text: `<Key key="f" mask="4">exec:firefox</Key>`;
* root-menu trigger buttons: `<TrayButton label="Tux">root:3</TrayButton>`
  (the number refers to the RootMenu's `onroot` button set).

## Adding an app

Drop the binary in and add one line to your `~/.jwmrc` root menu:

```xml
<Program icon="tuxroot-48" label="My App">my-app</Program>
```

No desktop-file database, no autostart directory hell — that's the point.

## Memory (honest numbers)

| Piece            | Idle RAM   |
|------------------|-----------|
| Xorg (fbdev/modesetting) | ~15-20 MB |
| JWM + tray       | ~3-5 MB    |
| xcalc            | ~1-2 MB    |
| xterm            | ~2-4 MB    |
| **desktop total**| **~25 MB** |
| Firefox ESR      | ~400-800 MB (the web, unfortunately) |
