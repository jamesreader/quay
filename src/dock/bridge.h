// What QML can see and call, in the dock and in the settings window.

#pragma once

#include <QDBusContext>
#include <QDBusServiceWatcher>
#include <QHash>
#include <QIcon>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickImageProvider>
#include <QRect>
#include <QRegion>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class QMenu;
class QQmlApplicationEngine;
class QQuickView;
class QWindow;
class KWinEffects;
class Presets;
class Trash;

// Icons handed over from QML (Plasma gives each task a QIcon), looked up by key.
class IconStore {
 public:
  void put(const QString& key, const QIcon& icon) {
    QMutexLocker lock(&mutex_);
    icons_[key] = icon;
  }
  QIcon get(const QString& key) const {
    QMutexLocker lock(&mutex_);
    return icons_.value(key);
  }

 private:
  mutable QMutex mutex_;
  QHash<QString, QIcon> icons_;
};

// Renders each icon once, at the size QML asks for in device pixels. QML then lets the GPU
// scale it, so zooming never re-rasterises anything. Ids: "task:<key>" (a task's own
// icon), a theme icon name, or an absolute path.
class IconProvider : public QQuickImageProvider {
 public:
  explicit IconProvider(const IconStore* store)
      : QQuickImageProvider(QQuickImageProvider::Pixmap), store_(store) {}
  QPixmap requestPixmap(const QString& id, QSize* size, const QSize& requestedSize) override;

 private:
  const IconStore* store_;
};

// A layer-shell window's real place on the desktop, worked out from its anchors, margins and
// screen. Qt can't know it (Wayland doesn't say), so it assumes the screen's corner, and menus
// it opens then land in the wrong place, worst of all nested submenus. Call before a popup.
class QWindow;
void syncLayerPosition(QWindow* win);

