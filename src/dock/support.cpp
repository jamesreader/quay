#include "support.h"

#include <QCollator>
#include <QColor>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QGuiApplication>
#include <QJsonArray>
#include <QScreen>
#include <climits>
#include <QJsonDocument>
#include <QMessageBox>
#include <QPushButton>
#include <QMetaProperty>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTextStream>
#include <QUrl>

#include <KConfig>
#include <KConfigGroup>
#include <KConfigSkeleton>

#include <algorithm>
#include <cmath>

#include "kwineffects.h"
#include "quaysettings.h"

// ---- Desktop files --------------------------------------------------------------------

namespace {

QStringList applicationDirs() {
  QStringList dirs;
  for (const auto& dataDir : QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation)) {
    const QString dir = dataDir + "/applications";
    if (QFileInfo(dir).isDir() && !dirs.contains(dir)) dirs << dir;
  }
  return dirs;
}

DesktopEntry parseDesktopFile(const QString& path) {
  DesktopEntry entry;
  QFile f(path);
  if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) return entry;
  entry.path = path;
  entry.id = QFileInfo(path).fileName().chopped(8);
  entry.icon = "application-x-executable";
  QStringList actionOrder;
  QHash<QString, DesktopAction> actions;
  QString group;
  QTextStream in(&f);
  while (!in.atEnd()) {
    const QString line = in.readLine().trimmed();
    if (line.startsWith('[')) {
      group = line.mid(1, line.size() - 2);
      continue;
    }
    const int eq = line.indexOf('=');
    if (eq <= 0 || line.startsWith('#')) continue;
    const QString key = line.left(eq).trimmed();
    const QString value = line.mid(eq + 1).trimmed();
    if (group == "Desktop Entry") {
      if (key == "Name") entry.name = value;
      else if (key == "GenericName") entry.genericName = value;
      else if (key == "Comment") entry.comment = value;
      else if (key == "Icon") entry.icon = value;
      else if (key == "Exec") entry.exec = value;
      else if (key == "TryExec") entry.tryExec = value;
      else if (key == "Keywords") entry.keywords = value;
      else if (key == "Categories") entry.categories = value;
      else if (key == "NoDisplay") entry.noDisplay = value.compare("true", Qt::CaseInsensitive) == 0;
      else if (key == "Hidden") entry.hidden = value.compare("true", Qt::CaseInsensitive) == 0;
      else if (key == "Type") entry.application = value == "Application";
      else if (key == "OnlyShowIn") entry.onlyShowIn = value.split(';', Qt::SkipEmptyParts);
      else if (key == "NotShowIn") entry.notShowIn = value.split(';', Qt::SkipEmptyParts);
      else if (key == "Actions") actionOrder = value.split(';', Qt::SkipEmptyParts);
    } else if (group.startsWith("Desktop Action ")) {
      DesktopAction& action = actions[group.mid(15)];
      if (key == "Name") action.name = value;
      else if (key == "Icon") action.icon = value;
      else if (key == "Exec") action.exec = value;
    }
  }
  if (entry.name.isEmpty()) entry.name = entry.id;
  for (const auto& name : actionOrder) {
    if (actions.contains(name) && !actions[name].exec.isEmpty()) entry.actions << actions[name];
  }
  return entry;
}

// Lower-cased file name → path, for every .desktop file; earlier folders win, as in XDG.
QHash<QString, QString> desktopIndex() {
  QHash<QString, QString> index;
  for (const auto& dir : applicationDirs()) {
    const auto files = QDir(dir).entryList({"*.desktop"}, QDir::Files);
    for (const auto& file : files) {
      const QString key = file.toLower();
      if (!index.contains(key)) index.insert(key, dir + '/' + file);
    }
  }
  return index;
}

}  // namespace

bool DesktopEntry::isShown() const {
  if (!application || noDisplay || hidden || exec.isEmpty()) return false;
  if (!onlyShowIn.isEmpty() && !onlyShowIn.contains("KDE")) return false;
  if (notShowIn.contains("KDE")) return false;
  if (!tryExec.isEmpty()) {
    if (QFileInfo(tryExec).isAbsolute() ? !QFileInfo(tryExec).isExecutable()
                                         : QStandardPaths::findExecutable(tryExec).isEmpty()) {
      return false;
    }
  }
  return true;
}

