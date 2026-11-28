#pragma once
// Window zones: drag a window towards the top of a screen and a shelf of layouts drops down;
// let go over a zone and the window fills it. Pull down out of the shelf and the layout
// unfolds to full size (drop anywhere; near a border, the window spans both zones). After a
// snap, Snap Assist offers your other windows for the zones left over.
//
// KWin tells Quay about the drag through a small script Quay loads (quay-zones.js); Quay draws
// the shelf and zones in a click-through overlay on each screen (Zones.qml) and answers the
// script with the rectangle to use when you let go.
#include <QHash>
#include <QString>
#include <QObject>
#include <QPointF>
#include <QRectF>
#include <QVariantMap>

// Loads (or reloads) a KWin script under `name` from ~/.local/share/quay/<name>.js and starts
// it; an empty `js` just unloads it.
void loadKWinScript(const QString& name, const QString& js);

class QQmlEngine;
class QQuickView;
class QScreen;

class Zones : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool dragging READ dragging NOTIFY draggingChanged)
  Q_PROPERTY(QPointF cursor READ cursor NOTIFY cursorChanged)
  Q_PROPERTY(QString windowId READ windowId NOTIFY draggingChanged)
  Q_PROPERTY(QString caption READ caption NOTIFY draggingChanged)
  // Each screen's usable area (clear of the dock and bar), by output name: {x, y, width, height}.
  Q_PROPERTY(QVariantMap areas READ areas NOTIFY draggingChanged)
  // Where the window would go if you let go now (global); empty when nowhere.
  Q_PROPERTY(QRectF target READ target WRITE setTarget NOTIFY targetChanged)
  // The screen Snap Assist is showing on, "" when it isn't.
  Q_PROPERTY(QString assistScreen READ assistScreen NOTIFY assistChanged)

 public:
  Zones(QQmlEngine* engine, QObject* parent = nullptr);
  ~Zones() override;

  bool dragging() const { return dragging_; }
  QPointF cursor() const { return cursor_; }
  QString windowId() const { return windowId_; }
  QString caption() const { return caption_; }
  QVariantMap areas() const { return areas_; }
  QRectF target() const { return target_; }
  void setTarget(const QRectF& r);
  QString assistScreen() const { return assistScreen_; }

  // From the KWin script.
  void dragStart(const QString& windowId, const QString& caption, const QString& areas, double x, double y);
  void dragMove(double x, double y);
  QString dragEnd(double x, double y);  // "x,y,w,h", or "" to leave the window where it is

  // Moves a window into a rectangle (global), unminimizing and focusing it.
  Q_INVOKABLE void place(const QString& windowId, const QRectF& rect);
  Q_INVOKABLE void beginAssist(const QString& screenName);
  Q_INVOKABLE void endAssist();

 signals:
  void draggingChanged();
  void cursorChanged();
  void targetChanged();
  void assistChanged();
  // You let go over a zone (global rectangle) of the window windowId.
  void dropped(const QRectF& rect, const QString& windowId);

 private:
  void applyEnabled();
  void loadScript(bool on);
  void ensureViews();
  void updateVisibility();
  void setInput(QQuickView* view, bool on);
  void runOnce(const QString& js);

  QQmlEngine* engine_;
  QHash<QScreen*, QQuickView*> views_;
  bool dragging_ = false;
  QPointF cursor_;
  QString windowId_;
  QString caption_;
  QVariantMap areas_;
  QRectF target_;
  QString assistScreen_;
  int onceCounter_ = 0;
};
