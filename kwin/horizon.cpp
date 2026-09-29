// SPDX-License-Identifier: GPL-2.0-or-later
#include "horizon.h"
#include <KScreenLocker/KsldApp>
#include <core/output.h>
#include <core/rendertarget.h>
#include <core/renderviewport.h>
#include <effect/effecthandler.h>
#include <main.h>
#include <opengl/glframebuffer.h>
#include <opengl/glshader.h>
#include <opengl/glshadermanager.h>
#include <opengl/gltexture.h>
#include <scene/itemrenderer.h>
#include <scene/workspacescene.h>
#include <QDBusConnection>
#include <QFile>
#include <QLoggingCategory>
#include <algorithm>
#include <cmath>

Q_LOGGING_CATEGORY(horizonLog, "horizon.lock")

namespace KWin {
static bool sessionUnlocked()
{
    auto *locker = ScreenLocker::KSldApp::self();
    return locker ? locker->lockState() == ScreenLocker::KSldApp::Unlocked
                  : qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") == 1;
}

struct HorizonEffect::Frame {
    RectF geometry;
    qreal scale = 1;
    std::unique_ptr<GLTexture> source;
    std::unique_ptr<GLTexture> horizontal;
    std::unique_ptr<GLTexture> blurred;
    // Framebuffers must be destroyed before their attachments.
    std::unique_ptr<GLFramebuffer> sourceFbo;
    std::unique_ptr<GLFramebuffer> horizontalFbo;
    std::unique_ptr<GLFramebuffer> blurredFbo;
};

static QByteArray resource(const char *path)
{
    QFile file(QString::fromUtf8(path));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

HorizonEffect::HorizonEffect()
{
    m_deadline.setSingleShot(true);
    m_deadline.setTimerType(Qt::PreciseTimer);
    connect(&m_deadline, &QTimer::timeout, this, &HorizonEffect::finish);
    auto *locker = ScreenLocker::KSldApp::self();
    if (locker) {
        connect(locker, &ScreenLocker::KSldApp::aboutToLock, this, &HorizonEffect::beginLock);
        // Do not use screenLockingChanged(false): it also means AcquiringLock.
        connect(locker, &ScreenLocker::KSldApp::unlocked, this, &HorizonEffect::beginUnlock);
    }
    connect(effects, &EffectsHandler::screenRemoved, this, [this] { stop(); });
    connect(effects, &EffectsHandler::screenAdded, this, [this](LogicalOutput *output) {
        stop();
        connect(output, &LogicalOutput::geometryChanged, this, &HorizonEffect::stop);
        connect(output, &LogicalOutput::scaleChanged, this, &HorizonEffect::stop);
    });
    for (auto *output : effects->screens()) {
        connect(output, &LogicalOutput::geometryChanged, this, &HorizonEffect::stop);
        connect(output, &LogicalOutput::scaleChanged, this, &HorizonEffect::stop);
    }
    QDBusConnection::systemBus().connect(QStringLiteral("org.freedesktop.login1"),
        QStringLiteral("/org/freedesktop/login1"), QStringLiteral("org.freedesktop.login1.Manager"),
        QStringLiteral("PrepareForSleep"), this, SLOT(prepareForSleep(bool)));
    QDBusConnection::sessionBus().registerObject(QStringLiteral("/HorizonLock"), this,
        QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllProperties);
    qCInfo(horizonLog) << "Horizon effect loaded; native locker present" << bool(locker);
}

HorizonEffect::~HorizonEffect()
{
    QDBusConnection::sessionBus().unregisterObject(QStringLiteral("/HorizonLock"));
    stop();
    effects->makeOpenGLContextCurrent();
    m_blurShader.reset();
    m_compositeShader.reset();
}

bool HorizonEffect::supported()
{
    return effects->compositingType() == OpenGLCompositing && effects->animationsSupported()
        && (ScreenLocker::KSldApp::self() || qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") == 1);
}

bool HorizonEffect::isActive() const { return (m_phase != Phase::Idle || !m_capturePath.isEmpty()) && !m_capturing; }
bool HorizonEffect::blocksDirectScanout() const { return isActive(); }

QString HorizonEffect::phase() const
{
    switch (m_phase) {
    case Phase::Idle: return QStringLiteral("idle");
    case Phase::Locking: return QStringLiteral("locking");
    case Phase::Holding: return QStringLiteral("preview-hold");
    case Phase::Unlocking: return QStringLiteral("unlocking");
    }
    return {};
}

void HorizonEffect::reportError(const QString &message)
{
    m_lastError = message;
    qCWarning(horizonLog) << message;
}

bool HorizonEffect::loadShaders()
{
    if (m_compositeShader && m_blurShader) return true;
    const auto vertex = resource(":/horizon-native/shaders/quad.vert");
    m_blurShader = ShaderManager::instance()->loadShaderFromCode(vertex, resource(":/horizon-native/shaders/blur.frag"));
    m_compositeShader = ShaderManager::instance()->loadShaderFromCode(vertex, resource(":/horizon-native/shaders/composite.frag"));
    if (!m_blurShader || !m_compositeShader) {
        reportError(QStringLiteral("Cannot compile native shaders"));
        return false;
    }
    return true;
}

std::unique_ptr<HorizonEffect::Frame> HorizonEffect::allocateFrame(LogicalOutput *output)
{
    auto frame = std::make_unique<Frame>();
    frame->geometry = output->geometryF();
    frame->scale = output->scale();
    const QSize size = (frame->geometry.size() * frame->scale).toSize();
    if (size.isEmpty()) return nullptr;
    const QSize half(std::max(1, size.width() / 2), std::max(1, size.height() / 2));
    frame->source = GLTexture::allocate(GL_RGBA8, size);
    frame->horizontal = GLTexture::allocate(GL_RGBA8, half);
    frame->blurred = GLTexture::allocate(GL_RGBA8, half);
    if (!frame->source || !frame->horizontal || !frame->blurred) return nullptr;
    for (auto *texture : {frame->source.get(), frame->horizontal.get(), frame->blurred.get()}) {
        texture->setFilter(GL_LINEAR);
        texture->setWrapMode(GL_CLAMP_TO_EDGE);
    }
    frame->sourceFbo = std::make_unique<GLFramebuffer>(frame->source.get());
    frame->horizontalFbo = std::make_unique<GLFramebuffer>(frame->horizontal.get());
    frame->blurredFbo = std::make_unique<GLFramebuffer>(frame->blurred.get());
    if (!frame->sourceFbo->valid() || !frame->horizontalFbo->valid() || !frame->blurredFbo->valid()) return nullptr;
    return frame;
}

bool HorizonEffect::captureDesktop()
{
    if (!sessionUnlocked()) return false;
    if (!effects->makeOpenGLContextCurrent() || !loadShaders()) return false;
    clearFrames();
    m_capturing = true;
    auto *scene = kwinApp()->scene();
    for (auto *output : effects->screens()) {
        auto frame = allocateFrame(output);
        if (!frame) continue;
        RenderTarget target(frame->sourceFbo.get(), ColorDescription::sRGB);
        RenderViewport viewport(frame->geometry, frame->scale, target, QPoint());
        scene->renderer()->beginFrame(target, viewport);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        scene->renderer()->renderItem(target, viewport, scene->containerItem(),
            Scene::PAINT_WINDOW_TRANSFORMED, Region::infinite(), WindowPaintData{}, {}, {});
        scene->renderer()->endFrame();
        m_frames.emplace(output, std::move(frame));
    }
    m_capturing = false;
    if (m_frames.size() != size_t(effects->screens().size())) {
        clearFrames();
        reportError(QStringLiteral("Could not capture every output"));
        return false;
    }
    return !m_frames.empty();
}

void HorizonEffect::start(Phase phase, int duration)
{
    m_phase = phase;
    m_duration = duration;
    m_clock.restart();
    m_deadline.start(duration);
    effects->addRepaintFull();
    qCInfo(horizonLog) << "Transition" << this->phase() << "outputs" << m_frames.size();
}

void HorizonEffect::beginLock()
{
    stop();
    if (m_sleeping || !supported() || effects->hasActiveFullScreenEffect()) return;
    m_lastError.clear();
    if (captureDesktop()) start(Phase::Locking, std::clamp(int(animationTime(std::chrono::milliseconds(950)).count()), 0, 950));
}

void HorizonEffect::beginUnlock()
{
    if (!sessionUnlocked()) return;
    const bool wasPreview = m_preview;
    stop();
    m_preview = wasPreview;
    if (m_sleeping || !supported() || !effects->makeOpenGLContextCurrent() || !loadShaders()) return;
    // Capture the desktop only in the next paint, after KDE has restored visibility.
    start(Phase::Unlocking, int(animationTime(std::chrono::milliseconds(750)).count()));
}

bool HorizonEffect::preview()
{
    if (qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") != 1
        || !sessionUnlocked()
        || m_phase != Phase::Idle) return false;
    beginLock();
    m_preview = m_phase == Phase::Locking;
    return m_preview;
}

void HorizonEffect::cancelPreview() { if (m_preview) stop(); }

bool HorizonEffect::captureNextFrame(const QString &path)
{
    return captureOutputFrame(path, 0);
}

bool HorizonEffect::captureOutputFrame(const QString &path, int index)
{
    if (qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") != 1 || !sessionUnlocked() || path.isEmpty()
        || index < 0 || index >= effects->screens().size()) return false;
    m_capturePath = path;
    m_captureOutput = effects->screens().at(index)->name();
    effects->addRepaintFull();
    return true;
}

void HorizonEffect::prepareForSleep(bool sleeping)
{
    m_sleeping = sleeping;
    if (sleeping) stop();
}

void HorizonEffect::clearFrames()
{
    if (m_frames.empty()) return;
    effects->makeOpenGLContextCurrent();
    m_frames.clear();
}

void HorizonEffect::stop()
{
    m_deadline.stop();
    m_phase = Phase::Idle;
    m_preview = false;
    clearFrames();
    effects->addRepaintFull();
}

void HorizonEffect::finish()
{
    ++m_completed;
    if (m_preview && m_phase == Phase::Locking) {
        clearFrames();
        start(Phase::Holding, 600);
    } else if (m_preview && m_phase == Phase::Holding) {
        beginUnlock();
    } else {
        stop();
    }
}

float HorizonEffect::progress() const
{
    if (m_phase == Phase::Holding) return 1;
    const float t = std::clamp(float(m_clock.elapsed()) / std::max(1, m_duration), 0.0f, 1.0f);
    const float eased = t < 0.5f ? 4 * t * t * t : 1 - std::pow(-2 * t + 2, 3) / 2;
    return m_phase == Phase::Unlocking ? 1 - eased : eased;
}

void HorizonEffect::prePaintScreen(ScreenPrePaintData &data)
{
    if (isActive()) {
        data.mask |= PAINT_SCREEN_TRANSFORMED;
        data.paint = Region::infinite();
    }
    effects->prePaintScreen(data);
}

void HorizonEffect::blur(Frame &frame, float p)
{
    ShaderBinder binder(m_blurShader.get());
    m_blurShader->setUniform("sampler", 0);
    const float radius = 10.0f * p * frame.scale;
    auto pass = [&](GLTexture *input, GLFramebuffer *target, const QVector2D &direction) {
        GLFramebuffer::pushFramebuffer(target);
        glDisable(GL_BLEND);
        RenderTarget renderTarget(target);
        RenderViewport viewport(RectF(QPointF(), QSizeF(target->size())), 1, renderTarget, QPoint());
        m_blurShader->setUniform("modelViewProjectionMatrix", viewport.projectionMatrix());
        m_blurShader->setUniform("direction", direction);
        glActiveTexture(GL_TEXTURE0);
        input->bind();
        input->render(QSizeF(target->size()));
        input->unbind();
        GLFramebuffer::popFramebuffer();
    };
    pass(frame.source.get(), frame.horizontalFbo.get(), QVector2D(radius / frame.source->width(), 0));
    pass(frame.horizontal.get(), frame.blurredFbo.get(), QVector2D(0, radius / frame.source->height()));
}

void HorizonEffect::paintScreen(const RenderTarget &target, const RenderViewport &viewport, int mask, const Region &region, LogicalOutput *output)
{
    effects->paintScreen(target, viewport, mask, region, output);
    if (!output) return;
    auto saveCapture = [&] {
        if (m_capturePath.isEmpty() || !sessionUnlocked() || output->name() != m_captureOutput) return;
        auto texture = GLTexture::allocate(GL_RGBA8, viewport.deviceSize());
        if (texture) {
            GLFramebuffer fbo(texture.get());
            if (fbo.valid() && fbo.blitFromRenderTarget(target, viewport, output->geometryF().toAlignedRect(), Rect(QPoint(), texture->size()))) {
                texture->toImage().flipped(Qt::Vertical).save(m_capturePath);
            }
        }
        m_capturePath.clear();
    };
    if (m_phase == Phase::Idle || !m_compositeShader) { saveCapture(); return; }
    const float p = progress();
    auto it = m_frames.find(output);
    if (m_phase == Phase::Unlocking && it == m_frames.end()) {
        auto frame = allocateFrame(output);
        if (!frame) { reportError(QStringLiteral("Unlock texture allocation failed")); return; }
        // Direct item rendering converts to sRGB and avoids retaining greeter/password pixels.
        RenderTarget snapshotTarget(frame->sourceFbo.get(), ColorDescription::sRGB);
        RenderViewport snapshotViewport(frame->geometry, frame->scale, snapshotTarget, QPoint());
        auto *renderer = kwinApp()->scene()->renderer();
        GLFramebuffer::pushFramebuffer(frame->sourceFbo.get());
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        renderer->renderItem(snapshotTarget, snapshotViewport, kwinApp()->scene()->containerItem(),
            Scene::PAINT_WINDOW_TRANSFORMED, Region::infinite(), WindowPaintData{}, {}, {});
        GLFramebuffer::popFramebuffer();
        it = m_frames.emplace(output, std::move(frame)).first;
    }
    if (it == m_frames.end() && m_phase != Phase::Holding) return;
    // Hold needs a quad but retains no desktop source. A tiny neutral texture suffices.
    std::unique_ptr<GLTexture> empty;
    GLTexture *source;
    GLTexture *blurred;
    if (it == m_frames.end()) {
        empty = GLTexture::allocate(GL_RGBA8, QSize(1, 1));
        if (!empty) return;
        source = blurred = empty.get();
    } else {
        blur(*it->second, p);
        source = it->second->source.get();
        blurred = it->second->blurred.get();
    }

    ShaderBinder binder(m_compositeShader.get());
    auto matrix = viewport.projectionMatrix();
    // The viewport's projection uses global scaled coordinates, not local pixels.
    const auto device = output->geometryF().scaled(viewport.scale());
    matrix.translate(device.x(), device.y());
    m_compositeShader->setUniform("modelViewProjectionMatrix", matrix);
    m_compositeShader->setUniform("sampler", 0);
    m_compositeShader->setUniform("blurredSampler", 1);
    m_compositeShader->setUniform("progress", p);
    m_compositeShader->setUniform("aspect", float(output->geometryF().width() / output->geometryF().height()));
    const float overlayOpacity = m_phase == Phase::Locking && !m_preview
        ? 1 - std::clamp((p - 0.72f) / 0.28f, 0.0f, 1.0f) : 1;
    m_compositeShader->setUniform("overlayOpacity", overlayOpacity);
    m_compositeShader->setColorspaceUniforms(ColorDescription::sRGB, target.colorDescription(), RenderingIntent::Perceptual);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glActiveTexture(GL_TEXTURE1);
    blurred->bind();
    glActiveTexture(GL_TEXTURE0);
    source->bind();
    source->render(device.size());
    source->unbind();
    glActiveTexture(GL_TEXTURE1);
    blurred->unbind();
    glActiveTexture(GL_TEXTURE0);
    glDisable(GL_BLEND);
    saveCapture();
}

void HorizonEffect::postPaintScreen()
{
    effects->postPaintScreen();
    if (isActive()) effects->addRepaintFull();
}
}

namespace KWin {
KWIN_EFFECT_FACTORY_SUPPORTED(HorizonEffect, "metadata.json", return HorizonEffect::supported();)
}
#include "horizon.moc"