DesktopEntry findDesktopEntry(const QString& id) {
  QString want = id.trimmed();
  if (want.endsWith(".desktop", Qt::CaseInsensitive)) want.chop(8);
  const auto index = desktopIndex();
  const QString path = index.value(want.toLower() + ".desktop");
  return path.isEmpty() ? DesktopEntry{} : parseDesktopFile(path);
}

QList<DesktopEntry> allApplications() {
  QList<DesktopEntry> apps;
  const auto index = desktopIndex();
  for (auto it = index.begin(); it != index.end(); ++it) {
    DesktopEntry entry = parseDesktopFile(it.value());
    if (entry.isShown()) apps << entry;
  }
  QCollator collator;
  collator.setCaseSensitivity(Qt::CaseInsensitive);
  collator.setNumericMode(true);
  std::sort(apps.begin(), apps.end(), [&](const DesktopEntry& a, const DesktopEntry& b) {
    return collator.compare(a.name, b.name) < 0;
  });
  return apps;
}

void runExec(const QString& exec) {
  QStringList parts = QProcess::splitCommand(exec);
  parts.erase(std::remove_if(parts.begin(), parts.end(),
                             [](const QString& p) { return p.size() == 2 && p[0] == '%'; }),
              parts.end());
  if (!parts.isEmpty()) QProcess::startDetached(parts.takeFirst(), parts, QDir::homePath());
}

QString desktopIdFromUrl(const QString& url) {
  QString s = url.mid(url.lastIndexOf('/') + 1);
  if (s.startsWith("applications:")) s = s.mid(13);
  const int q = s.indexOf('?');
  if (q >= 0) s = s.left(q);
  if (s.endsWith(".desktop")) s.chop(8);
  return s;
}

QString expandPath(const QString& path) {
  if (path == "~") return QDir::homePath();
  if (path.startsWith("~/")) return QDir::homePath() + path.mid(1);
  return path;
}

QString folderIcon(const QString& path) {
  const QString p = QDir::cleanPath(expandPath(path));
  if (p == QDir::homePath()) return "user-home";
  const QList<QPair<QStandardPaths::StandardLocation, QString>> known = {
      {QStandardPaths::DownloadLocation, "folder-download"},
      {QStandardPaths::DocumentsLocation, "folder-documents"},
      {QStandardPaths::PicturesLocation, "folder-pictures"},
      {QStandardPaths::MusicLocation, "folder-music"},
      {QStandardPaths::MoviesLocation, "folder-videos"},
      {QStandardPaths::DesktopLocation, "user-desktop"},
  };
  for (const auto& [location, icon] : known) {
    if (QDir::cleanPath(QStandardPaths::writableLocation(location)) == p) return icon;
  }
  return "folder";
}

QString folderName(const QString& path) {
  const QString p = QDir::cleanPath(expandPath(path));
  if (p == QDir::homePath()) return "Home";
  if (p == "/") return "Root";
  return QFileInfo(p).fileName();
}

// ---- System actions -------------------------------------------------------------------

const QList<SystemAction>& systemActions() {
  static const QList<SystemAction> actions = {
      {"launchpad", "Launchpad", "view-app-grid-symbolic"},
      {"showdesktop", "Show Desktop", "user-desktop"},
      {"overview", "Overview", "view-app-grid-symbolic"},
      {"windows", "Present Windows", "preferences-system-windows-effect-presentwindows"},
      {"launcher", "App Launcher", "start-here-kde"},
      {"search", "Search", "system-search"},
      {"lock", "Lock Screen", "system-lock-screen"},
      {"sleep", "Sleep", "system-suspend"},
      {"logout", "Log Out…", "system-log-out"},
      {"restart", "Restart…", "system-reboot"},
      {"shutdown", "Shut Down…", "system-shutdown"},
  };
  return actions;
}

const SystemAction* findSystemAction(const QString& id) {
  for (const auto& action : systemActions()) {
    if (action.id == id) return &action;
  }
  return nullptr;
}

