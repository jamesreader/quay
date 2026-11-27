// Quay's non-UI plumbing: desktop files and the app catalog, the dock's item list,
// system actions, the trash, and presets.

#pragma once

#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class KWinEffects;

// ---- Desktop files --------------------------------------------------------------------

struct DesktopAction {
  QString name, icon, exec;
};

struct DesktopEntry {
  QString path, id, name, genericName, comment, icon, exec, keywords, categories, tryExec;
  QStringList onlyShowIn, notShowIn;
  bool noDisplay = false;
  bool hidden = false;
  bool application = true;
  QList<DesktopAction> actions;  // the app's own jump list, in the file's order

  bool isValid() const { return !path.isEmpty(); }
  // Whether a launcher on Plasma would list it.
  bool isShown() const;
};

// Finds <id>.desktop in the XDG application folders, ignoring case.
DesktopEntry findDesktopEntry(const QString& id);
// Every app a launcher would show, sorted by name. Cached; rescans when a folder changes.
QList<DesktopEntry> allApplications();
// Runs an Exec= line with its field codes (%u, %F, ...) removed.
void runExec(const QString& exec);
// "applications:org.kde.konsole.desktop" or "file:///…/org.kde.konsole.desktop" → "org.kde.konsole"
QString desktopIdFromUrl(const QString& url);
// "~/Downloads" → "/home/me/Downloads"
QString expandPath(const QString& path);
// The icon a folder gets: Downloads gets folder-download, home gets user-home, …
QString folderIcon(const QString& path);
QString folderName(const QString& path);

// ---- System actions ("system:lock" and friends) ---------------------------------------

struct SystemAction {
  QString id, name, icon;
};
const QList<SystemAction>& systemActions();
const SystemAction* findSystemAction(const QString& id);
void runSystemAction(const QString& id);

// ---- The dock's item list -------------------------------------------------------------

// One entry of QuaySettings::launchers, resolved: what it is, what to show for it.
//   app        "org.kde.dolphin"        a pinned app (key: its lower-cased .desktop file name)
//   separator  "|"
//   space      "space"                  a blank gap the size of an icon
//   running    "@running"               where open apps that aren't pinned appear
//   widget     "quay:calendar" "quay:weather" "quay:trash"
//   system     "system:lock" …
//   folder     "folder:/home/me/Downloads"
//   missing    an app id with no desktop file
QVariantList resolveItems(const QStringList& raw);
QStringList widgetIds();  // calendar, weather, trash

// ---- Screens ------------------------------------------------------------------------

class QScreen;
// KDE's main screen (priority 1 in Display Configuration), as a connector name like
// "HDMI-A-1". Read from kscreen-doctor; empty if that fails.
QString mainScreenName();
// The screen a setting means: "primary" (or "") follows KDE's main screen; otherwise a
// connector name. Falls back to Qt's primary screen.
QScreen* screenFor(const QString& setting);

// ---- Trash ----------------------------------------------------------------------------

// Watches ~/.local/share/Trash and counts what's in it.
class Trash : public QObject {
  Q_OBJECT
  Q_PROPERTY(int count READ count NOTIFY changed)

 public:
  explicit Trash(QObject* parent = nullptr);
  int count() const { return count_; }

  void open();
  // Asks first (unless `ask` is false), then empties it. Returns false if cancelled.
  bool empty(bool ask = true);
  void trash(const QStringList& urls);

 signals:
  void changed();
  void emptied();

 private:
  void recount();
  void watch();

  QString root_;
  int count_ = 0;
  QFileSystemWatcher watcher_;
  QTimer poll_;
};

// ---- Presets --------------------------------------------------------------------------

// A preset is a JSON file that sets values in one or more "domains":
//   {"id": "showboat", "name": "Showboat", "description": "…",
//    "quay": {"ZoomRatio": 3, "ZoomInMs": 360, …},         quayrc keys (kcfg entry names)
//    "kwin": {"Effect-blurout": {"CloseDuration": 560}}}   KWin effect settings
// Built-in presets ship in the binary (data/presets); your own live in
// ~/.local/share/quay/presets. Each domain knows how to capture the current state, apply
// a preset's part of it, and tell whether the current state already matches. A later
// "desktop" domain (global theme, colours, icons, cursors, window decorations through
// KDE's plasma-apply-* tools) plugs in the same way: registerDomain().
class Presets : public QObject {
  Q_OBJECT

 public:
  struct Domain {
    QString name;   // the key in the preset JSON
    QString label;  // shown in the settings window: "Dock", "Window effects", …
    std::function<QJsonObject()> capture;
    std::function<void(const QJsonObject&)> apply;
    std::function<bool(const QJsonObject&)> matches;
  };

  Presets(KWinEffects* kwin, QObject* parent = nullptr);
  void registerDomain(const Domain& domain);

  // [{id, name, description, builtin, domains: ["quay", …]}], built-ins first.
  Q_INVOKABLE QVariantList list() const;
  Q_INVOKABLE void apply(const QString& id);
  // Saves the current state of every domain as a preset of yours. Returns its id.
  Q_INVOKABLE QString saveCurrent(const QString& name, const QString& description = QString());
  Q_INVOKABLE bool remove(const QString& id);
  // The first preset that matches the current settings exactly, or "".
  Q_INVOKABLE QString current() const;
  Q_INVOKABLE QString userFolder() const;

 signals:
  void changed();
  void applied(const QString& id);

 private:
  QList<QJsonObject> all() const;
  QJsonObject find(const QString& id) const;

  KWinEffects* kwin_;
  QList<Domain> domains_;
};

// Keys a dock preset covers: the feel and look, never what's on the dock or where it is.
QStringList presetQuayKeys();
