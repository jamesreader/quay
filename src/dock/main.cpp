// Quay: a macOS-style dock for KDE Plasma. A Qt Quick dock engine on a layer-shell
// surface, driven by Plasma's own task model (org.kde.taskmanager).
//
//   quay                       run the dock (only one runs; a second call just exits)
//   quay --settings            open the settings window (in the running dock if there is one)
//   quay --render-icon in.svg out.png size    (dev helper)
//
// Settings live in ~/.config/quayrc (schema: quaysettings.kcfg); dev builds use
// ~/.config/quay-devrc, a separate D-Bus name and a separate layer, so a dev build can run
// next to the real dock without touching it. In dev builds, QML is read from the source
// tree and reloads when any file is saved.
// KWin only shows this process the window list if a .desktop file with
// X-KDE-Wayland-Interfaces points at this binary (dev/install-dev.sh, dev/deploy.sh).

#include <dlfcn.h>

#include <QApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusServiceWatcher>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QIcon>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickStyle>
#include <QQuickView>
#include <QScreen>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <KConfig>
#include <KConfigGroup>
#include <KGlobalAccel>
#include <QAction>
#include <LayerShellQt/Window>
#include "surfaces.h"

#include <cmath>
#include <algorithm>
#include <cstdio>

#include "bridge.h"
#include "corners.h"
#include "zones.h"
#include "globalmenu.h"
#include "tray.h"
#include "bluetooth.h"
#include "controls.h"
#include "kwineffects.h"
#include "quaysettings.h"
#include "support.h"

namespace {

const char* kServiceName = QUAY_DEV_BUILD ? "org.kde.Quay.Dev" : "org.kde.Quay";

// Saves the settings shortly after any change, and reloads them when the file changes on
// disk (a hand edit, or a System Settings page later).
class SettingsSync : public QObject {
  Q_OBJECT

 public:
  explicit SettingsSync(const QString& fileName) {
    save_.setSingleShot(true);
    save_.setInterval(400);
    connect(&save_, &QTimer::timeout, this, [this] {
      saving_ = true;
      QuaySettings::self()->save();
      QTimer::singleShot(200, this, [this] { saving_ = false; });
    });
    // Every setting's change signal schedules a save.
    auto* settings = QuaySettings::self();
    const QMetaObject* meta = settings->metaObject();
    const QMetaMethod slot = metaObject()->method(metaObject()->indexOfSlot("scheduleSave()"));
    for (int i = meta->propertyOffset(); i < meta->propertyCount(); ++i) {
      const QMetaProperty property = meta->property(i);
      if (property.hasNotifySignal()) QObject::connect(settings, property.notifySignal(), this, slot);
    }

    path_ = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + '/' + fileName;
    if (!QFile::exists(path_)) {
      // KConfig doesn't write defaults, so start an empty file to watch and hand-edit.
      QFile file(path_);
      if (file.open(QIODevice::WriteOnly)) {
        file.write("# Quay settings. Every key and its default: src/dock/quaysettings.kcfg\n");
      }
    }
    watcher_.addPath(path_);
    connect(&watcher_, &QFileSystemWatcher::fileChanged, this, [this] {
      QTimer::singleShot(100, this, [this] {
        if (!watcher_.files().contains(path_)) watcher_.addPath(path_);  // KConfig replaces the file
        if (!saving_ && !save_.isActive()) {
          loading_ = true;
          QuaySettings::self()->load();
          loading_ = false;
        }
      });
    });
  }

 public slots:
  void scheduleSave() {
    if (!loading_) save_.start();
  }

 private:
  QTimer save_;
  QFileSystemWatcher watcher_;
  QString path_;
  bool saving_ = false;
  bool loading_ = false;
};

// org.kde.Quay on the session bus, for keyboard shortcuts, scripts and tests:
//   qdbus6 org.kde.Quay /Quay org.kde.Quay.ShowSettings
//   qdbus6 org.kde.Quay /Quay org.kde.Quay.ToggleHiding
//   qdbus6 org.kde.Quay /Quay org.kde.Quay.ApplyPreset showboat
class DBusApi : public QObject {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.kde.Quay")

