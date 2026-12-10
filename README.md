# Horizon Lock

A cinematic Plasma lockscreen in a Liquid Glass style: a glass clock, avatar,
and password field over your lock screen wallpaper, with a macOS-style menu
bar of status items. A native KWin effect blurs and shrinks the desktop, window
blur included, into a curved fade on lock, then reverses the transition after
KDE unlocks the session. A matching SDDM theme is the login window.

**Version 0.4.0: rolling clock digits, a menu bar with input source, battery,
Wi-Fi and power menus in the desktop's Kvantum style, the macOS login window's
user list, SF Symbols, and an SDDM login window with a desktop session
picker.** Version 0.3.1: Liquid Glass greeter, lock screen wallpaper, window
blur kept in the transition. Verified on KWin / Plasma / KScreenLocker 6.7.0, Qt 6.11.1,
Wayland. The effect has passed isolated GPU tests with two outputs and mixed
scaling, and with this machine's third-party effects loaded. The real greeter
successfully authenticated and exited in testing mode; its UI also passes
mocked-backend tests. The complete session lock/unlock handoff,
fingerprint-specific behavior, suspend/resume, and HDR still need live
validation.

![KDE greeter](captures/native/greeter.png)

## Build

Requires CMake, a C++20 compiler, Qt Quick/QuickControls2/ShaderTools, ECM,
KF6CoreAddons, and development files matching the installed KWin and
KScreenLocker. Native KWin effects use a private ABI: rebuild after KWin
upgrades. The activation helper refuses a different running KWin version.

```sh
cmake -S . -B build -G Ninja
cmake --build build -j 4
```

The build produces the standalone motion preview, the native effect, the
native test's blur probe, and the shell package including its compiled QML
shaders. To build only the preview and shell assets, pass
`-DHORIZON_BUILD_KWIN=OFF`.

The greeter uses SF Pro Display and SF Pro Text when they are installed, and
Inter otherwise.

