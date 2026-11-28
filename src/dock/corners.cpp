#include "corners.h"

#include <QGuiApplication>
#include <QPainter>
#include <QPainterPath>
#include <QScreen>
#include <QTimer>

#include <LayerShellQt/Window>

#include "quaysettings.h"

CornerWindow::CornerWindow(QScreen* screen, Corner corner, int radius) : corner_(corner), radius_(radius) {
  QSurfaceFormat format;
  format.setAlphaBufferSize(8);
  setFormat(format);
  setFlag(Qt::WindowTransparentForInput);  // clicks go straight through
  setTitle("Quay Screen Corner");
  setScreen(screen);
  resize(radius, radius);
  auto* l = LayerShellQt::Window::get(this);
  l->setScope("quay-corner");
  l->setLayer(LayerShellQt::Window::LayerOverlay);
  l->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
  l->setActivateOnShow(false);
  l->setExclusiveZone(-1);  // the very corner, ignoring panels and bars
  l->setScreen(screen);
  using A = LayerShellQt::Window;
  A::Anchors anchors;
  anchors |= (corner == TopLeft || corner == TopRight) ? A::AnchorTop : A::AnchorBottom;
  anchors |= (corner == TopLeft || corner == BottomLeft) ? A::AnchorLeft : A::AnchorRight;
  l->setAnchors(anchors);
  l->setDesiredSize(QSize(radius, radius));
}

void CornerWindow::paintEvent(QPaintEvent*) {
  QPainter p(this);
  p.setCompositionMode(QPainter::CompositionMode_Source);
  const QRect area(QPoint(), size());
  p.fillRect(area, Qt::transparent);
  p.setRenderHint(QPainter::Antialiasing);
  const qreal r = radius_;
  // The circle's centre is the corner of this square farthest from the screen's corner.
  const QPointF centre(corner_ == TopLeft || corner_ == BottomLeft ? r : 0,
                       corner_ == TopLeft || corner_ == TopRight ? r : 0);
  QPainterPath outside;
  outside.addRect(area);
  QPainterPath circle;
  circle.addEllipse(centre, r, r);
  p.fillPath(outside.subtracted(circle), Qt::black);
}

ScreenCorners::ScreenCorners(QObject* parent) : QObject(parent) {
  auto later = [this] { QTimer::singleShot(500, this, &ScreenCorners::rebuild); };
  connect(qApp, &QGuiApplication::screenAdded, this, later);
  connect(qApp, &QGuiApplication::screenRemoved, this, later);
  connect(qApp, &QGuiApplication::primaryScreenChanged, this, later);
  connect(QuaySettings::self(), &QuaySettings::RoundedCornersChanged, this, &ScreenCorners::rebuild);
  connect(QuaySettings::self(), &QuaySettings::CornerRadiusChanged, this, &ScreenCorners::rebuild);
  connect(QuaySettings::self(), &QuaySettings::CornerScreensChanged, this, &ScreenCorners::rebuild);
  rebuild();
}

ScreenCorners::~ScreenCorners() { qDeleteAll(windows_); }

void ScreenCorners::rebuild() {
  qDeleteAll(windows_);
  windows_.clear();
  if (!QuaySettings::roundedCorners()) return;
  const int radius = QuaySettings::cornerRadius();
  QList<QScreen*> screens = QGuiApplication::screens();
  if (QuaySettings::cornerScreens() == "main") screens = {QGuiApplication::primaryScreen()};
  for (QScreen* s : screens) {
    for (auto c : {CornerWindow::TopLeft, CornerWindow::TopRight, CornerWindow::BottomLeft,
                   CornerWindow::BottomRight}) {
      auto* w = new CornerWindow(s, c, radius);
      w->show();
      windows_ << w;
    }
  }
}