 public:
  DBusApi(Bridge* bridge, Presets* presets, QQuickView* view)
      : bridge_(bridge), presets_(presets), view_(view) {}

 public slots:
  Q_SCRIPTABLE void ShowSettings() { bridge_->showSettings(); }
  // Opens settings on a page: Presets, Dock, Hiding, Behaviour, Look, Animation, Items,
  // Widgets or Edges.
  Q_SCRIPTABLE void ShowSettingsPage(const QString& page) { bridge_->showSettings(page); }
  Q_SCRIPTABLE void CloseSettings() { bridge_->closeSettings(); }
  // Shows the dock if it's hidden, for a moment.
  Q_SCRIPTABLE void Reveal() { bridge_->command("reveal"); }
  // Opens or closes Launchpad (bind the Meta key to this).
  Q_SCRIPTABLE void ToggleLaunchpad() { bridge_->command("launchpad"); }
  // From Quay's KWin script: the window under the pointer changed. A window id, or
  // "desktop" / "panel".
  Q_SCRIPTABLE void PointerWindow(const QString& id) { bridge_->command("pointer-window", id); }
  // From Quay's zones script (quay-zones.js): a window is being dragged.
  Q_SCRIPTABLE void ZoneDragStart(const QString& id, const QString& caption, const QString& areas, int x, int y) {
    if (zones_) zones_->dragStart(id, caption, areas, x, y);
  }
  Q_SCRIPTABLE void ZoneDragMove(int x, int y) {
    if (zones_) zones_->dragMove(x, y);
  }
  // Returns "x,y,w,h" for the zone it was let go over, or "".
  Q_SCRIPTABLE QString ZoneDragEnd(int x, int y) { return zones_ ? zones_->dragEnd(x, y) : QString(); }
  void setZones(Zones* z) { zones_ = z; }
  // Switches hiding between off and always (like ⌥⌘D on a Mac).
  Q_SCRIPTABLE void ToggleHiding() {
    QuaySettings::setAutoHide(QuaySettings::autoHide() == "off" ? "always" : "off");
  }
  Q_SCRIPTABLE void SetHiding(const QString& mode) { QuaySettings::setAutoHide(mode); }
  Q_SCRIPTABLE QStringList ListPresets() {
    QStringList ids;
    for (const auto& p : presets_->list()) ids << p.toMap()["id"].toString();
    return ids;
  }
  Q_SCRIPTABLE void ApplyPreset(const QString& id) { presets_->apply(id); }
  Q_SCRIPTABLE QString CurrentPreset() { return presets_->current(); }
  Q_SCRIPTABLE QString SavePreset(const QString& name) { return presets_->saveCurrent(name); }
  // Renders a menu to a PNG: "dock", "app:<desktop-id>" or "item:<key>".
  Q_SCRIPTABLE void DumpMenu(const QString& target, const QString& pngPath) {
    emit bridge_->dumpMenuRequested(target, pngPath);
  }
  Q_SCRIPTABLE void DumpAppMenu(const QString& desktopId, const QString& pngPath) {
    emit bridge_->dumpMenuRequested("app:" + desktopId, pngPath);
  }
  // Saves what the dock is drawing right now as a PNG.
  Q_SCRIPTABLE void GrabDock(const QString& pngPath) { view_->grabWindow().save(pngPath); }
  // Test hooks; see Dock.qml's onDockCommand for what `command` can be.
  // drop-surface dock|bar: closes that window the way KWin does when its screen goes away.
  // surface-failure: as if a window got no GPU memory for its surface.
  Q_SCRIPTABLE void Debug(const QString& command, const QString& arg) {
    if (command == "drop-surface") {
      for (QWindow* w : QGuiApplication::topLevelWindows())
        if (w->isVisible() && (arg == "bar" ? w->title() == "Quay Bar" : w == view_)) w->close();
      return;
    }
    if (command == "surface-failure") {
      qWarning("Could not create EGL surface (EGL error 0x3003) [Quay test]");
      return;
    }
    bridge_->command("debug", QVariantMap{{"command", command}, {"arg", arg}});
  }

