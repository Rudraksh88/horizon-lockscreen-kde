# Plasma 6.7 integration

## Components

- `kwin/`: native OpenGL compositor effect, private KWin 6.8 API.
- `shell/`: separate Plasma/Shell package with KDE's authentication context.
- `shaders/horizon-background.frag`: QML background when there is no wallpaper.
- `shaders/glass.frag`, `shaders/glass-text.frag`, `shaders/glass-field.frag`,
  `shaders/glass-shadow.frag`: the greeter's liquid glass panes and clock,
  compiled with Qt ShaderTools.
- `shaders/glass-capsule.frag`, `shaders/vibrant-pill.frag`: the password field
  and the footer buttons' hover, ported from the Surfboard dock's Stacks grid
  (its search field's glass capsule and its vibrant highlight).
- `shaders/vibrant-text.frag`: vibrancy for the user name, the placeholder and
  the field's glyphs, lighter or darker with the wallpaper behind them.
- `qml/`, `src/`: standalone synthetic-desktop motion preview.
- `scripts/manage.py`: user-local installation, activation, and restoration.

The package's `X-Plasma-FallbackPackage` is `org.kde.plasma.desktop`; Horizon
supplies only the lockscreen. The greeter takes its shell package from
`[Shell] ShellPackage` in `plasmashellrc`, or else from `PLASMA_DEFAULT_SHELL`
([`ShellIntegration::defaultShell`](https://github.com/KDE/kscreenlocker/blob/Plasma/6.7/settings/shell_integration.cpp)).
plasmashell reads the same key to choose the desktop shell, whose layout lives
in `plasma-<shell>-appletsrc`, so setting it replaces the desktop's layout at
the next plasmashell start. Instead, the effect adds `PLASMA_DEFAULT_SHELL` to
the greeter's environment with `KSldApp::setGreeterEnvironment`, which KScreenLocker
uses for the greeter process alone. KWin sets that environment from its own in
`WaylandServer::initScreenLocker`, while creating the workspace and before the
compositor loads effects. Unloading the effect restores KWin's environment.
(An `Environment=` drop-in for KWin's systemd unit also reaches the greeter, but
KWin passes its environment on to Xwayland and to applications that global
shortcuts launch, so a plasmashell started from such a terminal would pick up
Horizon's shell.) This machine's existing custom system lockscreen files
are not edited.

## Lock handoff

`KSldApp::aboutToLock` fires before the locker acquires input and changes its
state. The effect captures the current visible scene once, in sRGB, into one
GPU texture per output. It does not delay input locking. It animates those
frozen images over the real greeter, using separable blur, scale, dimming, and
the horizon mask. Behind them it draws the lock screen wallpaper, or the
horizon when it has none. During the final 40%, the compositor overlay
fades out to expose the greeter, which shows the same wallpaper, and its
foreground controls. The fade waits until a lock screen window covers the
output, for at most three seconds more: before then KWin shows nothing behind
the overlay. The greeter's first frame is already complete. KDE's wallpaper
item loads its image asynchronously and fades it in over about a second, so
the shell draws the same image beneath it, loaded synchronously, until then.

The wallpaper's parallax drift settles over the first 1.4 s of a lock, longer
than the overlay lasts, so the greeter finishes it. Both draw the same curve of
time since the lock started: the effect records that time in
`$XDG_RUNTIME_DIR/horizon-lock.conf` before KDE starts the greeter, which reads
it, and so the two wallpapers agree while the overlay fades between them however
long the greeter takes to start. Without a recent record, the greeter settles
the drift from when it appears.

The capture paints each output through a temporary `SceneView`, as KWin's
screen transform effect does when it captures the old screen. That runs the
full effect chain, so window blur and other window effects appear in the
snapshot; the effect excludes itself while capturing, and the view skips the
overlay (cursor and drag icon). Rendering `containerItem` directly, as 0.2 did,
bypassed every effect: blur behind translucent windows vanished when locking
began and returned only when the unlock transition ended. KWin's blur is
inactive while `lockState()` is `Locked`, which is after `aboutToLock` and
before `unlocked`.

**Visibility boundary:** pre-lock desktop content can remain visible for up
to 950 ms while the entry fade runs. Input may already be locked during that
interval. The effect never makes ordinary live windows visible while locked.
The timer releases snapshot objects when the interval ends even if no further
frame is painted; as with any event-loop timer, it cannot run during a stalled
compositor. GPU memory release is not a guarantee of physical memory erasure.

KWin hides ordinary window items while locked. A translucent greeter cannot
animate the real desktop by itself. Quickshell does not remove this compositor
requirement and is not part of this implementation.

## Unlock handoff

QML accepts prompts from KDE's `PamAuthenticators`, forwards responses, and
clears the shared field after submission. Failed interactive authentication
starts a brief UI cooldown before restarting authentication. Noninteractive
success requires the confirmation action used by the stock greeter.

Authenticated success fades the controls for 180 ms, then calls `Qt.quit()`.
Both QML and KDE's C++ quit handler check the authenticated state. The native
effect listens specifically to `KSldApp::unlocked`. It covers the screen with
its background at once, and captures the desktop in a queued call: KDE emits
`unlocked` before `lockStateChanged`, which restores window visibility. It then
reveals the desktop. It does not retain a password-entry screenshot.

KScreenLocker emits `unlocked` only from the greeter process's exit handler,
and the greeter's windows close before the process exits. In between, the
session is still `Locked`, so KWin hides every other window and showed a black
frame or more. The effect therefore keeps a lock screen window that closes
while the session is locked (`EffectWindowDeletedRef`): KWin keeps painting its
last frame, which after the controls' exit fade is the wallpaper alone. The
unlock transition covers it and releases it. A new greeter window, after a
crash, or two seconds without an unlock, also releases it.

`EffectsHandler::screenLockingChanged(false)` is unsuitable for this gate:
it also occurs for the intermediate `AcquiringLock` state. Only the explicit
unlocked signal starts the reverse transition.

## Wallpaper

The greeter receives KDE's wallpaper item as the `wallpaper` context property,
parented behind the shell's root item, and shows it. The glass samples a
half-resolution copy of it, blurred and unblurred. Glass shaders map
`gl_FragCoord` to the window, with the device pixel ratio measured from the
texture coordinate's derivative, so fractional scaling needs no plumbing.

The effect reads the same setting from `kscreenlockerrc`: the Image plugin's
`Image` (a file or a wallpaper package) and `FillMode`. It decodes the image on
a worker thread, no larger than the largest output, and keeps one texture. It
watches `kscreenlockerrc` and output changes, and checks the setting again on
each lock; an image not yet decoded is not shown. Other plugins, other fill
modes than Crop and Stretch, and missing files leave the horizon background.

## Output geometry and interruption

Snapshots belong to individual outputs. KWin's projection matrix expects
global scaled coordinates, while shader coordinates are local to each output.
The shaders account for the OpenGL texture orientation and KWin's output color
conversion. SDR and 1.0/1.5 scaling have been tested; HDR remains unverified.

Resources are released on effect unload, cancellation, output addition/removal,
geometry/scale changes, and logind's `PrepareForSleep`. Sleep entry suppresses
animation when that signal has arrived; locking never waits for a cosmetic
transition. Allocation or shader failure leaves the existing KDE greeter in
control. A native compositor crash is still possible, so activation is explicit.

The native effect skips entry if another full-screen effect is active. It
does not reserve KWin's full-screen effect slot. Hardware DPMS and simultaneous
effect interactions need a live trial.

## Verified on 2026-09-30

- CMake build against KWin 6.7.0 and Qt 6.11.1.
- Preview and greeter QML lint.
- Standalone GPU rendering and interrupted/reversed/reduced-motion transitions.
- Greeter: failed authentication, spurious success, authenticated exit timing,
  confirmation after noninteractive success, shared multi-output field clearing.
- Isolated native KWin: two distinct desktops, matching horizon on both,
  pixel-identical restored desktops, no retained snapshots after transitions,
  cancellation, scale-change cancellation, subsequent mixed-scale transition.
- Real `kscreenlocker_greet --testing` loads the shell in the isolated compositor.
- The user-facing KDE greeter test completed real authentication and reported
  `Unlocked`. Horizon was then explicitly activated; the host KWin reports
  the effect loaded and the shell override is `org.rtx.horizon`.
- Activation rollback tests use real temporary KConfig files and mocked KWin
  calls; they never alter the host compositor.

- Lock and unlock snapshots equal the screen with KWin Blur active behind a
  translucent window (noise disabled). With this machine's effect set, Better
  Blur DX, ShapeCorners, and scripted effects included, five lock/unlock
  previews at 2880x1800, scale 1.5, completed with snapshots identical to the
  screen.
- The held background is the wallpaper, upright and cropped; the greeter's
  background matches it where it draws no controls.

The native rendering tests simulate transition timing on an unlocked private
compositor. They do **not** prove the complete lock/authenticate/unlock handoff.
The automated greeter tests mock authentication; automation submitted no real
credentials. The separate user-facing greeter trial completed authentication.

## Remaining live checks

1. Closable real-greeter test window: prompt focus, wrong/correct password,
   keyboard layouts, Caps Lock, on-screen keyboard, fingerprint if available.
   Closing it without unlocking adds a `pam_faillock` record.
2. Explicit activation, then a normal lock and unlock. Confirm the desktop
   snapshot fades continuously into the greeter and the reverse has no flash.
3. Idle/menu/logind/suspend entry, DPMS recovery, output hotplug, and repeated
   locking. Confirm the normal lock still works when the effect is disabled.
4. Screen-reader behavior, HDR, native resolution/refresh-rate GPU frame time.

## Source references

- [KScreenLocker lock lifecycle](https://github.com/KDE/kscreenlocker/blob/Plasma/6.7/ksldapp.cpp)
- [KDE greeter and authenticated quit gate](https://github.com/KDE/kscreenlocker/blob/Plasma/6.7/greeter/greeterapp.cpp)
- [KWin window visibility](https://github.com/KDE/kwin/blob/Plasma/6.7/src/scene/windowitem.cpp)
- [KWin render viewport](https://github.com/KDE/kwin/blob/Plasma/6.7/src/core/renderviewport.cpp)
- [Plasma shell package fallback](https://github.com/KDE/plasma-workspace/blob/Plasma/6.7/shell/packageplugins/shell/shellpackage.cpp)
- [Qt MultiEffect](https://doc.qt.io/qt-6/qml-qtquick-effects-multieffect.html)
