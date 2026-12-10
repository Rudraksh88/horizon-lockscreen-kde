// SPDX-License-Identifier: GPL-2.0-or-later
#include "horizon.h"
#include <KConfig>
#include <KConfigGroup>
#include <KDirWatch>
#include <KScreenLocker/KsldApp>
#include <compositor.h>
#include <core/output.h>
#include <core/rendertarget.h>
#include <core/renderviewport.h>
#include <effect/effecthandler.h>
#include <main.h>
#include <opengl/glframebuffer.h>
#include <opengl/glshader.h>
#include <opengl/glshadermanager.h>
#include <opengl/gltexture.h>
#include <scene/item.h>
#include <scene/scene.h>
#include <scene/workspacescene.h>
#include <workspace.h>
#include <QDBusConnection>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QLoggingCategory>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>
#include <QVector4D>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <cmath>
#include <dlfcn.h>
#include <limits>
#include <sys/stat.h>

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
    // The snapshot blurred ever more, each level half the size of the one
    // before; see buildLevels().
    std::vector<std::unique_ptr<GLTexture>> levels;
    // Framebuffers must be destroyed before their attachments.
    std::unique_ptr<GLFramebuffer> sourceFbo;
};

// How many blurred levels a snapshot gets, and the deviation of the first in
// device pixels; each doubles it. It follows from the passes: every halving
// adds a variance of 0.75 of its input texels, each level's blur 2.85 of its
// own, and bicubic reading a third of one.
static constexpr int s_levelCount = 5;
static constexpr float s_firstLevelSigma = 3.7f;

// An offscreen view of one output. Painting it runs KWin's complete effect
// chain, as KWin's own screen transform effect does, so blur and other window
// effects appear in the snapshot. Like the desktop itself, it has no cursor or
// drag icon: those belong to the overlay.
class SnapshotView final : public SceneView
{
public:
    SnapshotView(WorkspaceScene *scene, LogicalOutput *output)
        : SceneView(scene, output, nullptr, nullptr, Compositor::self()->primaryDevice())
        , m_overlay(scene->overlayItem())
    {
    }
    bool shouldRenderItem(Item *item) const override
    {
        for (Item *ancestor = item; ancestor; ancestor = ancestor->parentItem()) {
            if (ancestor == m_overlay) return false;
        }
        return SceneView::shouldRenderItem(item);
    }

private:
    Item *m_overlay;
};

// The file this library was loaded from, as it was when loaded. KWin never
// unloads an effect's code, so after a reinstall it keeps running the old code
// until the session ends; scripts/manage.py compares this with the installed file.
static qulonglong loadedInode()
{
    Dl_info info;
    struct stat file;
    if (dladdr(reinterpret_cast<void *>(&loadedInode), &info) && info.dli_fname && stat(info.dli_fname, &file) == 0) {
        return file.st_ino;
    }
    return 0;
}
static const qulonglong s_libraryInode = loadedInode();

static QByteArray resource(const char *path)
{
    QFile file(QString::fromUtf8(path));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// Selects Horizon's shell package for the lock screen alone. KWin starts the
// greeter, and only the greeter, with this environment, and the greeter uses
// PLASMA_DEFAULT_SHELL when plasmashellrc names no shell package. plasmashell
// reads plasmashellrc too, so setting ShellPackage there would switch the
// desktop shell and its layout as well.
static void selectGreeterShell(bool horizon)
{
    QProcessEnvironment environment = kwinApp()->processStartupEnvironment();
    if (horizon && !QStandardPaths::locate(QStandardPaths::GenericDataLocation, QStringLiteral("plasma/shells/org.rtx.horizon/metadata.json")).isEmpty()) {
        environment.insert(QStringLiteral("PLASMA_DEFAULT_SHELL"), QStringLiteral("org.rtx.horizon"));
    }
    ScreenLocker::KSldApp::self()->setGreeterEnvironment(environment);
}

// Whether the lock screen greeter covers an output, and so can take over from
// the overlay: until it does, KWin shows nothing behind the overlay.
static bool greeterCovers(LogicalOutput *output)
{
    const auto windows = effects->stackingOrder();
    return std::any_of(windows.cbegin(), windows.cend(), [output](EffectWindow *window) {
        return window->isLockScreen() && window->isVisible() && !window->isDeleted()
            && window->frameGeometry().intersects(output->geometryF());
    });
}

// A greeter that is slow to appear keeps the overlay this much longer.
static constexpr qint64 s_greeterWait = 3000;

// The longest a closed greeter's last frame stays on screen while the session
// is still locked. Its process exits moments after its windows close, and
// KScreenLocker restarts a greeter that crashed at once.
static constexpr int s_greeterHold = 2000;

// Parallax, in screen heights: the lock screen drifts up into place behind the
// wipe, settling over the first 1.4 s of a lock with a cubic ease-out, just
// after the greeter's clock rises into place. The greeter draws the same curve
// from the lock's start time, which this effect records (HorizonGreeter.qml,
// wallpaperDrift), so the two wallpapers agree while the overlay fades between
// them and the greeter finishes the settle.
static constexpr float s_driftStart = 0.04f;
static constexpr float s_driftSettle = 1400; // ms

// As the screen turns off over the lock screen, the greeter fades and shrinks
// its layers to black in the time KWin gives the screen before it turns off
// (kwinrc [Effect-Kscreen] Duration, 250 ms by default); waking, it returns
// over s_wakeDuration, or longer if the greeter takes longer. KWin's own fade
// is held meanwhile (holdKscreen).
static constexpr int s_wakeDuration = 700; // ms

static QString transitionRecordPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + QStringLiteral("/horizon-lock.conf");
}

