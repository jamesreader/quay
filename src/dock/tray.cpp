#include "tray.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QDBusObjectPath>
#include <QIcon>
#include <QImage>
#include <QPixmap>
#include <QTimer>
#include <QUrl>
#include <QWindow>
#include <QtEndian>

#include <unistd.h>

#include <utility>

#include "bridge.h"
#include "globalmenu.h"

namespace {
const char* kWatcher = "org.kde.StatusNotifierWatcher";
const char* kItem = "org.kde.StatusNotifierItem";

// IconPixmap is a(iiay): ARGB32 in network byte order, several sizes; take the biggest.
QImage bestPixmap(const QVariant& v) {
  QImage best;
  const QDBusArgument arg = v.value<QDBusArgument>();
  if (arg.currentType() != QDBusArgument::ArrayType) return best;
  arg.beginArray();
  while (!arg.atEnd()) {
    int w = 0, h = 0;
    QByteArray data;
    arg.beginStructure();
    arg >> w >> h >> data;
    arg.endStructure();
    if (w <= 0 || h <= 0 || data.size() < w * h * 4 || w <= best.width()) continue;
    QImage image(w, h, QImage::Format_ARGB32);
    const auto* src = reinterpret_cast<const quint32*>(data.constData());
    for (int i = 0; i < w * h; ++i) reinterpret_cast<quint32*>(image.bits())[i] = qFromBigEndian(src[i]);
    best = image;
  }
  arg.endArray();
  return best;
}

QString tooltipText(const QVariant& v) {
  // (sa(iiay)ss): icon name, icon pixmaps, title, description
  const QDBusArgument arg = v.value<QDBusArgument>();
  if (arg.currentType() != QDBusArgument::StructureType) return {};
  QString iconName, title, text;
  arg.beginStructure();
  arg >> iconName;
  arg.beginArray();
  while (!arg.atEnd()) {
    int w, h;
    QByteArray d;
    arg.beginStructure();
    arg >> w >> h >> d;
    arg.endStructure();
  }
  arg.endArray();
  arg >> title >> text;
  arg.endStructure();
  return text.isEmpty() ? title : title + " · " + text;
}
}  // namespace

Tray::Tray(IconStore* icons, GlobalMenu* menus, QObject* parent)
    : QObject(parent), icons_(icons), menus_(menus) {
  auto bus = QDBusConnection::sessionBus();
  hostName_ = QString("org.kde.StatusNotifierHost-%1").arg(getpid());
  // Apps often send several signals at once, and some (system monitors) send them a few times a
  // second: reload just the items that changed, at most every 150 ms.
  reload_.setSingleShot(true);
  reload_.setInterval(150);
  connect(&reload_, &QTimer::timeout, this, [this] {
    const QSet<QString> keys = std::exchange(changed_, {});
    for (const auto& key : keys) load(key);
  });
  bus.registerService(hostName_);
  bus.connect(kWatcher, "/StatusNotifierWatcher", kWatcher, "StatusNotifierItemRegistered", this,
              SLOT(onRegistered(QString)));
  bus.connect(kWatcher, "/StatusNotifierWatcher", kWatcher, "StatusNotifierItemUnregistered", this,
              SLOT(onUnregistered(QString)));
  // If the watcher restarts, register again and reload.
  auto* watcher = new QDBusServiceWatcher(kWatcher, bus, QDBusServiceWatcher::WatchForRegistration, this);
  connect(watcher, &QDBusServiceWatcher::serviceRegistered, this, [this] {
    QTimer::singleShot(300, this, &Tray::registerHost);
  });
  registerHost();
}

void Tray::registerHost() {
  auto bus = QDBusConnection::sessionBus();
  auto reg = QDBusMessage::createMethodCall(kWatcher, "/StatusNotifierWatcher", kWatcher, "RegisterStatusNotifierHost");
  reg << hostName_;
  bus.asyncCall(reg);
  auto get = QDBusMessage::createMethodCall(kWatcher, "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties", "Get");
  get << QString(kWatcher) << QString("RegisteredStatusNotifierItems");
  const QDBusMessage reply = bus.call(get, QDBus::Block, 1000);
  if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) return;
  const QStringList list = reply.arguments().first().value<QDBusVariant>().variant().toStringList();
  for (const auto& item : list) add(item);
}

void Tray::onRegistered(const QString& item) { add(item); }

void Tray::onUnregistered(const QString& item) {
  if (items_.remove(item)) {
    order_.removeAll(item);
    emit itemsChanged();
  }
}

void Tray::add(const QString& item) {
  if (items_.contains(item)) return;
  const int slash = item.indexOf('/');
  Item it;
  it.service = slash < 0 ? item : item.left(slash);
  it.path = slash < 0 ? "/StatusNotifierItem" : item.mid(slash);
  if (it.service.startsWith(':')) {
    it.owner = it.service;
  } else if (const QDBusReply<QString> owner = QDBusConnection::sessionBus().interface()->serviceOwner(it.service);
             owner.isValid()) {
    it.owner = owner.value();
  }
  items_.insert(item, it);
  order_ << item;
  auto bus = QDBusConnection::sessionBus();
  for (const char* signal : {"NewIcon", "NewAttentionIcon", "NewStatus", "NewTitle", "NewToolTip", "NewOverlayIcon"}) {
    bus.connect(it.service, it.path, kItem, signal, this, SLOT(onItemChanged()));
  }
  load(item);
}

