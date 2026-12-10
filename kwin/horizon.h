// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <effect/effect.h>
#include <effect/effectwindow.h>
#include <QDateTime>
#include <QElapsedTimer>
#include <QFutureWatcher>
#include <QImage>
#include <QThreadPool>
#include <QTimer>
#include <chrono>
#include <map>
#include <vector>

class KDirWatch;

namespace KWin {
class GLTexture;
class GLFramebuffer;
class GLShader;

class HorizonEffect final : public Effect
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.HorizonLock")
    Q_PROPERTY(QString phase READ phase)
    Q_PROPERTY(int snapshotCount READ snapshotCount)
    Q_PROPERTY(int completedTransitions READ completedTransitions)
    Q_PROPERTY(QString lastError READ lastError)
    Q_PROPERTY(bool wallpaperReady READ wallpaperReady)
    Q_PROPERTY(qulonglong libraryInode READ libraryInode)
public:
    HorizonEffect();
    ~HorizonEffect() override;
    static bool supported();
    bool isActive() const override;
    bool blocksDirectScanout() const override;
    int requestedEffectChainPosition() const override { return 0; }
    void prePaintScreen(ScreenPrePaintData &data) override;
    bool paintScreen(const RenderTarget &, const RenderViewport &, int, const Region &, LogicalOutput *) override;
    void postPaintScreen() override;
    bool paintWindow(const RenderTarget &, const RenderViewport &, EffectWindow *, int, const Region &, WindowPaintData &) override;
    QString phase() const;
    int snapshotCount() const { return int(m_frames.size()); }
    int completedTransitions() const { return m_completed; }
    QString lastError() const { return m_lastError; }
    bool wallpaperReady() const;
    qulonglong libraryInode() const;

public Q_SLOTS:
    // This exercises rendering only, and is available only in an explicit test process.
    bool preview();
    // The lock entry alone, as a real lock runs it, fading into what is on screen.
    bool previewEntry();
    void cancelPreview();
    // Holds a preview lock at a fixed progress, from 0 to 1, until it is cancelled.
    bool pinPreview(double progress);
    bool captureNextFrame(const QString &path);
    bool captureOutputFrame(const QString &path, int index);
    bool saveSnapshot(const QString &path, int index);
    // The greeter has drawn its first frame since the wake (LockScreen.qml):
    // the screen it kept black shows the greeter again.
    void wakeShown();
    // Announces the screen turning off (level 1) or waking (level 0) as a
    // real one would, for the greeter's animation.
    bool announceScreenSleep(double level, int duration);

Q_SIGNALS:
    // The screen is about to turn off (level 1) or has woken (level 0) under
    // the lock screen; the greeter fades and shrinks its layers over
    // `duration` ms (LockScreen.qml). It may wake without having gone dark,
    // when the screen went off before the lock or for a suspend.
    void screenSleep(double level, int duration);

private Q_SLOTS:
    void prepareForSleep(bool sleeping);
    void dpmsChanged(std::chrono::milliseconds animationTime);
    void holdClosedGreeter(KWin::EffectWindow *window);
    void releaseGreeter();

private:
    enum class Phase { Idle, Locking, Holding, Unlocking };
    struct Frame;
    // The KDE lock screen wallpaper, used as the transition background.
    struct WallpaperSource {
        QString path;
        bool stretch = false;
        QSize target;
        QDateTime modified;
        qint64 bytes = -1;
        bool operator==(const WallpaperSource &) const = default;
    };
    struct DecodedWallpaper {
        WallpaperSource source;
        QImage image;
    };
    static DecodedWallpaper decodeWallpaper(const WallpaperSource &source);
    bool loadShaders();
    bool captureDesktop();
    void captureUnlock();
    std::unique_ptr<Frame> allocateFrame(LogicalOutput *output);
    void beginLock();
    void beginUnlock();
    void holdKscreen();
    void start(Phase phase, int duration);
    void finish();
    void clearFrames();
    void stop();
    bool buildLevels(Frame &frame);
    float progress() const;
    qint64 fadeStart(LogicalOutput *output) const;
    qint64 fadeLength() const;
    float entryOverlayOpacity(LogicalOutput *output);
    float wallpaperShift() const;
    void reportError(const QString &message);
    WallpaperSource currentWallpaper() const;
    void reloadWallpaper();
    void wallpaperDecoded();
    std::map<LogicalOutput *, std::unique_ptr<Frame>> m_frames;
    // When, in m_clock time, the lock screen greeter first covered each output.
    std::map<LogicalOutput *, qint64> m_greeterShown;
    std::unique_ptr<GLShader> m_blurShader;
    std::unique_ptr<GLShader> m_downsampleShader;
    std::unique_ptr<GLShader> m_compositeShader;
    std::unique_ptr<GLTexture> m_wallpaper;
    // The configured image, and the image the texture was decoded from.
    WallpaperSource m_wallpaperSource;
    WallpaperSource m_textureSource;
    QThreadPool m_decodePool;
    QFutureWatcher<DecodedWallpaper> m_decodeWatcher;
    std::unique_ptr<KDirWatch> m_configWatch;
    QTimer m_wallpaperReload;
    // The greeter's windows, closed while the session is still locked; see
    // holdClosedGreeter().
    std::vector<EffectWindowDeletedRef> m_closedGreeter;
    QTimer m_greeterRelease;
    QElapsedTimer m_clock;
    QTimer m_deadline;
    Phase m_phase = Phase::Idle;
    int m_duration = 950;
    int m_completed = 0;
    bool m_preview = false;
    // A preview's progress while pinned, or negative.
    float m_pinned = -1;
    bool m_sleeping = false;
    bool m_capturing = false;
    QString m_lastError;
    QString m_capturePath;
    QString m_captureOutput;
    // Whether the greeter was told the screen is going dark.
    bool m_screenDark = false;
    // Whether the screen went off by any path, over the lock screen or not.
    bool m_screenOff = false;
    // Whether this unloaded KWin's kscreen effect, for the lock (holdKscreen).
    bool m_kscreenHeld = false;
    // Whether the panel itself went off (TurningOff or Off), not only began to.
    bool m_panelOff = false;
    // Whether a wake keeps the screen black until the greeter's first frame
    // since it (wakeShown), or m_wakeCoverTimeout.
    bool m_wakeCover = false;
    QTimer m_wakeCoverTimeout;
};
}
