#include "zones.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QQmlEngine>
#include <QQuickView>
#include <QScreen>
#include <QStandardPaths>
#include <QThread>
#include <QTimer>

#include <KConfigGroup>
#include <KSharedConfig>
#include <LayerShellQt/Window>

#include "quaysettings.h"

namespace {

const QString kService = QUAY_DEV_BUILD ? "org.kde.Quay.Dev" : "org.kde.Quay";

QDBusMessage kwinCall(const QString& path, const QString& iface, const QString& method, const QVariantList& args) {
  auto m = QDBusMessage::createMethodCall("org.kde.KWin", path, iface, method);
  m.setArguments(args);
  return QDBusConnection::sessionBus().call(m, QDBus::Block, 1000);
}

// The script that watches window drags. A drag counts as a move when the window's size
// doesn't change on the first step (resizes change it).
const char* kZonesScript = R"JS(// Written by Quay: window zones. Tells Quay about window drags and moves the window into
// the zone you let go over.
const svc = "%1";
let dragging = null;
function areas() {
    return workspace.screens.map(o => {
        const a = workspace.clientArea(KWin.MaximizeArea, o, workspace.currentDesktop);
        return o.name + ":" + [a.x, a.y, a.width, a.height].map(Math.round).join(",");
    }).join(";");
}
function hook(w) {
    if (!w.normalWindow) return;
    let start = null, checked = false;
    w.interactiveMoveResizeStarted.connect(() => {
        start = { width: w.frameGeometry.width, height: w.frameGeometry.height };
        checked = false;
    });
    w.interactiveMoveResizeStepped.connect(() => {
        if (checked || !start) return;
        checked = true;
        const g = w.frameGeometry;
        if (Math.abs(g.width - start.width) > 1 || Math.abs(g.height - start.height) > 1) return;
        dragging = w;
        const p = workspace.cursorPos;
        callDBus(svc, "/Quay", "org.kde.Quay", "ZoneDragStart", w.internalId.toString(),
                 w.caption, areas(), Math.round(p.x), Math.round(p.y));
    });
    w.interactiveMoveResizeFinished.connect(() => {
        start = null;
        if (dragging !== w) return;
        dragging = null;
        const p = workspace.cursorPos;
        callDBus(svc, "/Quay", "org.kde.Quay", "ZoneDragEnd", Math.round(p.x), Math.round(p.y), function (r) {
            if (!r) return;
            const a = String(r).split(",").map(Number);
            if (a.length !== 4) return;
            w.setMaximize(false, false);
            w.frameGeometry = { x: a[0], y: a[1], width: a[2], height: a[3] };
        });
    });
}
workspace.windowList().forEach(hook);
workspace.windowAdded.connect(hook);
workspace.cursorPosChanged.connect(() => {
    if (!dragging) return;
    const p = workspace.cursorPos;
    callDBus(svc, "/Quay", "org.kde.Quay", "ZoneDragMove", Math.round(p.x), Math.round(p.y));
});
)JS";

QString bare(QString id) {
  id.remove('{');
  id.remove('}');
  return id;
}

}  // namespace

void loadKWinScript(const QString& name, const QString& js) {
  kwinCall("/Scripting", "org.kde.kwin.Scripting", "unloadScript", {name});
  if (js.isEmpty()) return;
  // KWin unloads later; loading under the same name before then fails quietly.
  for (int i = 0; i < 40; ++i) {
    const auto r = kwinCall("/Scripting", "org.kde.kwin.Scripting", "isScriptLoaded", {name});
    if (r.arguments().isEmpty() || !r.arguments().first().toBool()) break;
    QThread::msleep(25);
  }
  const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/quay";
  QDir().mkpath(dir);
  const QString file = dir + "/" + name + ".js";
  QFile f(file);
  if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return;
  f.write(js.toUtf8());
  f.close();
  const auto reply = kwinCall("/Scripting", "org.kde.kwin.Scripting", "loadScript", {file, name});
  if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) return;
  if (reply.arguments().first().toInt() < 0) return;
  // Start every loaded script that isn't running yet. (Script<id>.run isn't safe: KWin reuses
  // ids, and the path can still belong to an old script.)
  kwinCall("/Scripting", "org.kde.kwin.Scripting", "start", {});
}


