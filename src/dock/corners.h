#pragma once
// Rounded screen corners, like a Mac's display: four tiny click-through overlay surfaces per
// screen, each painting black outside a quarter circle. They sit in the overlay layer, so
// they stay above full-screen windows too. Settings → Look → Screen corners.
#include <QList>
#include <QObject>
#include <QRasterWindow>

class QScreen;

class CornerWindow : public QRasterWindow {
  Q_OBJECT
 public:
  enum Corner { TopLeft, TopRight, BottomLeft, BottomRight };
  CornerWindow(QScreen* screen, Corner corner, int radius);

 protected:
  void paintEvent(QPaintEvent*) override;

 private:
  Corner corner_;
  int radius_;
};

class ScreenCorners : public QObject {
  Q_OBJECT
 public:
  explicit ScreenCorners(QObject* parent = nullptr);
  ~ScreenCorners() override;
  void rebuild();

 private:
  QList<CornerWindow*> windows_;
};
