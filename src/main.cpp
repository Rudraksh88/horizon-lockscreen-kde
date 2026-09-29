// SPDX-License-Identifier: MIT
#include <QCommandLineParser>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QTimer>
#include <QUrl>
#include <cmath>
#include <cstdio>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    qInstallMessageHandler([](QtMsgType type, const QMessageLogContext &, const QString &message) {
        std::fprintf(stderr, "%s\n", message.toLocal8Bit().constData());
        if (type == QtFatalMsg) std::abort();
    });
    app.setApplicationName(QStringLiteral("Horizon Lock — Motion Preview"));
    app.setOrganizationName(QStringLiteral("HorizonLock"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("A visual prototype; this application does not lock your session."));
    parser.addHelpOption();
    parser.addOption({QStringLiteral("wallpaper"), QStringLiteral("Preview with a local wallpaper."), QStringLiteral("path")});
    parser.addOption({QStringLiteral("capture"), QStringLiteral("Save the scene as a PNG and exit."), QStringLiteral("path")});
    parser.addOption({QStringLiteral("progress"), QStringLiteral("Initial transition progress (0 = desktop, 1 = locked)."), QStringLiteral("number"), QStringLiteral("0")});
    parser.addOption({QStringLiteral("flat"), QStringLiteral("Use a uniform fade instead of a curved wipe.")});
    parser.addOption({QStringLiteral("studio"), QStringLiteral("Include the tuning controls in a capture.")});
    parser.addOption({QStringLiteral("background-only"), QStringLiteral("Hide foreground labels to inspect the compositor shader.")});
    parser.addOption({QStringLiteral("exercise"), QStringLiteral("Exercise lock, reversal, unlock, and reduced motion; then exit.")});
    parser.process(app);

    bool progressOk = false;
    const double progress = parser.value(QStringLiteral("progress")).toDouble(&progressOk);
    if (!progressOk || !std::isfinite(progress) || progress < 0 || progress > 1) {
        qCritical("--progress must be a finite number between 0 and 1");
        return 2;
    }
    QUrl wallpaper;
    if (parser.isSet(QStringLiteral("wallpaper"))) {
        const QFileInfo file(parser.value(QStringLiteral("wallpaper")));
        if (!file.isFile() || !file.isReadable()) {
            qCritical("Wallpaper is not a readable local file");
            return 2;
        }
        wallpaper = QUrl::fromLocalFile(file.absoluteFilePath());
    }

    const bool capturing = parser.isSet(QStringLiteral("capture"));
    QQmlApplicationEngine engine;
    engine.setInitialProperties({
        {QStringLiteral("wallpaperUrl"), wallpaper},
        {QStringLiteral("initialProgress"), progress},
        {QStringLiteral("captureMode"), capturing && !parser.isSet(QStringLiteral("studio"))},
        {QStringLiteral("arcEnabled"), !parser.isSet(QStringLiteral("flat"))},
        {QStringLiteral("exerciseMode"), parser.isSet(QStringLiteral("exercise"))},
        {QStringLiteral("backgroundOnly"), parser.isSet(QStringLiteral("background-only"))},
    });
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.load(QUrl(QStringLiteral("qrc:/qt/qml/HorizonLock/qml/Main.qml")));
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }

    if (capturing) {
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        const QString output = parser.value(QStringLiteral("capture"));
        QTimer::singleShot(1400, window, [window, output, &app] {
            const QImage image = window->grabWindow();
            if (window->rendererInterface()->graphicsApi() == QSGRendererInterface::Software) {
                qCritical("Software scenegraph cannot render the blur/shader. Use an OpenGL or Vulkan display for captures.");
                app.exit(1);
                return;
            }
            if (image.isNull() || !image.save(output)) {
                qCritical("Could not save rendered frame");
                app.exit(1);
                return;
            }
            qInfo("Saved rendered frame");
            app.quit();
        });
    }
    return app.exec();
}
