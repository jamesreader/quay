#include "surfaces.h"

#include <QElapsedTimer>
#include <QGuiApplication>
#include <QPointer>
#include <QTimer>
#include <QWindow>

#include <LayerShellQt/Window>

#include <memory>

namespace surfaces {

void keepMapped(QWindow* window, const QString& name, std::function<void()> remap) {
  struct State {
    QElapsedTimer sinceRemap;
    int delay = 1000;
  };
  auto state = std::make_shared<State>();
  QObject::connect(window, &QWindow::visibleChanged, window, [window, name, remap, state](bool visible) {
    if (visible) return;
    // Closed again soon after the last try (no screen for it yet?): wait longer each time.
    const bool again = state->sinceRemap.isValid() && state->sinceRemap.elapsed() < 10000;
    state->delay = again ? qMin(state->delay * 2, 30000) : 1000;
    QTimer::singleShot(state->delay, window, [window, name, remap, state] {
      if (window->isVisible()) return;  // Quay hid it on purpose and showed it again
      qInfo("Quay: the %s was closed (its screen went away?); showing it again", qPrintable(name));
      state->sinceRemap.start();
      remap();
    });
  });
}

void remapLayerWindows() {
  int n = 0;
  for (QWindow* w : QGuiApplication::topLevelWindows()) {
    if (!w->isVisible() || !w->findChild<LayerShellQt::Window*>()) continue;
    w->hide();  // drops the surface; showing makes a new one
    w->show();
    ++n;
  }
  qInfo("Quay: mapped %d windows again", n);
}

namespace {

QtMessageHandler previousHandler = nullptr;

// On the main thread, a moment after a window got no surface. While it keeps failing (the
// card is still full), each try waits longer, up to a minute.
void surfaceFailed() {
  static QTimer* retry = nullptr;
  static QElapsedTimer lastFailure;
  static int delay = 2000;
  if (!retry) {
    retry = new QTimer(qApp);
    retry->setSingleShot(true);
    QObject::connect(retry, &QTimer::timeout, qApp, remapLayerWindows);
  }
  if (retry->isActive()) return;  // a try is already on its way
  delay = lastFailure.isValid() && lastFailure.elapsed() < 120000 ? qMin(delay * 2, 60000) : 2000;
  lastFailure.start();
  qWarning("Quay: a window got no GPU memory for its surface; mapping Quay's windows again in %d s",
           delay / 1000);
  retry->start(delay);
}

void handler(QtMsgType type, const QMessageLogContext& context, const QString& message) {
  if (previousHandler) previousHandler(type, context, message);
  // Qt Wayland's wording (qwaylandeglwindow.cpp). It comes from a render thread.
  if (type == QtWarningMsg && message.startsWith(QLatin1String("Could not create EGL surface")) && qApp)
    QMetaObject::invokeMethod(qApp, surfaceFailed, Qt::QueuedConnection);
}

}  // namespace

void watchSurfaceFailures() { previousHandler = qInstallMessageHandler(handler); }

}  // namespace surfaces