Zones::Zones(QQmlEngine* engine, QObject* parent) : QObject(parent), engine_(engine) {
  connect(QuaySettings::self(), &QuaySettings::ZonesEnabledChanged, this, &Zones::applyEnabled);
  auto rebuild = [this] {
    QTimer::singleShot(500, this, [this] {
      qDeleteAll(views_);
      views_.clear();
    });
  };
  connect(qApp, &QGuiApplication::screenAdded, this, rebuild);
  connect(qApp, &QGuiApplication::screenRemoved, this, rebuild);
  applyEnabled();
}

Zones::~Zones() {
  loadScript(false);
  qDeleteAll(views_);
}

void Zones::applyEnabled() {
  const bool on = QuaySettings::zonesEnabled();
  loadScript(on);
  // KWin maximizes a window dragged to the top edge; the shelf lives there instead. Remember
  // KWin's setting so turning zones off puts it back.
  KConfigGroup windows(KSharedConfig::openConfig("kwinrc", KConfig::NoGlobals), "Windows");
  const QString was = QuaySettings::zonesTopEdgeWas();
  if (on && was.isEmpty()) {
    QuaySettings::setZonesTopEdgeWas(windows.hasKey("ElectricBorderMaximize")
                                         ? windows.readEntry("ElectricBorderMaximize", "true")
                                         : QStringLiteral("default"));
    QuaySettings::self()->save();
    windows.writeEntry("ElectricBorderMaximize", false, KConfig::Notify | KConfig::Persistent);
  } else if (!on && !was.isEmpty()) {
    if (was == "default") windows.deleteEntry("ElectricBorderMaximize", KConfig::Notify | KConfig::Persistent);
    else windows.writeEntry("ElectricBorderMaximize", was == "true", KConfig::Notify | KConfig::Persistent);
    QuaySettings::setZonesTopEdgeWas(QString());
    QuaySettings::self()->save();
  } else {
    return;
  }
  windows.sync();
  kwinCall("/KWin", "org.kde.KWin", "reconfigure", {});
}

void Zones::loadScript(bool on) {
  const QString name = QUAY_DEV_BUILD ? "quay-zones-dev" : "quay-zones";
  loadKWinScript(name, on ? QString::fromUtf8(kZonesScript).arg(kService) : QString());
}

void Zones::ensureViews() {
  for (QScreen* s : QGuiApplication::screens()) {
    if (views_.contains(s)) continue;
    auto* v = new QQuickView(engine_, nullptr);
    v->setColor(Qt::transparent);
    v->setResizeMode(QQuickView::SizeRootObjectToView);
    v->setTitle("Quay Zones");
    v->setScreen(s);
    auto* l = LayerShellQt::Window::get(v);
    l->setScope("quay-zones");
    l->setLayer(LayerShellQt::Window::LayerOverlay);
    l->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    l->setActivateOnShow(false);
    l->setExclusiveZone(-1);
    l->setScreen(s);
    l->setAnchors({LayerShellQt::Window::AnchorTop, LayerShellQt::Window::AnchorBottom,
                   LayerShellQt::Window::AnchorLeft, LayerShellQt::Window::AnchorRight});
    l->setDesiredSize(QSize(0, 0));
    v->resize(s->size());
    v->setInitialProperties({{"screenName", s->name()}, {"screenRect", QRectF(s->geometry())}});
    v->setSource(QUrl(QStringLiteral(QUAY_QML_URL "/Zones.qml")));
    setInput(v, false);
    views_.insert(s, v);
  }
}

