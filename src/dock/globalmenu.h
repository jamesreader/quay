// The focused app's own menus (File, Edit, …) for Quay's top bar. Apps publish them over
// D-Bus with the com.canonical.dbusmenu protocol; Plasma's task model tells us each
// window's service and object path. This reads the top level for the bar's titles and
// builds a real QMenu when one is opened, sending clicks back to the app.

#pragma once

#include <QDBusContext>
#include <QDBusObjectPath>
#include <QHash>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QStringList>
#include <QVariantMap>

class QDBusArgument;
class QMenu;
class QWindow;

// com.canonical.AppMenu.Registrar: KDE and Qt apps only publish their menus when this name
// is on the bus. Plasma's Global Menu widget provided it; with Plasma's bar gone, Quay does.
// (On Wayland the window-to-menu mapping itself goes through KWin.)
class MenuRegistrar : public QObject, protected QDBusContext {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "com.canonical.AppMenu.Registrar")

 public:
  explicit MenuRegistrar(QObject* parent = nullptr);

 public slots:
  Q_SCRIPTABLE void RegisterWindow(uint windowId, const QDBusObjectPath& menuObjectPath);
  Q_SCRIPTABLE void UnregisterWindow(uint windowId);
  Q_SCRIPTABLE QString GetMenuForWindow(uint windowId, QDBusObjectPath& menuObjectPath);

 private:
  QHash<uint, QPair<QString, QDBusObjectPath>> menus_;
};

class GlobalMenu : public QObject {
  Q_OBJECT
  Q_PROPERTY(QStringList titles READ titles NOTIFY titlesChanged)
  Q_PROPERTY(bool menuOpen READ menuOpen NOTIFY menuOpenChanged)
  Q_PROPERTY(int openIndex READ openIndex NOTIFY menuOpenChanged)

 public:
  explicit GlobalMenu(QObject* parent = nullptr);

  QStringList titles() const { return titles_; }
  bool menuOpen() const { return !open_.isNull(); }
  int openIndex() const { return open_.isNull() ? -1 : openIndex_; }

  // The focused window's menu (empty strings: it has none).
  Q_INVOKABLE void setSource(const QString& service, const QString& path);
  // Opens top-level menu `index` below the bar, at (x, y) in `window`.
  Q_INVOKABLE void open(int index, QObject* window, qreal x, qreal y);
  Q_INVOKABLE void close();
  // Opens any app's dbusmenu (a tray item's, say) at (x, y) in `window`.
  void popupMenu(const QString& service, const QString& path, QWindow* window, qreal x, qreal y);

 signals:
  void titlesChanged();
  void menuOpenChanged();
  // While a menu is open: where the pointer is, in the bar window's coordinates, so the bar
  // can switch menus as you slide along it.
  void pointerMoved(qreal x, qreal y);

 private slots:
  void onLayoutUpdated(uint revision, int parent);

 private:
  struct Node {
    int id = 0;
    QVariantMap props;
    QList<Node> children;
  };
  static Node parse(const QDBusArgument& arg);
  bool layout(int parent, int depth, Node* out) const { return layout(service_, path_, parent, depth, out); }
  static bool layout(const QString& service, const QString& path, int parent, int depth, Node* out);
  void refresh();
  void fill(QMenu* menu, const Node& node, const QString& service, const QString& path);
  static void sendClicked(const QString& service, const QString& path, int id);

  QString service_, path_;
  QList<Node> top_;
  QStringList titles_;
  QPointer<QMenu> open_;
  int openIndex_ = -1;
  bool eventFilter(QObject* watched, QEvent* event) override;
  QPointer<QWindow> barWindow_;
};
