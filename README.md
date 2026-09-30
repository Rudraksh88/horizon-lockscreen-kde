# Horizon Lock

A cinematic Plasma lockscreen in a Liquid Glass style: a glass clock, avatar,
and password field over your lock screen wallpaper. A native KWin effect blurs
and shrinks the desktop, window blur included, into a curved fade on lock, then
reverses the transition after KDE unlocks the session.

**Version 0.3.1: Liquid Glass greeter, lock screen wallpaper, window blur kept in
the transition.** Verified on KWin / Plasma / KScreenLocker 6.7.0, Qt 6.11.1,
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