 private:
  Zones* zones_ = nullptr;
  Bridge* bridge_;
  Presets* presets_;
  QQuickView* view_;
};

}  // namespace

// Plasma's notification service (org.freedesktop.Notifications) lives in libnotificationmanager,
// the library behind the org.kde.notificationmanager QML module. plasmashell only starts it from
// its notifications applet, so with Quay's bar instead of a Plasma panel nobody does: apps then
// wait a minute for a service that never comes and the notification is lost. Quay starts it, and
// NotificationPopups.qml shows the popups. It's the same library, so System Settings →
// Notifications (Do Not Disturb, per-app popups, history) keeps working. Two exported calls, so
// no headers are needed: Server::self() and Server::init().
static bool startNotificationServer() {
  static void* lib = dlopen("libnotificationmanager.so.1", RTLD_NOW | RTLD_GLOBAL);
  if (!lib) {
    std::fprintf(stderr, "quay: no libnotificationmanager, so no notification service: %s\n", dlerror());
    return false;
  }
  using SelfFn = void* (*)();
  using InitFn = bool (*)(void*);
  auto self = reinterpret_cast<SelfFn>(dlsym(lib, "_ZN19NotificationManager6Server4selfEv"));
  auto init = reinterpret_cast<InitFn>(dlsym(lib, "_ZN19NotificationManager6Server4initEv"));
  if (!self || !init) {
    std::fprintf(stderr, "quay: libnotificationmanager has no Server::self/init\n");
    return false;
  }
  const bool ok = init(self());
  std::fprintf(stderr, "quay: notification service %s\n", ok ? "started" : "not started (another one is running)");
  return ok;
}

