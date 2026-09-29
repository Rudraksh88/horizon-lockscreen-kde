# Plasma 6.7 integration

## Components

- `kwin/`: native OpenGL compositor effect, private KWin 6.7 API.
- `shell/`: separate Plasma/Shell package with KDE's authentication context.
- `shaders/horizon-background.frag`: QML background compiled with Qt ShaderTools.
- `qml/`, `src/`: standalone synthetic-desktop motion preview.
- `scripts/manage.py`: user-local installation, activation, and restoration.

The package's `X-Plasma-FallbackPackage` is `org.kde.plasma.desktop`. The greeter
reads `[Shell] ShellPackage` in `plasmashellrc`; Horizon supplies only the
lockscreen and inherits normal desktop resources. Selecting a shell package
also affects resource selection on a future plasmashell start, so the fallback
must remain installed. This machine's existing custom system lockscreen files
are not edited.

## Lock handoff

`KSldApp::aboutToLock` fires before the locker acquires input and changes its
state. The effect captures the current visible scene once, in sRGB, into one
GPU texture per output. It does not delay input locking. It animates those
frozen images over the real greeter, using separable blur, scale, dimming, and
the horizon mask. During the final portion, the compositor overlay fades out
to expose the matching QML background and its foreground controls.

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
effect listens specifically to `KSldApp::unlocked`, waits until the next paint
for restored desktop visibility, then captures the desktop and reveals it.
It does not retain a password-entry screenshot.

`EffectsHandler::screenLockingChanged(false)` is unsuitable for this gate:
it also occurs for the intermediate `AcquiringLock` state. Only the explicit
unlocked signal starts the reverse transition.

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

The native rendering tests simulate transition timing on an unlocked private
compositor. They do **not** prove the complete lock/authenticate/unlock handoff.
The automated greeter tests mock authentication; automation submitted no real
credentials. The separate user-facing greeter trial completed authentication.

## Remaining live checks

1. Closable real-greeter test window: prompt focus, wrong/correct password,
   keyboard layouts, Caps Lock, on-screen keyboard, fingerprint if available.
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