class Bridge : public QObject, protected QDBusContext {
  Q_OBJECT
  // Pinned apps, as file:// URLs of their .desktop files, for TasksModel.launcherList.
  Q_PROPERTY(QStringList launcherUrls READ launcherUrls NOTIFY itemsChanged)
  // Everything on the dock in order, resolved (see resolveItems in support.h).
  Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)
  // Bumped whenever any badge changes, so QML re-reads badge(key).
  Q_PROPERTY(int badgeRevision READ badgeRevision NOTIFY badgesChanged)
  Q_PROPERTY(int trashCount READ trashCount NOTIFY trashChanged)
  Q_PROPERTY(bool menuOpen READ menuOpen NOTIFY menuOpenChanged)
  Q_PROPERTY(bool devBuild READ devBuild CONSTANT)
  Q_PROPERTY(bool imperial READ imperial CONSTANT)
  Q_PROPERTY(QString currentPreset READ currentPreset NOTIFY presetsChanged)
  // Bumped whenever a custom icon changes, so QML re-reads customIcon(key).
  Q_PROPERTY(int iconRevision READ iconRevision NOTIFY customIconsChanged)
  // Bumped whenever a drawer's contents change.
  Q_PROPERTY(int drawerRevision READ drawerRevision NOTIFY drawersChanged)
  // KWin's Show Desktop is on (windows are tucked away).
  Q_PROPERTY(bool showingDesktop READ showingDesktop NOTIFY showingDesktopChanged)

 public:
  Bridge(QQuickView* view, IconStore* icons, KWinEffects* kwin, Presets* presets, Trash* trash);

  QStringList launcherUrls() const { return launcherUrls_; }
  QVariantList items() const { return items_; }
  int badgeRevision() const { return badgeRevision_; }
  int trashCount() const;
  bool menuOpen() const { return menuOpen_; }
  bool devBuild() const;
  bool imperial() const;
  QString currentPreset() const;
  Presets* presets() const { return presets_; }
  int iconRevision() const { return iconRevision_; }
  int drawerRevision() const { return drawerRevision_; }
  bool showingDesktop() const { return showingDesktop_; }

  // ---- Icons and badges ----
  Q_INVOKABLE QString iconUrl(const QVariant& decoration, const QString& key);
  // {count, countVisible, progress, progressVisible, urgent} for "org.kde.konsole.desktop".
  Q_INVOKABLE QVariantMap badge(const QString& key) const { return badges_.value(key.toLower()); }

  // ---- Custom icons ----
  // key: an app's .desktop file name in lower case ("org.kde.dolphin.desktop"), or another
  // item's entry ("system:lock", "folder:/home/me", "quay:trash"). "" when there's none.
  Q_INVOKABLE QString customIcon(const QString& key) const;
  // icon: a theme icon name, an image path or a file:// URL; "" goes back to the app's own.
  Q_INVOKABLE void setCustomIcon(const QString& key, const QString& icon);

  // ---- Drawers: a dock item holding a group of apps ----
  Q_INVOKABLE QStringList drawerNames() const;
  // [{id, name, icon}] for the apps in a drawer, in order.
  Q_INVOKABLE QVariantList drawerApps(const QString& name) const;
  // A folder stack: the folder's files, sorted by FolderSort, at most FolderStackLimit of them.
  // Each: {id (path), url, name, icon (theme name), image (file URL for pictures), dir}.
  Q_INVOKABLE QVariantList folderEntries(const QString& path) const;
  Q_INVOKABLE void setDrawerApps(const QString& name, const QStringList& ids);
  Q_INVOKABLE void addToDrawer(const QString& name, const QString& id);
  Q_INVOKABLE void removeFromDrawer(const QString& name, const QString& id);
  // Makes a drawer (if new) and puts it on the dock at `index` (-1: before the open apps).
  Q_INVOKABLE void createDrawer(const QString& name, int index = -1);
  Q_INVOKABLE void renameDrawer(const QString& from, const QString& to);

  // ---- The item list ----
  // Name and icon of a Launchers entry, for the settings window.
  Q_INVOKABLE QVariantMap describeLauncher(const QString& raw) const;
  // Every installed app: [{id, name, genericName, comment, icon, keywords}].
  Q_INVOKABLE QVariantList appCatalog() const;
  // [{id, name, icon}] for "system:<id>" items.
  Q_INVOKABLE QVariantList systemActionList() const;
  // -1 puts it where that kind of item belongs (apps before the open apps, the trash last).
  Q_INVOKABLE void insertItem(int index, const QString& raw);
  Q_INVOKABLE void removeItem(int index);
  // Moves the entry at `from` so it lands before the entry now at `to` (to == size: last).
  Q_INVOKABLE void moveItem(int from, int to);
  Q_INVOKABLE QString desktopIdForUrl(const QString& url) const;
  Q_INVOKABLE bool isPinned(const QString& desktopId) const;
  Q_INVOKABLE void setPinned(const QString& desktopId, bool pinned);

  // ---- Clicks on things that aren't apps ----
  Q_INVOKABLE void activateItem(const QVariantMap& item);
  Q_INVOKABLE void openUrl(const QString& url);
  Q_INVOKABLE void trashUrls(const QStringList& urls);
  Q_INVOKABLE void emptyTrash();
  Q_INVOKABLE void openTrash();
  Q_INVOKABLE void playSound(const QString& name);
  // Opens a page of KDE's System Settings, e.g. "kcm_kwinscreenedges".
  Q_INVOKABLE void openSystemSettings(const QString& module);
  // Night light (KWin): {available, enabled, running, temperature, daylight}. Turning it on or off
  // writes kwinrc [NightColor] Active with a change notice, as System Settings does.
  Q_INVOKABLE QVariantMap nightLight() const;
  Q_INVOKABLE void setNightLight(bool on);
  // Keep the computer awake (no sleep, no screen locking) until turned off or Quay quits.
  Q_INVOKABLE bool keepAwake() const { return awakeCookie_ != 0; }
  Q_INVOKABLE void setKeepAwake(bool on);
  // Power mode (power-profiles-daemon through PowerDevil): {available, current, choices,
  // inhibited, degraded}. setPowerProfile returns "" on success, otherwise why it failed.
  Q_INVOKABLE QVariantMap powerProfile() const;
  Q_INVOKABLE QString setPowerProfile(const QString& profile);

  // ---- Windows ----
  // Only this rectangle of the dock takes pointer input; the rest is click-through.
  Q_INVOKABLE void setInputRect(qreal x, qreal y, qreal w, qreal h);
  // Real KWin blur behind the dock: a rounded rectangle, or a polygon (the shelf).
  // w <= 0 or an empty polygon turns it off.
  Q_INVOKABLE void setBlurRect(qreal x, qreal y, qreal w, qreal h, qreal radius);
  Q_INVOKABLE void setBlurPolygon(const QVariantList& points);
  // The same, for a popup window.
  Q_INVOKABLE void setWindowBlur(QObject* window, qreal x, qreal y, qreal w, qreal h, qreal radius);
  // Makes a QML Window a layer-shell surface. Call before it's first shown.
  //   layer: "overlay", "top", "bottom" or "background"
  Q_INVOKABLE void setupLayerWindow(QObject* window, const QString& scope, const QString& layer,
                                    bool keyboard);
  // "none", "ondemand" or "exclusive" (takes the keyboard while shown, like Launchpad).
  Q_INVOKABLE void setLayerKeyboard(QObject* window, const QString& mode);
  // Loads (or unloads) a small KWin script that tells Quay which window is under the pointer.
  Q_INVOKABLE void setPointerWatch(bool on);
  // Puts a layer window on the same screen as another (popups follow the dock).
  Q_INVOKABLE void setLayerScreenLike(QObject* window, QObject* other);
  // [{name, label}] for the Screen settings.
  Q_INVOKABLE QVariantList screenList() const;
  // Starts an app from its desktop id.
  Q_INVOKABLE void launchApp(const QString& desktopId);
  // anchors: any of "top bottom left right"; margins in px; exclusive zone (-1 = ignore panels).
  Q_INVOKABLE void placeLayerWindow(QObject* window, const QString& anchors, int left, int top,
                                    int right, int bottom, int exclusive);
  // Input region for any of Quay's windows (the bar uses it).
  Q_INVOKABLE void setWindowInput(QObject* window, qreal x, qreal y, qreal w, qreal h);
  // The bar's Quay menu.
  Q_INVOKABLE void showBarMenu(QObject* window, qreal x, qreal y);
  // A notification popup's right-click menu. info: {id, appName, configurable}. Picks that
  // need the popup come back as notificationMenuAction(id, "configure" | "dismiss").
  Q_INVOKABLE void showNotificationMenu(QObject* window, qreal x, qreal y, const QVariantMap& info);
  // Sends a sample notification through whatever notification service is running.
  Q_INVOKABLE void sendTestNotification();
  // Launchpad's right-click menu for an app: Open, Add to / Remove from Dock, Add to Drawer.
  Q_INVOKABLE void showAppMenu(QObject* window, const QString& id, qreal x, qreal y);
  // The dock tells C++ how thick its surface must be and how much space to reserve.
  Q_INVOKABLE void setDockMetrics(qreal thickness, qreal restBand);
  // Saves a window's current frame as a PNG (for tests).
  Q_INVOKABLE void grabWindow(QObject* window, const QString& path);
  // What's behind a strip of the screen (global coordinates), from KWin's screenshot service,
  // leaving out Quay's own windows: quay.desktop holds the permission
  // (X-KDE-DBUS-Restricted-Interfaces). Answers with
  // backdropSampled(tag, rows): for each row asked for (px from the strip's top), the average
  // colour of `columns` equal slices across it. Empty if KWin said no.
  Q_INVOKABLE void sampleBackdrop(const QString& tag, qreal x, qreal y, qreal w, qreal h, int columns,
                                  const QVariantList& rows);

  // ---- Menus ----
  // An app's menu. `info` comes from Dock.qml:
  // {row, name, key, launcherUrl, canNewInstance, windows: [{title, active, minimized, child}]}
  Q_INVOKABLE void showTaskMenu(qreal x, qreal y, const QVariantMap& info);
  // A separator, space, widget, system action or folder: {key, type, id, index, name}.
  Q_INVOKABLE void showItemMenu(qreal x, qreal y, const QVariantMap& info);
  // Empty dock space. `insertIndex` is where "Add to Dock" items go (-1: the usual place).
  Q_INVOKABLE void showDockMenu(qreal x, qreal y, int insertIndex);
  // Renders a menu to a PNG without showing it (for tests): kind "task", "item" or "dock".
  Q_INVOKABLE void dumpMenu(const QString& kind, const QVariantMap& info, const QString& path);

  // ---- Settings window ----
  Q_INVOKABLE void showSettings(const QString& page = QString());
  Q_INVOKABLE void closeSettings();

  // Sends a command to the dock's QML (D-Bus and menus use this).
  void command(const QString& name, const QVariant& arg = QVariant()) { emit dockCommand(name, arg); }
  qreal thickness() const { return thickness_; }
  qreal restBand() const { return restBand_; }

 signals:
  void itemsChanged();
  void badgesChanged();
  void trashChanged();
  void menuOpenChanged();
  void presetsChanged();
  void customIconsChanged();
  void drawersChanged();
  void showingDesktopChanged();
  void dockMetricsChanged();
  void taskMenuAction(const QString& action, int row, int child);
  void notificationMenuAction(int id, const QString& action);
  void dumpMenuRequested(const QString& target, const QString& path);
  void backdropSampled(const QString& tag, const QVariantList& rows);
  // name: "reveal", "toggle-hiding", "weather-refresh", "debug", …
  void dockCommand(const QString& name, const QVariant& arg);

 private slots:
  void onShowingDesktop(bool showing) {
    if (showing != showingDesktop_) {
      showingDesktop_ = showing;
      emit showingDesktopChanged();
    }
  }
  void onLauncherEntryUpdate(const QString& appUri, const QVariantMap& properties);

 private:
  QMenu* buildTaskMenu(const QVariantMap& info);
  QMenu* buildItemMenu(const QVariantMap& info);
  void addDrawerMenu(QMenu* menu, const QString& id);
  QMenu* buildDockMenu(int insertIndex);
  void fillDockMenu(QMenu* menu, int insertIndex);
  void addToDockMenu(QMenu* menu, int insertIndex);
  // Log Out…, Restart…, Shut Down… at the end of a dock menu (Settings: MenuSessionActions).
  void addSessionActions(QMenu* menu);
  void popup(QMenu* menu, qreal x, qreal y);
  int defaultInsertIndex(const QString& raw) const;
  int indexOfRaw(const QString& raw) const;
  void rebuildItems();
  void askPresetName();
  void chooseFolder(int insertIndex);

  QQuickView* view_;
  IconStore* icons_;
  KWinEffects* kwin_;
  Presets* presets_;
  Trash* trash_;
  QQmlApplicationEngine* settingsEngine_ = nullptr;
  QStringList launcherUrls_;
  QVariantList items_;
  QRegion inputRegion_;
  QHash<QString, QVariantMap> badges_;
  QHash<QString, QString> badgeOwners_;  // badge key -> D-Bus sender
  QDBusServiceWatcher badgeSenders_;
  int badgeRevision_ = 0;
  QRegion blurRegion_;
  bool blurOn_ = false;
  bool menuOpen_ = false;
  qreal thickness_ = 0;
  qreal restBand_ = 0;
  int iconRevision_ = 0;
  int drawerRevision_ = 0;
  uint awakeCookie_ = 0;
  QHash<QString, QStringList> drawers() const;
  void saveDrawers(const QHash<QString, QStringList>& drawers, const QStringList& order);
  void askDrawerName(const QString& from, int index);
  bool showingDesktop_ = false;
};