namespace {
void callSession(const QString& service, const QString& path, const QString& interface,
                 const QString& method, const QVariantList& args = {}) {
  auto message = QDBusMessage::createMethodCall(service, path, interface, method);
  message.setArguments(args);
  QDBusConnection::sessionBus().asyncCall(message);
}
void kwinShortcut(const QString& name) {
  callSession("org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component",
              "invokeShortcut", {name});
}
}  // namespace

void runSystemAction(const QString& id) {
  if (id == "launchpad") {
    callSession(QUAY_DEV_BUILD ? "org.kde.Quay.Dev" : "org.kde.Quay", "/Quay", "org.kde.Quay", "ToggleLaunchpad");
  } else if (id == "showdesktop") {
    kwinShortcut("Show Desktop");
  } else if (id == "overview") {
    kwinShortcut("Overview");
  } else if (id == "windows") {
    kwinShortcut("Expose");
  } else if (id == "launcher") {
    callSession("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "activateLauncherMenu");
  } else if (id == "search") {
    callSession("org.kde.krunner", "/App", "org.kde.krunner.App", "display");
  } else if (id == "lock") {
    callSession("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.ScreenSaver", "Lock");
  } else if (id == "sleep") {
    auto message = QDBusMessage::createMethodCall("org.freedesktop.login1", "/org/freedesktop/login1",
                                                  "org.freedesktop.login1.Manager", "Suspend");
    message << true;
    QDBusConnection::systemBus().asyncCall(message);
  } else if (id == "logout") {
    callSession("org.kde.LogoutPrompt", "/LogoutPrompt", "org.kde.LogoutPrompt", "promptLogout");
  } else if (id == "restart") {
    callSession("org.kde.LogoutPrompt", "/LogoutPrompt", "org.kde.LogoutPrompt", "promptReboot");
  } else if (id == "shutdown") {
    callSession("org.kde.LogoutPrompt", "/LogoutPrompt", "org.kde.LogoutPrompt", "promptShutDown");
  }
}

// ---- The dock's item list -------------------------------------------------------------

QStringList widgetIds() { return {"calendar", "weather", "trash"}; }

QVariantList resolveItems(const QStringList& raw) {
  static const QHash<QString, QPair<QString, QString>> widgets = {
      {"calendar", {"Calendar", "view-calendar"}},
      {"weather", {"Weather", "weather-few-clouds"}},
      {"trash", {"Trash", "user-trash"}},
  };
  const auto index = desktopIndex();
  QVariantList items;
  QHash<QString, int> seen;  // makes repeated keys unique: "sep#1", "sep#2", …
  auto unique = [&](const QString& base) {
    const int n = ++seen[base];
    return n == 1 && !base.startsWith("sep") && !base.startsWith("space") ? base
                                                                          : base + '#' + QString::number(n);
  };
  for (int i = 0; i < raw.size(); ++i) {
    const QString entry = raw[i].trimmed();
    QVariantMap item{{"index", i}, {"raw", entry}};
    if (entry.isEmpty()) continue;
    if (entry == "|") {
      item["type"] = "separator";
      item["key"] = unique("sep");
      item["name"] = "Separator";
    } else if (entry == "space") {
      item["type"] = "space";
      item["key"] = unique("space");
      item["name"] = "Blank Space";
    } else if (entry == "@running") {
      if (seen.contains("@running")) continue;
      seen["@running"] = 1;
      item["type"] = "running";
      item["key"] = "@running";
      item["name"] = "Open Apps";
    } else if (entry.startsWith("quay:")) {
      const QString id = entry.mid(5);
      if (!widgets.contains(id)) {
        item["type"] = "missing";
        item["key"] = unique(entry);
        item["name"] = entry;
        item["icon"] = "dialog-question";
      } else {
        item["type"] = "widget";
        item["id"] = id;
        item["key"] = unique(entry);
        item["name"] = widgets[id].first;
        item["icon"] = widgets[id].second;
      }
    } else if (entry.startsWith("system:")) {
      const auto* action = findSystemAction(entry.mid(7));
      item["type"] = action ? "system" : "missing";
      item["id"] = entry.mid(7);
      item["key"] = unique(entry);
      item["name"] = action ? action->name : entry;
      item["icon"] = action ? action->icon : "dialog-question";
    } else if (entry.startsWith("drawer:")) {
      item["type"] = "drawer";
      item["id"] = entry.mid(7);
      item["key"] = unique(entry);
      item["name"] = entry.mid(7);
      item["icon"] = "folder-open";
    } else if (entry.startsWith("folder:")) {
      const QString path = QDir::cleanPath(expandPath(entry.mid(7)));
      item["type"] = "folder";
      item["id"] = path;
      item["key"] = unique("folder:" + path);
      item["name"] = folderName(path);
      item["icon"] = folderIcon(path);
      item["url"] = QUrl::fromLocalFile(path).toString();
    } else {
      QString id = entry;
      if (id.endsWith(".desktop", Qt::CaseInsensitive)) id.chop(8);
      const QString path = index.value(id.toLower() + ".desktop");
      if (path.isEmpty()) {
        item["type"] = "missing";
        item["id"] = id;
        item["key"] = unique("missing:" + id.toLower());
        item["name"] = id;
        item["icon"] = "dialog-question";
      } else {
        const DesktopEntry desktop = parseDesktopFile(path);
        const QString file = QFileInfo(path).fileName().toLower();
        item["type"] = "app";
        item["id"] = id;
        item["key"] = file;  // matches the dock's key for this app's task (see Dock.qml)
        item["name"] = desktop.name;
        item["icon"] = desktop.icon;
        item["url"] = QUrl::fromLocalFile(path).toString();
        // The same app twice: only the first one becomes a launcher.
        if (++seen[file] > 1) continue;
      }
    }
    items << item;
  }
  return items;
}

// ---- Screens --------------------------------------------------------------------------

QString mainScreenName() {
  QProcess p;
  p.start("kscreen-doctor", {"-j"});
  if (!p.waitForFinished(1500)) return {};
  const QJsonArray outputs = QJsonDocument::fromJson(p.readAllStandardOutput()).object()["outputs"].toArray();
  QString best;
  int bestPriority = INT_MAX;
  for (const auto& v : outputs) {
    const QJsonObject o = v.toObject();
    if (!o["enabled"].toBool()) continue;
    const int priority = o["priority"].toInt(INT_MAX);
    if (priority < bestPriority) {
      bestPriority = priority;
      best = o["name"].toString();
    }
  }
  return best;
}

QScreen* screenFor(const QString& setting) {
  const QString name = setting.isEmpty() || setting == "primary" ? mainScreenName() : setting;
  for (QScreen* s : QGuiApplication::screens()) {
    if (s->name() == name) return s;
  }
  return QGuiApplication::primaryScreen();
}

// ---- Trash ----------------------------------------------------------------------------

Trash::Trash(QObject* parent) : QObject(parent) {
  root_ = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/Trash";
  connect(&watcher_, &QFileSystemWatcher::directoryChanged, this, [this] {
    recount();
    watch();
  });
  poll_.setInterval(15000);  // in case a change is missed (another disk's trash, a new folder)
  connect(&poll_, &QTimer::timeout, this, &Trash::recount);
  poll_.start();
  watch();
  recount();
}

void Trash::watch() {
  for (const QString& dir : {root_, root_ + "/files", QFileInfo(root_).path()}) {
    if (QFileInfo(dir).isDir() && !watcher_.directories().contains(dir)) watcher_.addPath(dir);
  }
}

void Trash::recount() {
  const int n = QDir(root_ + "/files")
                    .entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System)
                    .size();
  if (n != count_) {
    count_ = n;
    emit changed();
  }
}

