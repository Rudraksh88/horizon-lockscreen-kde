// SPDX-License-Identifier: MIT
// A translucent full-screen window on the first output that asks KWin to blur
// what is behind it.
#include <KWindowEffects>
#include <QGuiApplication>
#include <QPainter>
#include <QRasterWindow>
#include <QTimer>

class BlurProbe final : public QRasterWindow
{
protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter painter(this);
        painter.setCompositionMode(QPainter::CompositionMode_Source);
        painter.fillRect(QRect(QPoint(), size()), QColor(255, 255, 255, 36));
    }
};

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    BlurProbe window;
    QSurfaceFormat format = window.format();
    format.setAlphaBufferSize(8);
    window.setFormat(format);
    window.setTitle(QStringLiteral("Horizon blur probe"));
    window.setScreen(QGuiApplication::screens().constFirst());
    window.showFullScreen();
    QTimer::singleShot(0, &window, [&window] { KWindowEffects::enableBlurBehind(&window, true); });
    return app.exec();
}