The greeter's glyphs are [SF Symbols](https://developer.apple.com/sf-symbols/),
which are Apple's and are not part of this repository: the build renders them
from a local [sfsymbols-svg](https://github.com/brendanballon/sfsymbols-svg)
export (`scripts/symbols.py`). It looks in `~/Desktop/sfsymbols-svg-master/symbols`;
point it elsewhere with `-DHORIZON_SF_SYMBOLS=/path/to/sfsymbols-svg/symbols`.
Apple's license limits SF Symbols to Apple platforms: keep builds that include
them for your own use.

The battery icons are from the author's [Zephyr icon theme](https://github.com/Rudraksh88/zephyr-icons),
bundled in `shell/contents/lockscreen/battery` under the same GPL-2.0-or-later
as the rest of Horizon.

## Install and activate

```sh
python3 scripts/manage.py install
python3 scripts/manage.py status
```

Installation stages files in `~/.local/share/plasma/shells/org.rtx.horizon` and
`~/.local/lib/qt6/plugins/kwin/effects/plugins/horizonlock.so`. It does not
activate or lock anything. Existing Horizon files are backed up under
`~/.local/state/horizon-lock`. The shell package inherits Plasma's normal
desktop resources and leaves the existing customized system greeter intact.

KWin's Qt plugin search path must include `~/.local/lib/qt6/plugins`, as it
already does on this machine. If it does not, add that path to your session's
`QT_PLUGIN_PATH` and log in again before activation.

Preview the actual KDE greeter in a closable test window first:

```sh
/usr/lib/kscreenlocker_greet --testing --shell "$PWD/build/shell"
```

Testing mode does not lock the session, but the greeter still uses KDE's real
authentication backend. **Closing the window without unlocking counts as a
failed login:** the greeter cancels its PAM conversation, and `pam_faillock`
records that. By default, three within 15 minutes lock the account, including
the real lock screen and `sudo`, for 10 minutes. Unlock in the test window
instead, or clear the records afterwards:

```sh
faillock --user "$USER"          # list
faillock --user "$USER" --reset  # clear
```

Explicitly activate for the next normal lock:

```sh
python3 scripts/manage.py activate
```

This loads native code into the running KWin and saves the prior
`horizonlockEnabled` entry before enabling the effect. It does not trigger a
lock or restart Plasma.

The loaded effect selects Horizon for the lock screen only: it adds
`PLASMA_DEFAULT_SHELL=org.rtx.horizon` to the environment KWin gives the
greeter it starts, and the greeter uses that shell package when `plasmashellrc`
names none. No other process sees it, so the desktop keeps its shell and
layout, and unloading the effect (`restore`) returns the next lock to Plasma's
lock screen. `activate` refuses when `plasmashellrc` selects a shell package,
because that setting drives the desktop and the lock screen alike.

**Do not set `[Shell] ShellPackage=org.rtx.horizon` in `plasmashellrc`.**
Version 0.3.0 and earlier did: plasmashell then starts the Horizon shell at the
next login, which keeps its layout in `plasma-org.rtx.horizon-appletsrc`, so the
desktop comes up with default panels and wallpaper. Your layout remains in
`plasma-org.kde.plasma.desktop-appletsrc`; `restore` removes the setting, and
`systemctl --user restart plasma-plasmashell` brings the layout back.

KWin never unloads an effect's code: after reinstalling the effect, KWin keeps
running the build it loaded first until you log out and back in. `activate`
warns about this, and `status` reports it as `"effect_current": false`. The
greeter QML, which starts afresh at each lock, needs no new session.

To update only the greeter, for example after a QML change, while the effect
stays loaded:

```sh
python3 scripts/manage.py install --shell-only
```

Restore, including from a terminal on another TTY if necessary:

```sh
python3 /home/rtx/dev/horizon-lock/scripts/manage.py restore
```

Restoration changes only the saved entries and unloads the effect when KWin
is reachable. It preserves unrelated settings and detects settings changed
since activation. Without access to KWin, the restored settings take effect
at the next login. Installed files remain available for another trial.

## Wallpaper

Horizon shows KDE's lock screen wallpaper. Set it in System Settings > Screen
Locking > Configure Appearance, or from a terminal:

```sh
python3 scripts/manage.py wallpaper ~/Pictures/some-image.jpg
python3 scripts/manage.py wallpaper   # print the current one
```

The command copies the image to `~/.local/share/horizon-lock`, so the lock
screen does not depend on removable or network storage, and points KDE's
setting (`kscreenlockerrc`) at the copy. `restore` does not change the
wallpaper; KDE's own lock screen uses the same setting.

The greeter shows any wallpaper plugin. The native transition draws the same
image as its wipe reveals the lock screen when the plugin is Image and the image is a
local file or wallpaper package, with Crop (the default) or Stretch filling.
Otherwise the transition keeps its horizon background until the greeter
appears. It decodes the image in the background after a change, so the first
lock straight after a change may not show it yet.

## Menu bar, menus and users

The top right holds the status items macOS's login window shows, vibrant as
macOS draws its menu bar: plus-lighter, white light added to the wallpaper
(min(1, S + D), through Qt Quick's zero-alpha additive path), or darkened
over a light one, one choice for the whole bar:

- Input source: the keyboard layout's short name. Its menu switches layouts,
  and shows the on-screen keyboard where KWin has one.
- Battery: the Zephyr icon theme's battery, in steps of ten, with a bolt while
  charging, red when nearly empty and amber when low. Its menu gives the charge,
  power source and time remaining.
  From Plasma's battery applet model; hidden without an internal battery.
- Wi-Fi: the signal in three steps, slashed when off. Its menu turns Wi-Fi on
  or off and lists networks in range; saved and open networks connect from
  it, and new networks that need a password are listed but unavailable, since
  a lock screen cannot show Plasma's password dialog. From Plasma's network
  applet models; hidden without a Wi-Fi device.
- Power: Sleep and Hibernate (through KScreenLocker, as Plasma's lock screen
  sleeps), Restart, Shut Down and Log Out (Plasma's session management, without
  its confirmation, which cannot show over a lock screen), and Login Window…,
  which starts a new session at SDDM. Each appears when the session allows it.
  Restart, Shut Down and Log Out need no password, as on macOS. An application
  that asks to save its work stops them, out of sight behind the lock screen.

Menus are Qt Quick Controls menus drawn as the desktop's Kvantum theme draws
its QMenus: the greeter is a QGuiApplication and cannot host a QStyle, so
`KvantumStyle.qml` reads the active theme's `.kvconfig` (the glass menu keys
included) and KDE's menu font, and `GlassMenu` draws the body, rows,
highlight and separators from them over the greeter's blurred wallpaper. As
in a QMenu, rows keep a check column only when one of them can be checked,
the highlight's corners are concentric with the body's, and the highlight
leaves with the pointer.

Avatars, and the back button, are the Glass Tray Control Center's circular
pills (`glass-disc.frag`): blurred wallpaper under a light fill, the bell
light and rim tinted by what lies beneath, and a plus-darker ring.

With more than one account (from AccountsService), the field gains a back
button, and Escape in an empty field shows the macOS login window's list of
users: three to a column, with further columns side by side. Picking the
locked user returns to the field; another user switches to their running
session, or opens SDDM's login window.

The clock rolls each changed digit over on its own: the new digit rises in
from below as the old one rises out, through a soft band that sweeps up the
digit (smootherstep, dithered against banding), and digits that change
together start one after another.

## Login window (SDDM)

Desktop sessions (Plasma, Hyprland and so on) are chosen at login, which SDDM
owns. Horizon's SDDM theme is the login window in the same style: the clock,
the list of users, the field, and the menu bar with a desktop session picker
added, and without Wi-Fi: Plasma's network models crash the greeter when it
runs as SDDM's own user. Login Window… on the lock screen, and logging out,
show it.

```sh
cmake --build build
python3 scripts/manage.py sddm               # stage it, as yourself
sddm-greeter-qt6 --test-mode --theme build/sddm/horizon   # preview in a window
sudo python3 scripts/manage.py sddm-install  # install and select it
sudo python3 scripts/manage.py sddm-restore  # remove it
```

SDDM runs as its own user, so staging copies the lock screen wallpaper, the
Kvantum theme's `.kvconfig` and the menu font beside the theme; stage again
after changing them, and after each build, which replaces the staged theme.
`sddm-install` copies it to `/usr/share/sddm/themes/horizon` and selects it
with `/etc/sddm.conf.d/zz-horizon.conf`, which sorts after the other drop-ins;
`sddm-restore` removes both, and SDDM uses its configured theme again. The
fonts and the user's picture must be readable system-wide, as
`/usr/local/share/fonts` and AccountsService's icons are.

## Motion and authentication

- Lock: up to 950 ms, 94% end scale on black, blur, dimming, and a curved
  horizon wipe that rises to reveal the lock screen.
- Unlock: nominally 750 ms, beginning only after KDE's `unlocked` signal. The
  wipe rises again, revealing the desktop from the bottom, so every movement
  runs upward.
- Parallax: behind the wipe the lock screen drifts up into place when locking,
  settling over 1.4 s with a decaying curve that the greeter finishes just
  after its clock rises in, and on out of view when unlocking; the desktop
  drifts up as it recedes and rises into place as it returns.
- KDE's animation speed affects the duration; lock entry is capped at 950 ms.
- A frozen pre-lock desktop image can remain visible during that entry fade
  while KDE is already locking input. Locking is not delayed for animation.
- Desktop images pass through KWin's effect chain, like KWin's own screen
  transform effect, so window blur (KWin Blur, Better Blur DX) and other
  window effects stay in the transition. KWin's blur switches itself off while
  the session is locked; Horizon captures just before locking starts and just
  after KDE unlocks, when blur is still or again active.
- Desktop images stay in GPU memory and are released at the end of the
  transition, on cancellation, display geometry changes, or a sleep signal.
  Production mode has no image-export function enabled. The wallpaper texture,
  no larger than the largest display, stays loaded.
- Password validation belongs to KDE. The QML only presents prompts and
  responses, clears its text fields, and exits after authenticated success.
- Quickshell is not needed.

The standalone preview's controls are a motion design tool; their values do
not currently update the native effect's compiled defaults. The preview still
shows the earlier foreground and horizon background, not the glass greeter.

## Standalone preview

```sh
./build/horizon-preview
./build/horizon-preview --wallpaper '/absolute/path/to/wallpaper.jpg'
```

Space reverses the timeline; F11 toggles fullscreen; Escape returns to a
window. Controls adjust blur, scale, durations, mask, and reduced motion.
This preview uses a synthetic desktop and never authenticates or locks.

## Verification

```sh
cmake --build build --target all_qmllint
/usr/lib/qt6/bin/qmllint build/shell/contents/lockscreen/*.qml
QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 \
  /usr/lib/qt6/bin/qmltestrunner -input tests/greeter -o -,txt
python3 -m unittest discover -s tests -p 'test_*.py'
dbus-run-session -- python3 scripts/verify-native.py
```

The native test needs GPU access, Pillow, KWin's virtual backend, qdbus,
kscreen-doctor, and fusermount3. It creates a private D-Bus session, temporary
configuration and runtime directories, and two virtual outputs. It tests
lock/hold/unlock rendering, distinct output snapshots, window blur in the lock
and unlock snapshots, the wallpaper background's orientation and cropping, the
greeter background matching it, pixel-identical desktop restoration, resource
release, cancellation, mixed scaling, and real greeter loading. It never loads
an effect into the host KWin or submits a password. It kills the test greeter
rather than closing it, stops the services its private D-Bus started, and fails
if `pam_faillock` gained a record.
`HORIZON_LOCK_TEST_MODE=1` enables its diagnostic rendering/capture methods;
do not set that variable in your normal desktop session.

Preview rendering checks, using Xvfb and Mesa:

```sh
xvfb-run -a -s '-screen 0 1440x900x24' \
  env QT_QPA_PLATFORM=xcb QSG_RHI_BACKEND=opengl LIBGL_ALWAYS_SOFTWARE=1 \
  python3 scripts/verify-render.py
```

See [integration notes](docs/integration.md) for the native handoff, limitations,
and remaining live-session checks. Captures are under `captures/`.