void Trash::open() {
  if (!QProcess::startDetached("kde-open", {"trash:/"})) {
    QProcess::startDetached("xdg-open", {"trash:/"});
  }
}

bool Trash::empty(bool ask) {
  recount();
  auto doEmpty = [this] {
    QProcess::startDetached("ktrash6", {"--empty"});
    emit emptied();
    QTimer::singleShot(400, this, &Trash::recount);
    QTimer::singleShot(2000, this, &Trash::recount);
  };
  if (!ask) {
    doEmpty();
    return true;
  }
  auto* box = new QMessageBox(QMessageBox::Warning, "Empty Trash",
                              count_ == 1 ? QString("Permanently delete the item in the Trash?")
                                          : QString("Permanently delete the %1 items in the Trash?")
                                                .arg(count_),
                              QMessageBox::Cancel);
  box->setInformativeText("You can't undo this.");
  auto* emptyButton = box->addButton("Empty Trash", QMessageBox::DestructiveRole);
  emptyButton->setIcon(QIcon::fromTheme("trash-empty"));
  box->setDefaultButton(QMessageBox::Cancel);
  box->setAttribute(Qt::WA_DeleteOnClose);
  connect(box, &QMessageBox::buttonClicked, this, [emptyButton, doEmpty](QAbstractButton* b) {
    if (b == emptyButton) doEmpty();
  });
  box->open();
  return true;
}