void Tray::onItemChanged() {
  // Only the item that sent the signal. (Reloading every item on any signal once kept a slow
  // Python tray icon so busy answering that its own window froze and its icon was dropped.)
  bool found = false;
  if (calledFromDBus()) {
    const QString sender = message().service(), path = message().path();
    for (auto it = items_.cbegin(); it != items_.cend(); ++it) {
      if (it->owner == sender && it->path == path) {
        changed_.insert(it.key());
        found = true;
      }
    }
  }
  if (!found) changed_.unite(QSet<QString>(order_.cbegin(), order_.cend()));  // can't tell: all of them
  if (!reload_.isActive()) reload_.start();
}

void Tray::load(const QString& key) {
  if (!items_.contains(key)) return;
  Item& item = items_[key];
  if (item.loading) {
    item.stale = true;
    return;
  }
  item.loading = true;
  const Item it = item;
  auto get = QDBusMessage::createMethodCall(it.service, it.path, "org.freedesktop.DBus.Properties", "GetAll");
  get << QString(kItem);
  auto* call = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(get, 1500), this);
  connect(call, &QDBusPendingCallWatcher::finished, this, [this, key](QDBusPendingCallWatcher* w) {
    w->deleteLater();
    if (!items_.contains(key)) return;
    Item& it = items_[key];
    it.loading = false;
    if (std::exchange(it.stale, false)) QTimer::singleShot(0, this, [this, key] { load(key); });
    const QDBusMessage reply = w->reply();
    if (reply.type() != QDBusMessage::ReplyMessage) return;
    QVariantMap props;
    reply.arguments().first().value<QDBusArgument>() >> props;
    it.props = props;
    it.icon = iconFor(key, it);
    emit itemsChanged();
  });
}

QString Tray::iconFor(const QString& key, const Item& item) {
  const bool attention = item.props.value("Status").toString() == "NeedsAttention";
  const QString name = item.props.value(attention ? "AttentionIconName" : "IconName").toString();
  const QString themePath = item.props.value("IconThemePath").toString();
  QIcon icon;
  if (!name.isEmpty()) {
    if (!themePath.isEmpty()) {
      for (const QString ext : {".png", ".svg"}) {
        const QString file = themePath + '/' + name + ext;
        if (QFile::exists(file)) icon = QIcon(file);
      }
      if (icon.isNull()) {
        QStringList paths = QIcon::themeSearchPaths();
        if (!paths.contains(themePath)) QIcon::setThemeSearchPaths(paths << themePath);
      }
    }
    if (icon.isNull()) icon = QIcon::fromTheme(name);
  }
  if (icon.isNull()) {
    const QImage image = bestPixmap(item.props.value(attention ? "AttentionIconPixmap" : "IconPixmap"));
    if (!image.isNull()) icon = QIcon(QPixmap::fromImage(image));
  }
  if (icon.isNull()) icon = QIcon::fromTheme("application-x-executable");
  const QString storeKey = "tray:" + key;
  icons_->put(storeKey, icon);
  return "image://icon/" + QString::fromUtf8(QUrl::toPercentEncoding(storeKey)) + "?" +
         QString::number(++items_[key].revision);
}

QVariantList Tray::items() const {
  QVariantList out;
  for (const auto& key : order_) {
    const Item& it = items_.value(key);
    if (it.props.isEmpty()) continue;
    const QString status = it.props.value("Status").toString();
    if (status == "Passive") continue;
    QString tip = tooltipText(it.props.value("ToolTip"));
    if (tip.isEmpty()) tip = it.props.value("Title").toString();
    out << QVariantMap{{"key", key},
                       {"id", it.props.value("Id")},
                       {"title", it.props.value("Title")},
                       {"tooltip", tip},
                       {"icon", it.icon},
                       {"status", status}};
  }
  return out;
}

void Tray::activate(const QString& key, QObject* window, qreal x, qreal y) {
  if (!items_.contains(key)) return;
  const Item& it = items_[key];
  // Some items only have a menu: show it instead.
  if (it.props.value("ItemIsMenu").toBool()) {
    contextMenu(key, window, x, y);
    return;
  }
  auto* win = qobject_cast<QWindow*>(window);
  if (win) syncLayerPosition(win);
  const QPoint g = win ? win->mapToGlobal(QPoint(qRound(x), qRound(y))) : QPoint();
  auto m = QDBusMessage::createMethodCall(it.service, it.path, kItem, "Activate");
  m << g.x() << g.y();
  QDBusConnection::sessionBus().asyncCall(m);
}

void Tray::secondaryActivate(const QString& key) {
  if (!items_.contains(key)) return;
  const Item& it = items_[key];
  auto m = QDBusMessage::createMethodCall(it.service, it.path, kItem, "SecondaryActivate");
  m << 0 << 0;
  QDBusConnection::sessionBus().asyncCall(m);
}

void Tray::contextMenu(const QString& key, QObject* window, qreal x, qreal y) {
  if (!items_.contains(key)) return;
  const Item& it = items_[key];
  const QString menuPath = it.props.value("Menu").value<QDBusObjectPath>().path();
  auto* win = qobject_cast<QWindow*>(window);
  if (!menuPath.isEmpty() && menuPath != "/" && win) {
    menus_->popupMenu(it.service, menuPath, win, x, y);
    return;
  }
  if (win) syncLayerPosition(win);
  const QPoint g = win ? win->mapToGlobal(QPoint(qRound(x), qRound(y))) : QPoint();
  auto m = QDBusMessage::createMethodCall(it.service, it.path, kItem, "ContextMenu");
  m << g.x() << g.y();
  QDBusConnection::sessionBus().asyncCall(m);
}

void Tray::scroll(const QString& key, int delta, bool horizontal) {
  if (!items_.contains(key)) return;
  const Item& it = items_[key];
  auto m = QDBusMessage::createMethodCall(it.service, it.path, kItem, "Scroll");
  m << delta << QString(horizontal ? "horizontal" : "vertical");
  QDBusConnection::sessionBus().asyncCall(m);
}