static QString lockConfigPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/kscreenlockerrc");
}

// Plasma chooses dark package images for dark color schemes, unless the
// configured URL asks for one variant explicitly.
static bool prefersDarkImages(const QString &fragment)
{
    if (fragment == QLatin1String("dark")) return true;
    if (fragment == QLatin1String("light")) return false;
    const KConfig globals(QStringLiteral("kdeglobals"));
    const QStringList rgb = globals.group(QStringLiteral("Colors:Window")).readEntry("BackgroundNormal", QString()).split(QLatin1Char(','));
    return rgb.size() >= 3 && qGray(rgb[0].toInt(), rgb[1].toInt(), rgb[2].toInt()) < 192;
}

// The image Plasma's image wallpaper would pick from a package for this size.
static QString packageImage(const QDir &package, const QSize &target, bool dark)
{
    QDir images(package.filePath(QStringLiteral("contents/images")));
    if (dark && package.exists(QStringLiteral("contents/images_dark"))) {
        images.setPath(package.filePath(QStringLiteral("contents/images_dark")));
    }
    static const QRegularExpression dimensions(QStringLiteral("^(\\d+)x(\\d+)$"));
    const float desiredAspect = target.height() > 0 ? float(target.width()) / target.height() : 16.0f / 9.0f;
    QString best;
    float bestDistance = std::numeric_limits<float>::max();
    for (const QFileInfo &file : images.entryInfoList(QDir::Files)) {
        const auto match = dimensions.match(file.completeBaseName());
        const QSize size = match.hasMatch() ? QSize(match.captured(1).toInt(), match.captured(2).toInt()) : QSize();
        if (size.isEmpty()) continue;
        // The same weighting as Plasma's package finder, which penalizes upscaling.
        float delta = size.width() - target.width();
        delta = delta >= 0 ? delta : -delta * 2;
        const float distance = std::abs(float(size.width()) / size.height() - desiredAspect) * 25000 + delta;
        if (distance < bestDistance) {
            bestDistance = distance;
            best = file.absoluteFilePath();
        }
    }
    return best;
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
        // Queued, outside the locker's own signal: unloading deletes an effect.
        connect(locker, &ScreenLocker::KSldApp::lockStateChanged, this, &HorizonEffect::holdKscreen, Qt::QueuedConnection);
        m_greeterRelease.setSingleShot(true);
        m_greeterRelease.setInterval(s_greeterHold);
        connect(&m_greeterRelease, &QTimer::timeout, this, &HorizonEffect::releaseGreeter);
        connect(effects, &EffectsHandler::windowClosed, this, &HorizonEffect::holdClosedGreeter);
        connect(effects, &EffectsHandler::windowAdded, this, [this](EffectWindow *window) {
            // A restarted greeter takes over from the old one's last frame.
            if (window->isLockScreen()) releaseGreeter();
        });
        // KWin set the greeter's environment before loading effects.
        selectGreeterShell(true);
    }
    // Decode one wallpaper at a time, and coalesce bursts of configuration writes.
    m_decodePool.setMaxThreadCount(1);
    m_wallpaperReload.setSingleShot(true);
    m_wallpaperReload.setInterval(250);
    connect(&m_wallpaperReload, &QTimer::timeout, this, &HorizonEffect::reloadWallpaper);
    connect(&m_decodeWatcher, &QFutureWatcher<DecodedWallpaper>::finished, this, &HorizonEffect::wallpaperDecoded);
    m_configWatch = std::make_unique<KDirWatch>();
    m_configWatch->addFile(lockConfigPath());
    connect(m_configWatch.get(), &KDirWatch::dirty, &m_wallpaperReload, qOverload<>(&QTimer::start));
    connect(m_configWatch.get(), &KDirWatch::created, &m_wallpaperReload, qOverload<>(&QTimer::start));
    connect(m_configWatch.get(), &KDirWatch::deleted, &m_wallpaperReload, qOverload<>(&QTimer::start));

    auto watchOutput = [this](LogicalOutput *output) {
        connect(output, &LogicalOutput::geometryChanged, this, &HorizonEffect::stop);
        connect(output, &LogicalOutput::scaleChanged, this, &HorizonEffect::stop);
        // The decoded wallpaper covers the largest output.
        connect(output, &LogicalOutput::geometryChanged, &m_wallpaperReload, qOverload<>(&QTimer::start));
        connect(output, &LogicalOutput::scaleChanged, &m_wallpaperReload, qOverload<>(&QTimer::start));
    };
    connect(effects, &EffectsHandler::screenRemoved, this, [this] {
        stop();
        m_wallpaperReload.start();
    });
    connect(effects, &EffectsHandler::screenAdded, this, [this, watchOutput](LogicalOutput *output) {
        stop();
        watchOutput(output);
        m_wallpaperReload.start();
    });
    for (auto *output : effects->screens()) {
        watchOutput(output);
    }
    m_wallpaperReload.start();
    connect(workspace(), &Workspace::dpmsStateChanged, this, &HorizonEffect::dpmsChanged);
    m_wakeCoverTimeout.setSingleShot(true);
    m_wakeCoverTimeout.setInterval(1500);
    connect(&m_wakeCoverTimeout, &QTimer::timeout, this, &HorizonEffect::wakeShown);
    // A session already locked, once KWin has loaded every effect.
    QTimer::singleShot(0, this, &HorizonEffect::holdKscreen);
    QDBusConnection::systemBus().connect(QStringLiteral("org.freedesktop.login1"),
        QStringLiteral("/org/freedesktop/login1"), QStringLiteral("org.freedesktop.login1.Manager"),
        QStringLiteral("PrepareForSleep"), this, SLOT(prepareForSleep(bool)));
    QDBusConnection::sessionBus().registerObject(QStringLiteral("/HorizonLock"), this,
        QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllProperties | QDBusConnection::ExportAllSignals);
    qCInfo(horizonLog) << "Horizon effect loaded; native locker present" << bool(locker);
}

