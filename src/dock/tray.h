// A system tray host for Quay's top bar: StatusNotifierItems (the tray icons of Discord,
// Steam, KDE Connect, Nextcloud, …) from Plasma's StatusNotifierWatcher.

#pragma once

#include <QDBusContext>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class IconStore;
class GlobalMenu;

class Tray : public QObject, protected QDBusContext {
  Q_OBJECT
  // [{key, id, title, tooltip, icon (an image:// URL), status}] for items that aren't Passive.
  Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)

 public:
  Tray(IconStore* icons, GlobalMenu* menus, QObject* parent = nullptr);
  QVariantList items() const;

  // (x, y) are in `window`'s coordinates; the bar passes the icon's position.
  Q_INVOKABLE void activate(const QString& key, QObject* window, qreal x, qreal y);
  Q_INVOKABLE void secondaryActivate(const QString& key);
  Q_INVOKABLE void contextMenu(const QString& key, QObject* window, qreal x, qreal y);
  Q_INVOKABLE void scroll(const QString& key, int delta, bool horizontal);

 signals:
  void itemsChanged();

 private slots:
  void onRegistered(const QString& item);
  void onUnregistered(const QString& item);
  void onItemChanged();

 private:
  struct Item {
    QString service, path;
    QString owner;  // the service's unique bus name, which is what its signals come from
    QVariantMap props;
    QString icon;
    int revision = 0;
    bool loading = false;  // a GetAll is out: never more than one per item
    bool stale = false;    // it changed again meanwhile: load once more when that answers
  };
  void registerHost();
  void add(const QString& item);
  void load(const QString& key);
  QString iconFor(const QString& key, const Item& item);

  IconStore* icons_;
  GlobalMenu* menus_;
  QString hostName_;
  QStringList order_;
  QHash<QString, Item> items_;
  QSet<QString> changed_;  // items to reload when reload_ fires
  QTimer reload_;
};