void Trash::trash(const QStringList& urls) {
  QStringList local;
  for (const auto& u : urls) {
    const QUrl url(u);
    if (url.isLocalFile()) {
      local << url.toLocalFile();
    } else if (url.isValid()) {
      QProcess::startDetached("kioclient", {"move", url.toString(), "trash:/"});
    }
  }
  if (!local.isEmpty()) QProcess::startDetached("gio", QStringList{"trash"} + local);
  QTimer::singleShot(500, this, &Trash::recount);
}

// ---- Presets --------------------------------------------------------------------------

QStringList presetQuayKeys() {
  return {
      // Dock (size and magnification; never the edge or what's pinned)
      "IconSize", "ZoomSize", "ZoomReach", "Spacing", "Padding", "EdgeGap", "IndicatorEdgeGap",
      // Behaviour
      "RestOpacity", "FadeInMs", "LingerMs", "FadeOutMs", "ShowTooltips", "TooltipFadeMs",
      "PopupDelayMs", "RearrangeMs", "ClickDarken",
      // Auto-hide
      "AutoHide", "ShowDelayMs", "HideDelayMs", "SlideInMs", "SlideInCurve", "SlideOutMs",
      "SlideOutCurve", "HideStyle", "RevealZone", "EdgeTriggerPx", "RevealOnAttention",
      // Animation
      "ZoomInMs", "ZoomInCurve", "ZoomOutMs", "ZoomOutCurve", "BounceHeight", "BounceUpMs",
      "BounceDownMs", "LaunchBounces", "LaunchTimeoutMs",
      // Look
      "Background", "BackgroundColor", "BackgroundRadius", "Reflection", "ReflectionOpacity",
      "DotSize", "DotColor", "IndicatorStyle", "ActiveIndicator", "ActiveColor", "AutoSeparator",
      "SeparatorWidth", "SeparatorColor", "LabelStyle",
  };
}

namespace {

QString propertyName(const QString& key) { return key.left(1).toLower() + key.mid(1); }

QJsonValue toJson(const QVariant& v) {
  if (v.typeId() == QMetaType::QColor) return v.value<QColor>().name(QColor::HexArgb);
  return QJsonValue::fromVariant(v);
}

bool sameValue(const QVariant& current, const QJsonValue& wanted) {
  if (current.typeId() == QMetaType::QColor) {
    return QColor::fromString(wanted.toString()) == current.value<QColor>();
  }
  if (current.typeId() == QMetaType::Bool) return current.toBool() == wanted.toBool();
  if (current.typeId() == QMetaType::QString) return current.toString() == wanted.toString();
  return std::abs(current.toDouble() - wanted.toDouble()) < 1e-6;
}

QString slug(const QString& name) {
  QString s = name.toLower();
  s.replace(QRegularExpression("[^a-z0-9]+"), "-");
  while (s.startsWith('-')) s.remove(0, 1);
  while (s.endsWith('-')) s.chop(1);
  return s.isEmpty() ? QString("preset") : s;
}

// KWin effect settings a preset covers, with the effect's own defaults.
const QList<std::tuple<QString, QString, QVariant>>& kwinPresetKeys() {
  static const QList<std::tuple<QString, QString, QVariant>> keys = {
      {"Effect-blurout", "CloseDuration", 380},     {"Effect-blurout", "OpenDuration", 320},
      {"Effect-blurout", "CloseBlurRadius", 28},    {"Effect-blurout", "OpenBlurRadius", 28},
      {"Effect-blurout", "CloseScale", 1.04},       {"Effect-blurout", "OpenScale", 1.04},
      {"Effect-blurout", "CloseCurve", "Linear"},   {"Effect-blurout", "OpenCurve", "Linear"},
      {"Effect-blurout", "CloseFadeStart", 0.2},    {"Effect-blurout", "OpenFadeStart", 0.2},
      {"Effect-blurout", "Glow", 0.0},              {"Effect-blurout", "AnimateOpen", true},
      {"Effect-blurout", "CloseStyle", "blur"},     {"Effect-blurout", "OpenStyle", "blur"},
      {"Effect-magiclamp", "AnimationDuration", 250},
  };
  return keys;
}

QString effectIdForGroup(const QString& group) {
  return group.startsWith("Effect-") ? group.mid(7) : QString();
}

}  // namespace

