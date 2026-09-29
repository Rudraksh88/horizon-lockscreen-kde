# Horizon Lock

A cinematic Plasma lockscreen with a minimal clock, password field, and subtle
blue horizon. A native KWin effect blurs and shrinks the desktop into a curved
fade on lock, then reverses the transition after KDE unlocks the session.

**Version 0.2: native effect and KDE greeter implemented.** Verified on KWin /
Plasma / KScreenLocker 6.7.0, Qt 6.11.1, Wayland. The effect has passed isolated
GPU tests with two outputs and mixed scaling. The real greeter successfully
authenticated and exited in testing mode; its UI also passes mocked-backend
tests. The complete session lock/unlock handoff, fingerprint-specific behavior,
suspend/resume, and HDR still need live validation.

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

The build produces the standalone motion preview, the native effect, and the
shell package including its compiled QML shader. To build only the preview
and shell assets, pass `-DHORIZON_BUILD_KWIN=OFF`.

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
authentication backend. Close the window to finish without authenticating.

Explicitly activate for the next normal lock:

```sh
python3 scripts/manage.py activate
```

This loads native code into the running KWin and selects Horizon's shell
package for the greeter. It saves the prior `ShellPackage` and
`horizonlockEnabled` entries before changing them. It does not trigger a lock
or restart Plasma. The existing desktop continues to use its normal resources.

Restore, including from a terminal on another TTY if necessary:

```sh
python3 /home/rtx/dev/horizon-lock/scripts/manage.py restore
```

Restoration changes only the saved entries and unloads the effect when KWin
is reachable. It preserves unrelated settings and detects settings changed
since activation. Without access to KWin, the restored settings take effect
at the next login. Installed files remain available for another trial.

## Motion and authentication

- Lock: up to 950 ms, 94% end scale, blur, dimming, and a curved horizon wipe.
- Unlock: nominally 750 ms, beginning only after KDE's `unlocked` signal.
- KDE's animation speed affects the duration; lock entry is capped at 950 ms.
- A frozen pre-lock desktop image can remain visible during that entry fade
  while KDE is already locking input. Locking is not delayed for animation.
- Desktop images stay in GPU memory and are released at the end of the
  transition, on cancellation, display geometry changes, or a sleep signal.
  Production mode has no image-export function enabled.
- Password validation belongs to KDE. The QML only presents prompts and
  responses, clears its text fields, and exits after authenticated success.
- Quickshell is not needed.

The standalone preview's controls are a motion design tool; their values do
not currently update the native effect's compiled defaults.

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
/usr/lib/qt6/bin/qmllint build/shell/contents/lockscreen/{LockScreen,HorizonGreeter}.qml
QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 \
  /usr/lib/qt6/bin/qmltestrunner -input tests/greeter -o -,txt
python3 -m unittest discover -s tests -p 'test_*.py'
dbus-run-session -- python3 scripts/verify-native.py
```

The native test needs GPU access, Pillow, KWin's virtual backend, qdbus,
kscreen-doctor, and fusermount3. It creates a private D-Bus session, temporary
configuration and runtime directories, and two virtual outputs. It tests
lock/hold/unlock rendering, distinct output snapshots, pixel-identical desktop
restoration, resource release, cancellation, mixed scaling, and real greeter
loading. It never loads an effect into the host KWin or submits a password.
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