// Click-through except while Snap Assist is up on that screen.
void Zones::setInput(QQuickView* view, bool on) {
  auto* l = LayerShellQt::Window::get(view);
  if (on) {
    view->setMask(QRegion());
    l->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityExclusive);
  } else {
    view->setMask(QRegion(0, 0, 1, 1));  // (the screen corner covers that pixel)
    l->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
  }
}

void Zones::updateVisibility() {
  const bool show = dragging_ || !assistScreen_.isEmpty();
  if (show) ensureViews();
  for (auto it = views_.begin(); it != views_.end(); ++it) {
    QQuickView* v = it.value();
    const bool assistHere = it.key()->name() == assistScreen_;
    setInput(v, assistHere);
    if (show && !v->isVisible()) v->show();
    if (!show && v->isVisible()) v->hide();
    if (assistHere) v->requestActivate();
  }
}

void Zones::setTarget(const QRectF& r) {
  if (r == target_) return;
  target_ = r;
  emit targetChanged();
}

void Zones::dragStart(const QString& windowId, const QString& caption, const QString& areas, double x, double y) {
  if (!QuaySettings::zonesEnabled()) return;
  endAssist();
  windowId_ = windowId;
  caption_ = caption;
  areas_.clear();
  for (const QString& part : areas.split(';', Qt::SkipEmptyParts)) {
    const QString name = part.section(':', 0, 0);
    const QStringList n = part.section(':', 1).split(',');
    if (n.size() != 4) continue;
    areas_[name] = QVariantMap{{"x", n[0].toDouble()}, {"y", n[1].toDouble()},
                               {"width", n[2].toDouble()}, {"height", n[3].toDouble()}};
  }
  cursor_ = QPointF(x, y);
  setTarget(QRectF());
  dragging_ = true;
  emit cursorChanged();
  emit draggingChanged();
  updateVisibility();
}

void Zones::dragMove(double x, double y) {
  if (!dragging_) return;
  cursor_ = QPointF(x, y);
  emit cursorChanged();
}

QString Zones::dragEnd(double x, double y) {
  if (!dragging_) return {};
  cursor_ = QPointF(x, y);
  emit cursorChanged();
  const QRectF r = target_;
  const QString id = windowId_;
  if (!r.isEmpty()) emit dropped(r, id);  // Snap Assist may start here
  dragging_ = false;
  setTarget(QRectF());
  emit draggingChanged();
  updateVisibility();
  if (r.isEmpty()) return {};
  return QString("%1,%2,%3,%4").arg(qRound(r.x())).arg(qRound(r.y())).arg(qRound(r.width())).arg(qRound(r.height()));
}

void Zones::beginAssist(const QString& screenName) {
  assistScreen_ = screenName;
  emit assistChanged();
  updateVisibility();
}

void Zones::endAssist() {
  if (assistScreen_.isEmpty()) return;
  assistScreen_.clear();
  emit assistChanged();
  updateVisibility();
}

void Zones::place(const QString& windowId, const QRectF& r) {
  runOnce(QStringLiteral(R"JS(// Written by Quay: put one window into a zone.
for (const w of workspace.windowList()) {
    if (w.internalId.toString().replace(/[{}]/g, "") !== "%1") continue;
    if (w.minimized) w.minimized = false;
    w.setMaximize(false, false);
    w.frameGeometry = { x: %2, y: %3, width: %4, height: %5 };
    workspace.activeWindow = w;
}
)JS")
              .arg(bare(windowId))
              .arg(qRound(r.x()))
              .arg(qRound(r.y()))
              .arg(qRound(r.width()))
              .arg(qRound(r.height())));
}

void Zones::runOnce(const QString& js) {
  // A fresh name each time: KWin won't load a second script under a name still loaded.
  const QString prefix = QUAY_DEV_BUILD ? "quay-once-dev-" : "quay-once-";
  kwinCall("/Scripting", "org.kde.kwin.Scripting", "unloadScript", {prefix + QString::number(onceCounter_)});
  loadKWinScript(prefix + QString::number(++onceCounter_), js);
}