// Domain "desktop": how the whole desktop looks, through KDE's own settings and tools.
//   ColorScheme, IconTheme, CursorTheme, PlasmaTheme: names as KDE lists them
//   Decoration: "library/theme" (e.g. "org.kde.breeze/Breeze")
//   ButtonsOnLeft, ButtonsOnRight: KWin's title-bar button codes (X close, I minimize,
//   A maximize, M menu, S all desktops, F keep above, H help)
namespace {
struct DesktopKey {
  const char* name;
  const char* file;
  const char* group;
  const char* key;
  const char* fallback;
};
const QList<DesktopKey>& desktopKeys() {
  static const QList<DesktopKey> keys = {
      {"ColorScheme", "kdeglobals", "General", "ColorScheme", "BreezeLight"},
      {"IconTheme", "kdeglobals", "Icons", "Theme", "breeze"},
      {"CursorTheme", "kcminputrc", "Mouse", "cursorTheme", "breeze_cursors"},
      {"PlasmaTheme", "plasmarc", "Theme", "name", "default"},
      {"ButtonsOnLeft", "kwinrc", "org.kde.kdecoration2", "ButtonsOnLeft", "MS"},
      {"ButtonsOnRight", "kwinrc", "org.kde.kdecoration2", "ButtonsOnRight", "HIAX"},
  };
  return keys;
}
QString desktopValue(const DesktopKey& k) {
  KConfig config(k.file, KConfig::NoGlobals);
  return config.group(QString(k.group)).readEntry(k.key, QString(k.fallback));
}
QString decorationValue() {
  KConfig config("kwinrc", KConfig::NoGlobals);
  const KConfigGroup g = config.group(QStringLiteral("org.kde.kdecoration2"));
  return g.readEntry("library", QString("org.kde.breeze")) + '/' + g.readEntry("theme", QString("Breeze"));
}
void applyDesktop(const QJsonObject& o) {
  bool kwin = false;
  for (auto it = o.begin(); it != o.end(); ++it) {
    const QString value = it.value().toString();
    if (it.key() == "ColorScheme") {
      QProcess::startDetached("plasma-apply-colorscheme", {value});
    } else if (it.key() == "IconTheme") {
      QProcess::startDetached("/usr/lib/x86_64-linux-gnu/libexec/plasma-changeicons", {value});
    } else if (it.key() == "CursorTheme") {
      QProcess::startDetached("plasma-apply-cursortheme", {value});
    } else if (it.key() == "PlasmaTheme") {
      QProcess::startDetached("plasma-apply-desktoptheme", {value});
    } else if (it.key() == "Decoration") {
      KConfig config("kwinrc", KConfig::NoGlobals);
      KConfigGroup g = config.group(QStringLiteral("org.kde.kdecoration2"));
      g.writeEntry("library", value.section('/', 0, 0));
      g.writeEntry("theme", value.section('/', 1));
      config.sync();
      kwin = true;
    } else if (it.key() == "ButtonsOnLeft" || it.key() == "ButtonsOnRight") {
      KConfig config("kwinrc", KConfig::NoGlobals);
      config.group(QStringLiteral("org.kde.kdecoration2")).writeEntry(it.key(), value);
      config.sync();
      kwin = true;
    }
  }
  if (kwin) {
    QDBusConnection::sessionBus().asyncCall(
        QDBusMessage::createMethodCall("org.kde.KWin", "/KWin", "org.kde.KWin", "reconfigure"));
  }
}
}  // namespace

