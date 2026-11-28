#include "globalmenu.h"
#include "bridge.h"

#include <QAction>
#include <QActionGroup>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusVariant>
#include <QDateTime>
#include <QIcon>
#include <QMenu>
#include <QMouseEvent>
#include <QTimer>
#include <QWindow>

namespace {
const char* kInterface = "com.canonical.dbusmenu";

QString label(const QVariantMap& props) {
  QString text = props.value("label").toString();
  // dbusmenu marks mnemonics with "_" ("__" is a literal underscore); QMenu uses "&".
  text.replace("&", "&&");
  QString out;
  for (int i = 0; i < text.size(); ++i) {
    if (text[i] == '_') {
      if (i + 1 < text.size() && text[i + 1] == '_') {
        out += '_';
        ++i;
      } else {
        out += '&';
      }
    } else {
      out += text[i];
    }
  }
  return out;
}
}  // namespace

MenuRegistrar::MenuRegistrar(QObject* parent) : QObject(parent) {
  auto bus = QDBusConnection::sessionBus();
  bus.registerObject("/com/canonical/AppMenu/Registrar", this, QDBusConnection::ExportScriptableSlots);
  bus.registerService("com.canonical.AppMenu.Registrar");
}

void MenuRegistrar::RegisterWindow(uint windowId, const QDBusObjectPath& path) {
  menus_.insert(windowId, {calledFromDBus() ? message().service() : QString(), path});
}

void MenuRegistrar::UnregisterWindow(uint windowId) { menus_.remove(windowId); }

QString MenuRegistrar::GetMenuForWindow(uint windowId, QDBusObjectPath& path) {
  const auto entry = menus_.value(windowId);
  path = entry.second;
  return entry.first;
}

GlobalMenu::GlobalMenu(QObject* parent) : QObject(parent) {}

GlobalMenu::Node GlobalMenu::parse(const QDBusArgument& arg) {
  Node node;
  arg.beginStructure();
  arg >> node.id >> node.props;
  arg.beginArray();
  while (!arg.atEnd()) {
    QDBusVariant child;
    arg >> child;
    node.children << parse(child.variant().value<QDBusArgument>());
  }
  arg.endArray();
  arg.endStructure();
  return node;
}

bool GlobalMenu::layout(const QString& service, const QString& path, int parent, int depth, Node* out) {
  if (service.isEmpty()) return false;
  auto message = QDBusMessage::createMethodCall(service, path, kInterface, "GetLayout");
  message << parent << depth << QStringList();
  const QDBusMessage reply = QDBusConnection::sessionBus().call(message, QDBus::Block, 800);
  if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().size() < 2) return false;
  *out = parse(reply.arguments().at(1).value<QDBusArgument>());
  return true;
}

void GlobalMenu::setSource(const QString& service, const QString& path) {
  if (service == service_ && path == path_) return;
  auto bus = QDBusConnection::sessionBus();
  if (!service_.isEmpty()) {
    bus.disconnect(service_, path_, kInterface, "LayoutUpdated", this, SLOT(onLayoutUpdated(uint, int)));
  }
  service_ = service;
  path_ = path;
  if (!service_.isEmpty()) {
    bus.connect(service_, path_, kInterface, "LayoutUpdated", this, SLOT(onLayoutUpdated(uint, int)));
  }
  refresh();
}

void GlobalMenu::onLayoutUpdated(uint, int parent) {
  if (parent == 0) QTimer::singleShot(100, this, &GlobalMenu::refresh);
}

void GlobalMenu::refresh() {
  Node root;
  QList<Node> top;
  QStringList titles;
  if (layout(0, 1, &root)) {
    for (const auto& child : root.children) {
      if (!child.props.value("visible", true).toBool()) continue;
      if (child.props.value("type").toString() == "separator") continue;
      top << child;
      titles << label(child.props).remove('&');
    }
  }
  top_ = top;
  if (titles != titles_) {
    titles_ = titles;
    emit titlesChanged();
  }
}

void GlobalMenu::sendClicked(const QString& service, const QString& path, int id) {
  auto message = QDBusMessage::createMethodCall(service, path, kInterface, "Event");
  message << id << QString("clicked") << QVariant::fromValue(QDBusVariant(QVariant(0)))
          << uint(QDateTime::currentSecsSinceEpoch());
  QDBusConnection::sessionBus().asyncCall(message);
}