HorizonEffect::~HorizonEffect()
{
    selectGreeterShell(false);
    QDBusConnection::sessionBus().unregisterObject(QStringLiteral("/HorizonLock"));
    // No decoder code may run after the plugin is gone.
    m_decodePool.clear();
    m_decodePool.waitForDone();
    stop();
    effects->makeOpenGLContextCurrent();
    m_wallpaper.reset();
    m_blurShader.reset();
    m_downsampleShader.reset();
    m_compositeShader.reset();
}

bool HorizonEffect::supported()
{
    return effects->compositingType() == OpenGLCompositing && effects->animationsSupported()
        && (ScreenLocker::KSldApp::self() || qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") == 1);
}

bool HorizonEffect::isActive() const
{
    return ((m_phase != Phase::Idle || !m_capturePath.isEmpty()) && !m_capturing) || m_wakeCover;
}
bool HorizonEffect::blocksDirectScanout() const { return isActive(); }
bool HorizonEffect::wallpaperReady() const { return m_wallpaper && m_textureSource == m_wallpaperSource; }
qulonglong HorizonEffect::libraryInode() const { return s_libraryInode; }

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

HorizonEffect::WallpaperSource HorizonEffect::currentWallpaper() const
{
    WallpaperSource source;
    for (auto *output : effects->screens()) {
        source.target = source.target.expandedTo((output->geometryF().size() * output->scale()).toSize());
    }
    // The greeter shows KDE's lock screen wallpaper. Only still images can be
    // matched here; other wallpaper plugins keep the horizon background.
    const KConfig config(QStringLiteral("kscreenlockerrc"));
    const KConfigGroup greeter = config.group(QStringLiteral("Greeter"));
    const QString plugin = greeter.readEntry("WallpaperPlugin", QStringLiteral("org.kde.image"));
    if (plugin != QLatin1String("org.kde.image")) return source;
    const KConfigGroup general = greeter.group(QStringLiteral("Wallpaper")).group(plugin).group(QStringLiteral("General"));
    const QString image = general.readEntry("Image", QString());
    if (image.isEmpty()) return source;
    const QUrl url = image.startsWith(QLatin1Char('/')) ? QUrl::fromLocalFile(image) : QUrl(image);
    if (!url.isLocalFile()) return source;
    QString path = url.toLocalFile();
    if (QFileInfo(path).isDir()) {
        path = packageImage(QDir(path), source.target, prefersDarkImages(url.fragment()));
    }
    const QFileInfo file(path);
    if (path.isEmpty() || !file.isFile() || !file.isReadable()) return source;
    source.path = file.absoluteFilePath();
    source.stretch = general.readEntry("FillMode", 2) == 0;
    source.modified = file.lastModified();
    source.bytes = file.size();
    return source;
}

HorizonEffect::DecodedWallpaper HorizonEffect::decodeWallpaper(const WallpaperSource &source)
{
    // Runs on the decoder thread. Keep no more pixels than the largest output shows.
    const QSize target = source.target.isEmpty() ? QSize(3840, 2160) : source.target;
    auto coverScale = [&target](const QSize &size) {
        return std::max(double(target.width()) / size.width(), double(target.height()) / size.height());
    };
    QImageReader reader(source.path);
    reader.setAutoTransform(true);
    const QSize stored = reader.size();
    if (stored.isValid() && !stored.isEmpty() && reader.transformation() == QImageIOHandler::TransformationNone) {
        if (const double scale = coverScale(stored); scale < 1) {
            reader.setScaledSize((QSizeF(stored) * scale).toSize().expandedTo(QSize(1, 1)));
        }
    }
    QImage image = reader.read();
    if (image.isNull()) return {source, {}};
    if (const double scale = coverScale(image.size()); scale < 1) {
        image = image.scaled((QSizeF(image.size()) * scale).toSize().expandedTo(QSize(1, 1)), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    }
    return {source, image.convertToFormat(QImage::Format_RGBA8888_Premultiplied)};
}

void HorizonEffect::reloadWallpaper()
{
    const WallpaperSource source = currentWallpaper();
    if (source == m_wallpaperSource && (wallpaperReady() || m_decodeWatcher.isRunning())) return;
    m_wallpaperSource = source;
    if (source.path.isEmpty()) {
        if (m_wallpaper && effects->makeOpenGLContextCurrent()) {
            m_wallpaper.reset();
            m_textureSource = {};
        }
        return;
    }
    m_decodeWatcher.setFuture(QtConcurrent::run(&m_decodePool, &HorizonEffect::decodeWallpaper, source));
}

void HorizonEffect::wallpaperDecoded()
{
    const DecodedWallpaper decoded = m_decodeWatcher.result();
    // A newer configuration superseded this image.
    if (!(decoded.source == m_wallpaperSource)) return;
    if (decoded.image.isNull()) {
        qCWarning(horizonLog) << "Cannot read the lock screen wallpaper" << decoded.source.path;
        return;
    }
    if (!effects->makeOpenGLContextCurrent()) return;
    auto texture = GLTexture::upload(decoded.image);
    if (!texture) {
        qCWarning(horizonLog) << "Cannot upload the lock screen wallpaper";
        return;
    }
    texture->setFilter(GL_LINEAR);
    texture->setWrapMode(GL_CLAMP_TO_EDGE);
    m_wallpaper = std::move(texture);
    m_textureSource = decoded.source;
    qCInfo(horizonLog) << "Lock screen wallpaper ready" << decoded.image.size();
}

bool HorizonEffect::loadShaders()
{
    if (m_compositeShader && m_blurShader && m_downsampleShader) return true;
    const auto vertex = resource(":/horizon-native/shaders/quad.vert");
    m_blurShader = ShaderManager::instance()->loadShaderFromCode(vertex, resource(":/horizon-native/shaders/blur.frag"));
    m_downsampleShader = ShaderManager::instance()->loadShaderFromCode(vertex, resource(":/horizon-native/shaders/downsample.frag"));
    m_compositeShader = ShaderManager::instance()->loadShaderFromCode(vertex, resource(":/horizon-native/shaders/composite.frag"));
    if (!m_blurShader || !m_downsampleShader || !m_compositeShader) {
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
    frame->source = GLTexture::allocate(GL_RGBA8, size);
    if (!frame->source) return nullptr;
    frame->source->setFilter(GL_LINEAR);
    frame->source->setWrapMode(GL_CLAMP_TO_EDGE);
    frame->sourceFbo = std::make_unique<GLFramebuffer>(frame->source.get());
    if (!frame->sourceFbo->valid()) return nullptr;
    return frame;
}

bool HorizonEffect::captureDesktop()
{
    if (!sessionUnlocked()) return false;
    if (!effects->makeOpenGLContextCurrent() || !loadShaders()) return false;
    clearFrames();
    // While capturing, this effect is inactive and so absent from the effect chain.
    m_capturing = true;
    for (auto *output : effects->screens()) {
        auto frame = allocateFrame(output);
        if (!frame) continue;
        RenderTarget target(frame->sourceFbo.get(), ColorDescription::sRGB);
        SnapshotView view(effects->scene(), output);
        view.setViewport(frame->geometry);
        view.setScale(frame->scale);
        view.prePaint();
        view.paint(target, QPoint(), Region(Rect(QPoint(), frame->source->size())));
        view.postPaint();
        if (!buildLevels(*frame)) continue;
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
    if (phase == Phase::Locking) {
        // For the greeter, which settles the wallpaper's drift in step.
        QSettings record(transitionRecordPath(), QSettings::IniFormat);
        record.setValue(QStringLiteral("Transition/started"), QDateTime::currentMSecsSinceEpoch());
    }
    m_deadline.start(duration);
    effects->addRepaintFull();
    qCInfo(horizonLog) << "Transition" << this->phase() << "outputs" << m_frames.size();
}

void HorizonEffect::beginLock()
{
    stop();
    if (m_sleeping || !supported() || effects->hasActiveFullScreenEffect()) return;
    m_lastError.clear();
    // Catch a missed configuration change. A stale image is not shown meanwhile.
    if (!(currentWallpaper() == m_wallpaperSource)) reloadWallpaper();
    if (captureDesktop()) start(Phase::Locking, std::clamp(int(animationTime(std::chrono::milliseconds(950)).count()), 0, 950));
}

void HorizonEffect::beginUnlock()
{
    if (!sessionUnlocked()) return;
    const bool wasPreview = m_preview;
    stop();
    m_preview = wasPreview;
    if (m_sleeping || !supported() || !effects->makeOpenGLContextCurrent() || !loadShaders()) return;
    // The overlay covers the screen at once. KDE emits unlocked before it makes
    // windows visible again, so capture the desktop after control returns to
    // the event loop.
    start(Phase::Unlocking, int(animationTime(std::chrono::milliseconds(750)).count()));
    QMetaObject::invokeMethod(this, &HorizonEffect::captureUnlock, Qt::QueuedConnection);
}

void HorizonEffect::captureUnlock()
{
    if (m_phase != Phase::Unlocking || !m_frames.empty()) return;
    if (!captureDesktop()) stop();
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

bool HorizonEffect::previewEntry()
{
    if (qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") != 1
        || !sessionUnlocked()
        || m_phase != Phase::Idle) return false;
    beginLock();
    return m_phase == Phase::Locking;
}

void HorizonEffect::cancelPreview() { if (m_preview) stop(); }

bool HorizonEffect::pinPreview(double progress)
{
    if (qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") != 1 || !m_preview || m_phase != Phase::Locking) return false;
    m_pinned = std::clamp(float(progress), 0.0f, 1.0f);
    m_deadline.stop();
    effects->addRepaintFull();
    return true;
}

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

bool HorizonEffect::saveSnapshot(const QString &path, int index)
{
    if (qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") != 1 || path.isEmpty()
        || index < 0 || index >= effects->screens().size()) return false;
    const auto it = m_frames.find(effects->screens().at(index));
    if (it == m_frames.end() || !effects->makeOpenGLContextCurrent()) return false;
    return it->second->source->toImage().flipped(Qt::Vertical).save(path);
}

bool HorizonEffect::announceScreenSleep(double level, int duration)
{
    if (qEnvironmentVariableIntValue("HORIZON_LOCK_TEST_MODE") != 1) return false;
    Q_EMIT screenSleep(std::clamp(level, 0.0, 1.0), std::max(0, duration));
    return true;
}

// KWin asks for the screen off in three steps: AboutToTurnOff, for its
// animation time; TurningOff, the outputs going dark; Off. Any input, or a
// request, brings it back On. The greeter animates its own layers; this only
// tells it when, and for how long.
void HorizonEffect::dpmsChanged(std::chrono::milliseconds animationTime)
{
    switch (workspace()->dpmsState()) {
    case Workspace::DpmsState::AboutToTurnOff:
        m_screenOff = true;
        // Over the lock screen alone, and not during its own transitions.
        if (sessionUnlocked() || m_phase != Phase::Idle) return;
        m_screenDark = true;
        Q_EMIT screenSleep(1, int(animationTime.count()));
        break;
    case Workspace::DpmsState::On: {
        // The screen may have gone off without the greeter going dark: idle
        // turned it off before the lock, or a suspend asked for it while the
        // session was unlocked and locked it on the way down. Locked now, it
        // wakes the greeter all the same, which then starts from dark, as
        // KWin's own fade in does; else only that plain fade would show.
        const bool wake = m_screenDark || (m_screenOff && !sessionUnlocked() && m_phase == Phase::Idle);
        // The panel shows whatever the greeter last drew until its first
        // frame since the wake, a moment after the backlight is up: the lock
        // screen at rest when it was locked with the screen already off. So
        // the screen stays black until then (wakeShown). Not after only
        // beginning to turn off: the greeter is still drawing then, and a
        // black blink would cut its turn back.
        if (wake && m_panelOff) {
            m_wakeCover = true;
            m_wakeCoverTimeout.start();
            effects->addRepaintFull();
        }
        m_screenDark = false;
        m_screenOff = false;
        m_panelOff = false;
        if (wake) Q_EMIT screenSleep(0, s_wakeDuration);
        break;
    }
    case Workspace::DpmsState::TurningOff:
    case Workspace::DpmsState::Off:
        m_screenOff = true;
        m_panelOff = true;
        break;
    }
    // A hold put off while KWin faded the screen out; after kscreen has
    // seen this change too.
    QTimer::singleShot(0, this, &HorizonEffect::holdKscreen);
}

// KWin's kscreen effect fades every window to black as the screen turns off
// and back as it wakes, the greeter's too, over the greeter's own fade: the
// two multiply into a fade that starts late and runs slow, and waking, it
// starts from black again even when the greeter is turning back partway. So
// while the session is locked, when the greeter fades itself, it is
// unloaded, and loaded again at the unlock; never while it is fading the
// screen out, which would flash the screen back before it turns off. If this
// effect is itself unloaded while locked, kscreen stays unloaded until KWin
// restarts: loading an effect while KWin unloads every effect is not safe.
void HorizonEffect::holdKscreen()
{
    static const QString kscreen = QStringLiteral("kscreen");
    const bool hold = !sessionUnlocked();
    if (hold == m_kscreenHeld || workspace()->dpmsState() == Workspace::DpmsState::AboutToTurnOff) return;
    if (hold) {
        if (!effects->isEffectLoaded(kscreen)) return;
        effects->unloadEffect(kscreen);
        m_kscreenHeld = true;
        qCInfo(horizonLog) << "Holding KWin's kscreen effect while locked";
    } else {
        m_kscreenHeld = false;
        if (!effects->isEffectLoaded(kscreen)) effects->loadEffect(kscreen);
        qCInfo(horizonLog) << "Restored KWin's kscreen effect";
    }
}

void HorizonEffect::prepareForSleep(bool sleeping)
{
    m_sleeping = sleeping;
    if (sleeping) stop();
}

// KScreenLocker reports the unlock only when the greeter process has exited,
// and the greeter closes its windows before it exits. In between, KWin still
// hides every window but the lock screen's, so it would show a black frame or
// more. Keeping the closed greeter on screen bridges the gap: the unlock
// transition covers it at once, and releases it.
void HorizonEffect::holdClosedGreeter(EffectWindow *window)
{
    if (!window->isLockScreen() || sessionUnlocked()) return;
    m_closedGreeter.emplace_back(window);
    m_greeterRelease.start();
}

void HorizonEffect::releaseGreeter()
{
    m_greeterRelease.stop();
    m_closedGreeter.clear();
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
    m_pinned = -1;
    m_greeterShown.clear();
    releaseGreeter();
    clearFrames();
    effects->addRepaintFull();
}

void HorizonEffect::finish()
{
    if (m_phase == Phase::Locking && !m_preview) {
        // Finish once the greeter has taken over every output.
        qint64 end = 0;
        for (const auto &[output, frame] : m_frames) {
            end = std::max(end, fadeStart(output) + fadeLength());
        }
        if (const qint64 now = m_clock.elapsed(); now < end) {
            m_deadline.start(int(std::min<qint64>(end - now, 50)) + 1);
            return;
        }
    }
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
    if (m_pinned >= 0 && m_phase == Phase::Locking) return m_pinned;
    const float t = std::clamp(float(m_clock.elapsed()) / std::max(1, m_duration), 0.0f, 1.0f);
    const float eased = t < 0.5f ? 4 * t * t * t : 1 - std::pow(-2 * t + 2, 3) / 2;
    return m_phase == Phase::Unlocking ? 1 - eased : eased;
}

// The overlay fades into the greeter over the last 40% of the lock transition,
// the part in which the wipe's progress rises from 0.72 to 1.
qint64 HorizonEffect::fadeLength() const { return std::max<qint64>(1, m_duration * 0.412); }

qint64 HorizonEffect::fadeStart(LogicalOutput *output) const
{
    const auto shown = m_greeterShown.find(output);
    if (shown == m_greeterShown.end()) return m_duration + s_greeterWait;
    return std::max<qint64>(shown->second, m_duration - fadeLength());
}

float HorizonEffect::entryOverlayOpacity(LogicalOutput *output)
{
    const qint64 now = m_clock.elapsed();
    if (!m_greeterShown.contains(output) && greeterCovers(output)) {
        m_greeterShown.emplace(output, now);
    }
    const float t = std::clamp(float(now - fadeStart(output)) / fadeLength(), 0.0f, 1.0f);
    return 1 - t * t * (3 - 2 * t);
}

float HorizonEffect::wallpaperShift() const
{
    if (m_phase == Phase::Unlocking) {
        // On up and out of view as the desktop rises.
        const float sweep = 1 - progress();
        return -s_driftStart * sweep * sweep;
    }
    if (m_phase != Phase::Locking) return 0;
    const float rest = 1 - std::clamp(m_clock.elapsed() / s_driftSettle, 0.0f, 1.0f);
    return s_driftStart * rest * rest * rest;
}

void HorizonEffect::prePaintScreen(ScreenPrePaintData &data)
{
    if (isActive()) {
        data.mask |= PAINT_SCREEN_TRANSFORMED;
        data.paint = Region::infinite();
    }
    effects->prePaintScreen(data);
}

// A texture to render into, in half floats where the driver allows, so that
// the widest blurs do not band.
static std::unique_ptr<GLTexture> allocateTarget(const QSize &size)
{
    for (const GLenum format : {GL_RGBA16F, GL_RGBA8}) {
        auto texture = GLTexture::allocate(format, size);
        if (!texture) continue;
        texture->setFilter(GL_LINEAR);
        texture->setWrapMode(GL_CLAMP_TO_EDGE);
        if (GLFramebuffer(texture.get()).valid()) return texture;
    }
    return nullptr;
}

// The snapshot does not change during a transition, so its blurs are made
// once: each level halves the one before with a tent filter and blurs that
// with a small Gaussian, in two passes. Every tap lies within a few texels of
// the next, so even the widest blur is smooth, and each frame only blends the
// two levels around the blur it wants.
bool HorizonEffect::buildLevels(Frame &frame)
{
    auto pass = [](GLShader *shader, GLTexture *input, GLTexture *output, const char *name, const QVector2D &value) {
        GLFramebuffer target(output);
        if (!target.valid()) return false;
        ShaderBinder binder(shader);
        GLFramebuffer::pushFramebuffer(&target);
        glDisable(GL_BLEND);
        RenderTarget renderTarget(&target);
        RenderViewport viewport(RectF(QPointF(), QSizeF(output->size())), 1, renderTarget, QPoint());
        shader->setUniform("modelViewProjectionMatrix", viewport.projectionMatrix());
        shader->setUniform("sampler", 0);
        shader->setUniform(name, value);
        glActiveTexture(GL_TEXTURE0);
        input->bind();
        input->render(QSizeF(output->size()));
        input->unbind();
        GLFramebuffer::popFramebuffer();
        return true;
    };
    frame.levels.clear();
    std::unique_ptr<GLTexture> halved;
    GLTexture *input = frame.source.get();
    for (int level = 1; level <= s_levelCount; ++level) {
        const QSize size(std::max(1, input->width() / 2), std::max(1, input->height() / 2));
        auto next = allocateTarget(size);
        auto across = allocateTarget(size);
        auto blurred = allocateTarget(size);
        if (!next || !across || !blurred
            || !pass(m_downsampleShader.get(), input, next.get(), "texel", QVector2D(1.0f / input->width(), 1.0f / input->height()))
            || !pass(m_blurShader.get(), next.get(), across.get(), "direction", QVector2D(1.0f / size.width(), 0))
            || !pass(m_blurShader.get(), across.get(), blurred.get(), "direction", QVector2D(0, 1.0f / size.height()))) {
            frame.levels.clear();
            return false;
        }
        frame.levels.push_back(std::move(blurred));
        halved = std::move(next);
        input = halved.get();
    }
    return true;
}

bool HorizonEffect::paintScreen(const RenderTarget &target, const RenderViewport &viewport, int mask, const Region &region, LogicalOutput *output)
{
    if (!effects->paintScreen(target, viewport, mask, region, output)) return false;
    if (!output) return true;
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
    if (m_phase == Phase::Idle || !m_compositeShader) { saveCapture(); return true; }
    auto it = m_frames.find(output);
    if (it == m_frames.end() && m_phase == Phase::Locking) return true;
    // Hold, and unlock until its capture arrives, show only the background. A
    // tiny texture fills the unused desktop samplers.
    const float p = it == m_frames.end() ? 1.0f : progress();
    std::unique_ptr<GLTexture> empty;
    GLTexture *source;
    // The receding desktop's blur grows with the progress, to a deviation of
    // 24 logical pixels. It blends the two levels around it, or the sharp
    // snapshot and the first level.
    GLTexture *lower;
    GLTexture *upper;
    float blurMix = 0;
    bool lowerSharp = false;
    if (it == m_frames.end()) {
        empty = GLTexture::allocate(GL_RGBA8, QSize(1, 1));
        if (!empty) return true;
        source = lower = upper = empty.get();
    } else {
        const Frame &frame = *it->second;
        source = frame.source.get();
        const float sigma = 24.0f * float(frame.scale) * p;
        if (sigma < s_firstLevelSigma) {
            lowerSharp = true;
            lower = upper = frame.levels.front().get();
            blurMix = sigma / s_firstLevelSigma;
        } else {
            const float position = std::min(std::log2(sigma / s_firstLevelSigma), float(s_levelCount - 1));
            const int index = std::min(int(position), s_levelCount - 2);
            lower = frame.levels[index].get();
            upper = frame.levels[index + 1].get();
            blurMix = position - index;
        }
    }

    // Crop the wallpaper to this output as Plasma's image wallpaper does.
    const bool wallpaper = wallpaperReady();
    const RectF geometry = output->geometryF();
    QVector4D wallpaperRect(0, 0, 1, 1);
    if (wallpaper && !m_textureSource.stretch) {
        const float outputAspect = geometry.width() / geometry.height();
        const float imageAspect = float(m_wallpaper->size().width()) / m_wallpaper->size().height();
        if (imageAspect > outputAspect) {
            const float width = outputAspect / imageAspect;
            wallpaperRect = QVector4D((1 - width) / 2, 0, width, 1);
        } else {
            const float height = imageAspect / outputAspect;
            wallpaperRect = QVector4D(0, (1 - height) / 2, 1, height);
        }
    }

    ShaderBinder binder(m_compositeShader.get());
    auto matrix = viewport.projectionMatrix();
    // The viewport's projection uses global scaled coordinates, not local pixels.
    const auto device = geometry.scaled(viewport.scale());
    matrix.translate(device.x(), device.y());
    m_compositeShader->setUniform("modelViewProjectionMatrix", matrix);
    m_compositeShader->setUniform("sampler", 0);
    m_compositeShader->setUniform("lowerSampler", 1);
    m_compositeShader->setUniform("upperSampler", 2);
    m_compositeShader->setUniform("lowerSharp", lowerSharp ? 1.0f : 0.0f);
    m_compositeShader->setUniform("blurMix", blurMix);
    m_compositeShader->setUniform("wallpaperSampler", 3);
    m_compositeShader->setUniform("wallpaperEnabled", wallpaper ? 1.0f : 0.0f);
    m_compositeShader->setUniform("wallpaperRect", wallpaperRect);
    m_compositeShader->setUniform("progress", p);
    m_compositeShader->setUniform("unlocking", m_phase == Phase::Unlocking ? 1.0f : 0.0f);
    m_compositeShader->setUniform("aspect", float(geometry.width() / geometry.height()));
    const float overlayOpacity = m_phase == Phase::Locking && !m_preview ? entryOverlayOpacity(output) : 1;
    m_compositeShader->setUniform("wallpaperShift", wallpaperShift());
    m_compositeShader->setUniform("overlayOpacity", overlayOpacity);
    m_compositeShader->setColorspaceUniforms(ColorDescription::sRGB, target.colorDescription(), RenderingIntent::Perceptual);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    if (wallpaper) {
        glActiveTexture(GL_TEXTURE3);
        m_wallpaper->bind();
    }
    glActiveTexture(GL_TEXTURE2);
    upper->bind();
    glActiveTexture(GL_TEXTURE1);
    lower->bind();
    glActiveTexture(GL_TEXTURE0);
    source->bind();
    source->render(device.size());
    source->unbind();
    glActiveTexture(GL_TEXTURE1);
    lower->unbind();
    glActiveTexture(GL_TEXTURE2);
    upper->unbind();
    if (wallpaper) {
        glActiveTexture(GL_TEXTURE3);
        m_wallpaper->unbind();
    }
    glActiveTexture(GL_TEXTURE0);
    glDisable(GL_BLEND);
    saveCapture();
    return true;
}

void HorizonEffect::postPaintScreen()
{
    effects->postPaintScreen();
    if (isActive()) effects->addRepaintFull();
}

// Black by brightness rather than opacity: a window still painted still has
// its frames called for, so the greeter can draw the frame that ends this.
bool HorizonEffect::paintWindow(const RenderTarget &target, const RenderViewport &viewport, EffectWindow *w, int mask,
                                const Region &region, WindowPaintData &data)
{
    if (m_wakeCover) data.multiplyBrightness(0.0);
    return effects->paintWindow(target, viewport, w, mask, region, data);
}

void HorizonEffect::wakeShown()
{
    if (!m_wakeCover) return;
    m_wakeCover = false;
    m_wakeCoverTimeout.stop();
    effects->addRepaintFull();
}
}

namespace KWin {
KWIN_EFFECT_FACTORY_SUPPORTED(HorizonEffect, "metadata.json", return HorizonEffect::supported();)
}
#include "horizon.moc"