Presets::Presets(KWinEffects* kwin, QObject* parent) : QObject(parent), kwin_(kwin) {
  // Domain "quay": the dock's own feel and look.
  registerDomain({
      "quay", "Dock",
      [] {
        QJsonObject o;
        auto* s = QuaySettings::self();
        for (const auto& key : presetQuayKeys()) o[key] = toJson(s->property(qPrintable(propertyName(key))));
        return o;
      },
      [](const QJsonObject& o) {
        auto* s = QuaySettings::self();
        for (auto it = o.begin(); it != o.end(); ++it) {
          if (it.key() == "ZoomRatio") continue;
          const QByteArray name = propertyName(it.key()).toUtf8();
          const QVariant current = s->property(name.constData());
          if (!current.isValid()) continue;
          QVariant value = it.value().toVariant();
          if (current.typeId() == QMetaType::QColor) value = QColor::fromString(it.value().toString());
          value.convert(current.metaType());
          s->setProperty(name.constData(), value);
        }
        // Magnification as a multiple of whatever icon size you use.
        if (o.contains("ZoomRatio")) {
          s->setZoomSize(qBound(16, int(std::lround(s->iconSize() * o["ZoomRatio"].toDouble())), 320));
        }
      },
      [](const QJsonObject& o) {
        auto* s = QuaySettings::self();
        for (auto it = o.begin(); it != o.end(); ++it) {
          if (it.key() == "ZoomRatio") {
            if (s->zoomSize() != qBound(16, int(std::lround(s->iconSize() * it.value().toDouble())), 320)) {
              return false;
            }
            continue;
          }
          const QVariant current = s->property(qPrintable(propertyName(it.key())));
          if (current.isValid() && !sameValue(current, it.value())) return false;
        }
        return true;
      },
  });

  // Domain "desktop": colours, icons, cursors, Plasma style, window decoration and buttons.
  registerDomain({
      "desktop", "Desktop",
      [] {
        QJsonObject o;
        for (const auto& k : desktopKeys()) o[k.name] = desktopValue(k);
        o["Decoration"] = decorationValue();
        return o;
      },
      [](const QJsonObject& o) { applyDesktop(o); },
      [](const QJsonObject& o) {
        for (auto it = o.begin(); it != o.end(); ++it) {
          QString current;
          if (it.key() == "Decoration") {
            current = decorationValue();
          } else {
            for (const auto& k : desktopKeys()) {
              if (it.key() == k.name) current = desktopValue(k);
            }
          }
          if (current != it.value().toString()) return false;
        }
        return true;
      },
  });

  // Domain "kwin": the Blur Out and Magic Lamp window effects.
  registerDomain({
      "kwin", "Window effects",
      [this] {
        QJsonObject o;
        for (const auto& [group, key, fallback] : kwinPresetKeys()) {
          QJsonObject g = o[group].toObject();
          QVariant v = kwin_->value(group, key, fallback);
          // Older Blur Out settings had one radius for both directions.
          if (key.endsWith("BlurRadius")) v = kwin_->value(group, key, kwin_->value(group, "BlurRadius", fallback));
          g[key] = QJsonValue::fromVariant(v);
          o[group] = g;
        }
        return o;
      },
      [this](const QJsonObject& o) {
        for (auto g = o.begin(); g != o.end(); ++g) {
          const QJsonObject values = g.value().toObject();
          for (auto it = values.begin(); it != values.end(); ++it) {
            kwin_->setValue(g.key(), it.key(), it.value().toVariant(), effectIdForGroup(g.key()));
          }
        }
      },
      [this](const QJsonObject& o) {
        for (auto g = o.begin(); g != o.end(); ++g) {
          const QJsonObject values = g.value().toObject();
          for (auto it = values.begin(); it != values.end(); ++it) {
            QVariant fallback;
            for (const auto& [group, key, def] : kwinPresetKeys()) {
              if (group == g.key() && key == it.key()) fallback = def;
            }
            QVariant current = kwin_->value(g.key(), it.key(), fallback);
            if (it.key().endsWith("BlurRadius")) {
              current = kwin_->value(g.key(), it.key(), kwin_->value(g.key(), "BlurRadius", fallback));
            }
            if (!current.isValid()) return false;
            if (current.typeId() == QMetaType::QString || it.value().isString()) {
              if (current.toString() != it.value().toString()) return false;
            } else if (current.typeId() == QMetaType::Bool || it.value().isBool()) {
              if (current.toBool() != it.value().toBool()) return false;
            } else if (std::abs(current.toDouble() - it.value().toDouble()) > 1e-6) {
              return false;
            }
          }
        }
        return true;
      },
  });
}