void GlobalMenu::fill(QMenu* menu, const Node& node, const QString& service, const QString& path) {
  QActionGroup* radios = nullptr;
  for (const auto& child : node.children) {
    const QVariantMap& p = child.props;
    if (!p.value("visible", true).toBool()) continue;
    if (p.value("type").toString() == "separator") {
      menu->addSeparator();
      radios = nullptr;
      continue;
    }
    const QIcon icon = QIcon::fromTheme(p.value("icon-name").toString());
    if (!child.children.isEmpty() || p.value("children-display").toString() == "submenu") {
      QMenu* sub = menu->addMenu(icon, label(p));
      sub->setEnabled(p.value("enabled", true).toBool());
      const int id = child.id;
      // Ask the app to update the submenu just before it shows, then rebuild it.
      connect(sub, &QMenu::aboutToShow, this, [this, sub, id, service, path] {
        auto message = QDBusMessage::createMethodCall(service, path, kInterface, "AboutToShow");
        message << id;
        QDBusConnection::sessionBus().call(message, QDBus::Block, 300);
        Node fresh;
        if (layout(service, path, id, -1, &fresh)) {
          sub->clear();
          fill(sub, fresh, service, path);
        }
      });
      fill(sub, child, service, path);
      continue;
    }
    auto* action = menu->addAction(icon, label(p));
    action->setEnabled(p.value("enabled", true).toBool());
    const QString toggle = p.value("toggle-type").toString();
    if (!toggle.isEmpty()) {
      action->setCheckable(true);
      action->setChecked(p.value("toggle-state").toInt() == 1);
      if (toggle == "radio") {
        if (!radios) radios = new QActionGroup(menu);
        radios->addAction(action);
      }
    }
    const int id = child.id;
    connect(action, &QAction::triggered, this, [service, path, id] { sendClicked(service, path, id); });
  }
}

void GlobalMenu::open(int index, QObject* window, qreal x, qreal y) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win || index < 0 || index >= top_.size()) return;
  close();
  const int id = top_[index].id;
  auto about = QDBusMessage::createMethodCall(service_, path_, kInterface, "AboutToShow");
  about << id;
  QDBusConnection::sessionBus().call(about, QDBus::Block, 300);
  Node node;
  if (!layout(id, -1, &node)) return;
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  fill(menu, node, service_, path_);
  menu->winId();
  menu->windowHandle()->setTransientParent(win);
  connect(menu, &QMenu::aboutToHide, this, [this] { QTimer::singleShot(0, this, &GlobalMenu::menuOpenChanged); });
  open_ = menu;
  openIndex_ = index;
  barWindow_ = win;
  menu->installEventFilter(this);
  emit menuOpenChanged();
  syncLayerPosition(win);
  menu->popup(win->mapToGlobal(QPoint(qRound(x), qRound(y))));
}

bool GlobalMenu::eventFilter(QObject* watched, QEvent* event) {
  if (event->type() == QEvent::MouseMove && watched == open_ && barWindow_) {
    const auto* me = static_cast<QMouseEvent*>(event);
    const QPointF p = barWindow_->mapFromGlobal(me->globalPosition());
    if (p.y() >= 0 && p.y() < barWindow_->height()) emit pointerMoved(p.x(), p.y());
  }
  return QObject::eventFilter(watched, event);
}

void GlobalMenu::popupMenu(const QString& service, const QString& path, QWindow* win, qreal x, qreal y) {
  if (!win) return;
  auto about = QDBusMessage::createMethodCall(service, path, kInterface, "AboutToShow");
  about << 0;
  QDBusConnection::sessionBus().call(about, QDBus::Block, 300);
  Node root;
  if (!layout(service, path, 0, -1, &root)) return;
  close();
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  fill(menu, root, service, path);
  menu->winId();
  menu->windowHandle()->setTransientParent(win);
  connect(menu, &QMenu::aboutToHide, this, [this] { QTimer::singleShot(0, this, &GlobalMenu::menuOpenChanged); });
  open_ = menu;
  openIndex_ = -1;
  barWindow_ = nullptr;
  emit menuOpenChanged();
  syncLayerPosition(win);
  menu->popup(win->mapToGlobal(QPoint(qRound(x), qRound(y))));
}

void GlobalMenu::close() {
  if (open_) open_->close();
}
