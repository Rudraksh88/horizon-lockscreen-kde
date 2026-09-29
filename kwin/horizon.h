// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <effect/effect.h>
#include <QElapsedTimer>
#include <QTimer>
#include <map>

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
public:
    HorizonEffect();
    ~HorizonEffect() override;
    static bool supported();
    bool isActive() const override;
    bool blocksDirectScanout() const override;
    int requestedEffectChainPosition() const override { return 0; }
    void prePaintScreen(ScreenPrePaintData &data) override;
    void paintScreen(const RenderTarget &, const RenderViewport &, int, const Region &, LogicalOutput *) override;
    void postPaintScreen() override;
    QString phase() const;
    int snapshotCount() const { return int(m_frames.size()); }
    int completedTransitions() const { return m_completed; }
    QString lastError() const { return m_lastError; }

public Q_SLOTS:
    // This exercises rendering only, and is available only in an explicit test process.
    bool preview();
    void cancelPreview();
    bool captureNextFrame(const QString &path);
    bool captureOutputFrame(const QString &path, int index);

private Q_SLOTS:
    void prepareForSleep(bool sleeping);

private:
    enum class Phase { Idle, Locking, Holding, Unlocking };
    struct Frame;
    bool loadShaders();
    bool captureDesktop();
    std::unique_ptr<Frame> allocateFrame(LogicalOutput *output);
    void beginLock();
    void beginUnlock();
    void start(Phase phase, int duration);
    void finish();
    void clearFrames();
    void stop();
    void blur(Frame &frame, float progress);
    float progress() const;
    void reportError(const QString &message);
    std::map<LogicalOutput *, std::unique_ptr<Frame>> m_frames;
    std::unique_ptr<GLShader> m_blurShader;
    std::unique_ptr<GLShader> m_compositeShader;
    QElapsedTimer m_clock;
    QTimer m_deadline;
    Phase m_phase = Phase::Idle;
    int m_duration = 950;
    int m_completed = 0;
    bool m_preview = false;
    bool m_sleeping = false;
    bool m_capturing = false;
    QString m_lastError;
    QString m_capturePath;
    QString m_captureOutput;
};
}