void Presets::registerDomain(const Domain& domain) { domains_ << domain; }

QString Presets::userFolder() const {
  return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/quay/presets";
}

QList<QJsonObject> Presets::all() const {
  QList<QJsonObject> result;
  auto read = [&](const QString& dir, bool builtin) {
    QStringList files = QDir(dir).entryList({"*.json"}, QDir::Files, QDir::Name);
    QList<QJsonObject> found;
    for (const auto& file : files) {
      QFile f(dir + '/' + file);
      if (!f.open(QIODevice::ReadOnly)) continue;
      QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
      if (o.isEmpty()) continue;
      if (!o.contains("id")) o["id"] = file.chopped(5);
      o["builtin"] = builtin;
      found << o;
    }
    std::stable_sort(found.begin(), found.end(), [](const QJsonObject& a, const QJsonObject& b) {
      return a["order"].toInt(100) < b["order"].toInt(100);
    });
    result << found;
  };
  read(":/quay/presets", true);
  read(userFolder(), false);
  return result;
}

QJsonObject Presets::find(const QString& id) const {
  for (const auto& o : all()) {
    if (o["id"].toString() == id) return o;
  }
  return {};
}

QVariantList Presets::list() const {
  QVariantList out;
  for (const auto& o : all()) {
    QStringList domains;
    for (const auto& d : domains_) {
      if (o.contains(d.name)) domains << d.label;
    }
    bool current = true;
    for (const auto& d : domains_) {
      if (o.contains(d.name) && !d.matches(o[d.name].toObject())) current = false;
    }
    out << QVariantMap{{"id", o["id"].toString()},
                       {"current", current},
                       {"name", o["name"].toString()},
                       {"description", o["description"].toString()},
                       {"icon", o["icon"].toString()},
                       {"builtin", o["builtin"].toBool()},
                       {"domains", domains}};
  }
  return out;
}

void Presets::apply(const QString& id) {
  const QJsonObject preset = find(id);
  if (preset.isEmpty()) return;
  for (const auto& d : domains_) {
    if (preset.contains(d.name)) d.apply(preset[d.name].toObject());
  }
  emit applied(id);
  emit changed();
}

QString Presets::saveCurrent(const QString& name, const QString& description) {
  const QString trimmed = name.trimmed();
  if (trimmed.isEmpty()) return {};
  QString id = slug(trimmed);
  QDir().mkpath(userFolder());
  // Saving under an existing name of yours replaces it; never shadow a built-in.
  while (!find(id).isEmpty() && find(id)["builtin"].toBool()) id += "-mine";
  QJsonObject o{{"id", id}, {"name", trimmed}, {"description", description}};
  for (const auto& d : domains_) o[d.name] = d.capture();
  QFile f(userFolder() + '/' + id + ".json");
  if (!f.open(QIODevice::WriteOnly)) return {};
  f.write(QJsonDocument(o).toJson(QJsonDocument::Indented));
  f.close();
  emit changed();
  return id;
}

bool Presets::remove(const QString& id) {
  const QJsonObject o = find(id);
  if (o.isEmpty() || o["builtin"].toBool()) return false;
  const bool ok = QFile::remove(userFolder() + '/' + id + ".json");
  emit changed();
  return ok;
}

QString Presets::current() const {
  for (const auto& o : all()) {
    if (o.contains("desktop") && o["builtin"].toBool()) continue;  // desktop looks are tracked on their own
    bool all = true;
    bool any = false;
    for (const auto& d : domains_) {
      if (!o.contains(d.name)) continue;
      any = true;
      if (!d.matches(o[d.name].toObject())) {
        all = false;
        break;
      }
    }
    if (any && all) return o["id"].toString();
  }
  return {};
}