int main(int argc, char** argv) {
  // A dev helper: render an SVG at a size, to check how the icon looks.
  if (argc == 5 && QByteArray(argv[1]) == "--render-icon") {
    QGuiApplication app(argc, argv);
    const int size = QByteArray(argv[4]).toInt();
    return QIcon(QString::fromLocal8Bit(argv[2])).pixmap(size, size).save(QString::fromLocal8Bit(argv[3])) ? 0 : 1;
  }

  // Let Quay tell Qt where its layer-shell windows really are (syncLayerPosition). Without
  // this, Qt pins every window to its screen's corner, and menus (nested submenus above all)
  // get placed as if the dock were at the top of the screen.
  qputenv("QT_WAYLAND_DISABLE_FIXED_POSITIONS", "1");
  QApplication app(argc, argv);
  app.setApplicationName(QUAY_DEV_BUILD ? "quay-dev" : "quay");
  app.setApplicationDisplayName("Quay");
  app.setDesktopFileName(QUAY_DESKTOP_FILE_NAME);
  app.setWindowIcon(QIcon::fromTheme("quay", QIcon(":/quay/icons/quay.svg")));
  app.setQuitOnLastWindowClosed(false);
  surfaces::watchSurfaceFailures();
  if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE")) {
    QQuickStyle::setStyle("org.kde.desktop");  // the settings window looks like KDE
  }

  // Only one dock. A second launch hands its request to the running one and exits.
  auto bus = QDBusConnection::sessionBus();
  if (bus.interface()->isServiceRegistered(kServiceName)) {
    if (app.arguments().contains("--settings")) {
      bus.call(QDBusMessage::createMethodCall(kServiceName, "/Quay", "org.kde.Quay", "ShowSettings"));
    } else {
      std::fprintf(stderr, "quay: already running (%s)\n", kServiceName);
    }
    return 0;
  }

  // Dev builds get their own settings, seeded from yours the first time.
  const QString configName = QUAY_DEV_BUILD ? "quay-devrc" : "quayrc";
  const QString configDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
  if (QUAY_DEV_BUILD && !QFile::exists(configDir + "/quay-devrc")) {
    QFile::copy(configDir + "/quayrc", configDir + "/quay-devrc");
    KConfig dev("quay-devrc");
    KConfigGroup dock(&dev, "Dock");
    dock.writeEntry("Edge", "left");  // keep clear of the real dock at the bottom
    dock.writeEntry("ReserveSpace", false);
    dev.sync();
  }
  QuaySettings::instance(configName);

  // Quay 0.2 added the calendar, weather and trash. A dock whose items were set before
  // then gets them once, after everything it already has (removable like anything else).
  if (!QuaySettings::addedWidgets()) {
    QStringList items = QuaySettings::launchers();
    const bool hasNew = std::any_of(items.begin(), items.end(), [](const QString& i) {
      return i.startsWith("quay:") || i.trimmed() == "@running";
    });
    if (!hasNew && !QuaySettings::self()->findItem("Launchers")->isEqual(
                       QuaySettings::self()->findItem("Launchers")->getDefault())) {
      items << "@running" << "|" << "quay:calendar" << "quay:weather" << "quay:trash";
      QuaySettings::setLaunchers(items);
    }
    QuaySettings::setAddedWidgets(true);
    QuaySettings::self()->save();
  }

  IconStore icons;
  KWinEffects kwin;
  Trash trash;
  Presets presets(&kwin);
  QQuickView view;
  view.setColor(Qt::transparent);
  view.setResizeMode(QQuickView::SizeRootObjectToView);
  view.setTitle("Quay");
  view.engine()->addImageProvider("icon", new IconProvider(&icons));

  // Keep a copy of how things were before presets existed, so they're one click away.
  if (!QUAY_DEV_BUILD && !QDir(presets.userFolder()).exists()) {
    presets.saveCurrent("My Quay", "Your dock exactly as you had tuned it on 27 November 2026.");
  }

  // Acrylic notification popups fade out through Quay's own KWin effect (kwin/quaynotify,
  // installed by deploy.sh): keep it on and tell it the fade time.
  if (!QUAY_DEV_BUILD) {
    if (!kwin.effectEnabled("quaynotify", false)) kwin.setEffectEnabled("quaynotify", true);
    auto syncFade = [&kwin] {
      kwin.setValue("Effect-quaynotify", "FadeMs", QuaySettings::notificationFadeMs(), "quaynotify");
    };
    syncFade();
    QObject::connect(QuaySettings::self(), &QuaySettings::NotificationFadeMsChanged, &app, syncFade);
  }

  Bridge bridge(&view, &icons, &kwin, &presets, &trash);
  view.rootContext()->setContextProperty("bridge", &bridge);
  view.rootContext()->setContextProperty("settings", QuaySettings::self());
  view.rootContext()->setContextProperty("presets", &presets);
  GlobalMenu globalMenu;
  // Only the real dock provides the registrar (the dev build would just fail to own it).
  MenuRegistrar* registrar = QUAY_DEV_BUILD ? nullptr : new MenuRegistrar(&app);

  // Meta opens Launchpad: Quay's own global shortcut, so it shows (and can be changed) in
  // System Settings → Shortcuts → Quay. Plasma's app launcher held Meta, but with no panels
  // there's no launcher left for it to open, so Quay takes it once (Alt+F1 stays Plasma's).
  if (!QUAY_DEV_BUILD) {
    auto* launchpadAction = new QAction(QStringLiteral("Open Launchpad"), &app);
    launchpadAction->setObjectName(QStringLiteral("launchpad"));
    launchpadAction->setProperty("componentName", QStringLiteral("quay"));
    launchpadAction->setProperty("componentDisplayName", QStringLiteral("Quay"));
    const QKeySequence meta(Qt::Key_Meta);
    if (!QuaySettings::tookMetaKey()) {
      KGlobalAccel::stealShortcutSystemwide(meta);
      KGlobalAccel::self()->setShortcut(launchpadAction, {meta}, KGlobalAccel::NoAutoloading);
      QuaySettings::setTookMetaKey(true);
      QuaySettings::self()->save();
    }
    KGlobalAccel::self()->setDefaultShortcut(launchpadAction, {meta});
    KGlobalAccel::self()->setShortcut(launchpadAction, {meta});  // loads the user's choice
    QObject::connect(launchpadAction, &QAction::triggered, &bridge, [&bridge] { bridge.command("launchpad"); });
  }
  Q_UNUSED(registrar);
  view.rootContext()->setContextProperty("globalMenu", &globalMenu);
  Tray tray(&icons, &globalMenu);
  view.rootContext()->setContextProperty("tray", &tray);
  Controls controls;
  view.rootContext()->setContextProperty("controls", &controls);
  Bluetooth bluetooth;
  view.rootContext()->setContextProperty("bluetooth", &bluetooth);

  auto* layer = LayerShellQt::Window::get(&view);
  layer->setScope("dock");  // KWin treats "dock" as a panel: Show Desktop leaves it alone
  layer->setLayer(LayerShellQt::Window::LayerTop);
  layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
  layer->setActivateOnShow(false);
  layer->setExclusiveZone(0);

  // The surface spans the whole edge (so the dock can sit anywhere along it and reveal from
  // anywhere on it); Dock.qml centres the dock and keeps input to the dock itself. Its
  // thickness and reserved space come from Dock.qml.
  auto place = [&] {
    const QString edge = QuaySettings::edge();
    QScreen* screen = view.screen() ? view.screen() : QGuiApplication::primaryScreen();
    const QSize screenSize = screen->size();
    const int thickness = qMax(1, int(std::ceil(bridge.thickness())));
    LayerShellQt::Window::Anchors anchors;
    if (edge == "bottom") {
      anchors = {LayerShellQt::Window::AnchorBottom, LayerShellQt::Window::AnchorLeft,
                 LayerShellQt::Window::AnchorRight};
      layer->setDesiredSize(QSize(0, thickness));
      view.resize(screenSize.width(), thickness);
    } else {
      anchors = {edge == "right" ? LayerShellQt::Window::AnchorRight : LayerShellQt::Window::AnchorLeft,
                 LayerShellQt::Window::AnchorTop, LayerShellQt::Window::AnchorBottom};
      layer->setDesiredSize(QSize(thickness, 0));
      view.resize(thickness, screenSize.height());
    }
    layer->setAnchors(anchors);
    layer->setMargins({});
    const bool reserve = QuaySettings::reserveSpace() && QuaySettings::autoHide() == "off";
    layer->setExclusiveZone(reserve ? int(std::ceil(bridge.restBand())) : 0);
  };
  QObject::connect(QuaySettings::self(), &QuaySettings::EdgeChanged, &app, place);
  QObject::connect(QuaySettings::self(), &QuaySettings::ReserveSpaceChanged, &app, place);
  QObject::connect(QuaySettings::self(), &QuaySettings::AutoHideChanged, &app, place);
  QObject::connect(&bridge, &Bridge::dockMetricsChanged, &app, place);

  const QUrl qmlUrl(QStringLiteral(QUAY_QML_URL "/Dock.qml"));
  view.setSource(qmlUrl);
  if (view.status() == QQuickView::Error) {
    return 1;
  }
  // The dock's screen: KDE's main screen unless you pick another (Settings → Size & Position).
  // It always ends up shown: this also maps the dock again after KWin closed it.
  auto chooseDockScreen = [&] {
    QScreen* target = screenFor(QuaySettings::dockScreen());
    if (target == view.screen() && view.isVisible()) return;
    if (view.isVisible()) view.hide();  // a layer surface picks its screen when it's mapped
    layer->setScreen(target);
    view.setScreen(target);
    place();
    view.show();
  };
  chooseDockScreen();
  surfaces::keepMapped(&view, "dock", chooseDockScreen);
  QObject::connect(QuaySettings::self(), &QuaySettings::DockScreenChanged, &app, chooseDockScreen);
  // Follow the size of whichever screen the dock is on now.
  QMetaObject::Connection screenGeometry;
  auto followScreen = [&] {
    QObject::disconnect(screenGeometry);
    if (view.screen()) screenGeometry = QObject::connect(view.screen(), &QScreen::geometryChanged, &app, place);
  };
  followScreen();
  QObject::connect(&view, &QWindow::screenChanged, &app, followScreen);

  SettingsSync sync(configName);

  // Rounded screen corners (the real dock only: the dev build would draw a second set).
  ScreenCorners* corners = QUAY_DEV_BUILD ? nullptr : new ScreenCorners(&app);
  Q_UNUSED(corners);
  // Window zones (the real dock only, unless QUAY_DEV_ZONES is set for testing).
  Zones* zones = (!QUAY_DEV_BUILD || qEnvironmentVariableIsSet("QUAY_DEV_ZONES")) ? new Zones(view.engine(), &app) : nullptr;
  view.rootContext()->setContextProperty("zones", zones);

  // Quay's top bar: its own layer surface along the top edge, created when switched on.
  QQuickView* barView = nullptr;
  std::function<void()> rebuildBar;
  auto placeBar = [&] {
    if (!barView) return;
    auto* l = LayerShellQt::Window::get(barView);
    const int h = QuaySettings::barHeight();
    l->setAnchors({LayerShellQt::Window::AnchorTop, LayerShellQt::Window::AnchorLeft,
                   LayerShellQt::Window::AnchorRight});
    l->setDesiredSize(QSize(0, h));
    // Space is kept clear only for a bar that never hides: while it hides, maximized windows
    // take the full height and it slides over them when it shows.
    l->setExclusiveZone(QuaySettings::barAutoHide() == "off" && QuaySettings::barReserveSpace() ? h : 0);
    QScreen* screen = barView->screen() ? barView->screen() : QGuiApplication::primaryScreen();
    barView->resize(screen->size().width(), h);
  };
  auto updateBar = [&] {
    if (QuaySettings::barEnabled() && !barView) {
      barView = new QQuickView(view.engine(), nullptr);
      barView->setColor(Qt::transparent);
      barView->setResizeMode(QQuickView::SizeRootObjectToView);
      barView->setTitle("Quay Bar");
      auto* l = LayerShellQt::Window::get(barView);
      l->setScope("dock");
      l->setLayer(LayerShellQt::Window::LayerTop);
      l->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
      l->setActivateOnShow(false);
      QScreen* target = screenFor(QuaySettings::barScreen());
      l->setScreen(target);
      barView->setScreen(target);
      placeBar();
      barView->setSource(QUrl(QStringLiteral(QUAY_QML_URL "/Bar.qml")));
      barView->show();
      surfaces::keepMapped(barView, "top bar", [&, bar = barView] {
        if (bar == barView && QuaySettings::barEnabled()) rebuildBar();
      });
    } else if (!QuaySettings::barEnabled() && barView) {
      barView->deleteLater();
      barView = nullptr;
    }
  };
  QObject::connect(QuaySettings::self(), &QuaySettings::BarEnabledChanged, &app, updateBar);
  // Moving the bar: simplest is to make it again on the new screen.
  rebuildBar = [&] {
    if (!barView) return;
    barView->deleteLater();
    barView = nullptr;
    QTimer::singleShot(100, &app, updateBar);
  };
  QObject::connect(QuaySettings::self(), &QuaySettings::BarScreenChanged, &app, rebuildBar);
  // Screens plugged in or out, or a new main screen: put everything where it belongs.
  auto screensChanged = [&, chooseDockScreen, rebuildBar] {
    QTimer::singleShot(500, &app, [&, chooseDockScreen, rebuildBar] {
      chooseDockScreen();
      if (barView && barView->screen() != screenFor(QuaySettings::barScreen())) rebuildBar();
    });
  };
  QObject::connect(qApp, &QGuiApplication::screenAdded, &app, screensChanged);
  QObject::connect(qApp, &QGuiApplication::screenRemoved, &app, screensChanged);
  QObject::connect(qApp, &QGuiApplication::primaryScreenChanged, &app, screensChanged);
  QObject::connect(QuaySettings::self(), &QuaySettings::BarHeightChanged, &app, placeBar);
  QObject::connect(QuaySettings::self(), &QuaySettings::BarAutoHideChanged, &app, placeBar);
  QObject::connect(QuaySettings::self(), &QuaySettings::BarReserveSpaceChanged, &app, placeBar);
  updateBar();

  // Live reload in dev builds: save any QML file and the dock rebuilds itself.
  QFileSystemWatcher watcher;
  if (QUAY_DEV_BUILD) {
    const QString dir = QStringLiteral(QUAY_QML_DIR);
    auto watchAll = [&watcher, dir] {
      for (const auto& f : QDir(dir).entryList({"*.qml", "*.js"}, QDir::Files)) {
        if (!watcher.files().contains(dir + '/' + f)) watcher.addPath(dir + '/' + f);
      }
    };
    watchAll();
    watcher.addPath(dir);
    auto reload = [&, watchAll] {
      static QTimer* pending = nullptr;
      if (!pending) {
        pending = new QTimer(&app);
        pending->setSingleShot(true);
        pending->setInterval(250);
        QObject::connect(pending, &QTimer::timeout, &app, [&, watchAll] {
          watchAll();  // editors often replace files
          // Drop the old dock first: the cache keeps whatever live objects still use.
          view.setSource(QUrl());
          view.engine()->clearComponentCache();
          view.setSource(qmlUrl);
          std::fprintf(stderr, "quay: reloaded QML (%s)\n",
                       view.status() == QQuickView::Error ? "with errors" : "ok");
        });
      }
      pending->start();
    };
    QObject::connect(&watcher, &QFileSystemWatcher::fileChanged, &app, reload);
    QObject::connect(&watcher, &QFileSystemWatcher::directoryChanged, &app, reload);
  }

  // Frame counter for dev builds: prints frames per second whenever the dock is drawing.
  int frames = 0;
  QTimer fpsTimer;
  if (QUAY_DEV_BUILD && qEnvironmentVariableIsSet("QUAY_FPS")) {
    QObject::connect(&view, &QQuickWindow::frameSwapped, &app, [&] { ++frames; });
    QObject::connect(&fpsTimer, &QTimer::timeout, &app, [&] {
      if (frames > 0) std::fprintf(stderr, "quay: %d frames/s\n", frames);
      frames = 0;
    });
    fpsTimer.start(1000);
  }

  DBusApi api(&bridge, &presets, &view);
  api.setZones(zones);
  bus.registerObject("/Quay", &api, QDBusConnection::ExportScriptableSlots);
  bus.registerService(kServiceName);

  // The notification service. Dev builds leave it to the installed Quay unless
  // QUAY_DEV_NOTIFICATIONS is set. If another service holds the name (a Plasma panel with the
  // notifications applet), Quay takes over whenever that one goes away.
  QDBusServiceWatcher notificationWatcher(QStringLiteral("org.freedesktop.Notifications"), bus,
                                          QDBusServiceWatcher::WatchForUnregistration);
  if (!QUAY_DEV_BUILD || qEnvironmentVariableIsSet("QUAY_DEV_NOTIFICATIONS")) {
    startNotificationServer();
    QObject::connect(&notificationWatcher, &QDBusServiceWatcher::serviceUnregistered, &app,
                     [&app] { QTimer::singleShot(500, &app, [] { startNotificationServer(); }); });
  }

  if (app.arguments().contains("--settings")) {
    QTimer::singleShot(300, &bridge, [&bridge] { bridge.showSettings(); });
  }

  return app.exec();
}

#include "main.moc"
