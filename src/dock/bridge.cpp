#include "bridge.h"

#include <QAction>
#include <QActionGroup>
#include <QApplication>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusUnixFileDescriptor>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QHBoxLayout>
#include <QInputDialog>
#include <QLabel>
#include <QLocale>
#include <QMenu>
#include <QMimeDatabase>
#include <QPainter>
#include <QPolygon>
#include <QScreen>
#include <QSocketNotifier>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickView>
#include <QQuickWindow>
#include <QSlider>
#include <QStandardPaths>
#include <QStyle>
#include <QTimer>
#include <QUrl>
#include <QWidgetAction>

#include <cerrno>
#include <fcntl.h>
#include <unistd.h>

#include <KConfigGroup>
#include <KLocalizedQmlContext>
#include <KSharedConfig>
#include <KWindowEffects>
#include <LayerShellQt/Window>

#include <algorithm>
#include <cmath>
#include <cstdio>

#include <QUrlQuery>

#include "kwineffects.h"
#include "quaysettings.h"
#include "support.h"
#include "zones.h"

QPixmap IconProvider::requestPixmap(const QString& id, QSize* size, const QSize& requestedSize) {
  // An Image asks for 0×0 while it's still being laid out; give it a full-size icon instead.
  const QSize want = requestedSize.isValid() && !requestedSize.isEmpty() ? requestedSize : QSize(256, 256);
  QString key = QUrl::fromPercentEncoding(id.toUtf8());
  // "?size=16" asks for the theme's 16 px design drawn at the requested size: small status
  // icons are monochrome there, while bigger sizes can come out in colour.
  // "&color=rrggbb" paints a monochrome icon that colour (the top bar's dark text).
  const int q = key.indexOf('?');
  const QUrlQuery query(q >= 0 ? key.mid(q + 1) : QString());
  const int designSize = query.queryItemValue("size").toInt();
  const QString tintName = query.queryItemValue("color");
  const QColor tint = tintName.isEmpty() ? QColor() : QColor("#" + tintName);
  key = key.left(q >= 0 ? q : key.size());
  QIcon icon = store_->get(key);
  if (icon.isNull()) {
    icon = key.startsWith('/') || key.startsWith(":/") ? QIcon(key) : QIcon::fromTheme(key);
  }
  if (icon.isNull()) {
    icon = QIcon::fromTheme("application-x-executable");
  }
  QPixmap pixmap = designSize > 0 ? icon.pixmap(QSize(designSize, designSize), qreal(want.width()) / designSize)
                                   : icon.pixmap(want, 1.0);
  if (designSize > 0) pixmap.setDevicePixelRatio(1.0);  // hand QML the full-resolution pixels
  if (tint.isValid()) {
    QPainter painter(&pixmap);
    painter.setCompositionMode(QPainter::CompositionMode_SourceIn);
    painter.fillRect(pixmap.rect(), tint);
  }
  if (size) {
    *size = pixmap.size();
  }
  return pixmap;
}

namespace {

// A slider inside a menu: drag it and the dock follows while the menu stays open.
void addSlider(QMenu* menu, const QString& label, int min, int max, int step, int value,
               const std::function<QString(int)>& format, const std::function<void(int)>& apply) {
  auto* widget = new QWidget;
  auto* layout = new QHBoxLayout(widget);
  const int indent = menu->style()->pixelMetric(QStyle::PM_SmallIconSize) +
                     2 * menu->style()->pixelMetric(QStyle::PM_MenuHMargin) + 6;
  layout->setContentsMargins(indent, 3, 10, 3);
  layout->setSpacing(10);
  auto* name = new QLabel(label);
  auto* slider = new QSlider(Qt::Horizontal);
  slider->setRange(min, max);
  slider->setSingleStep(step);
  slider->setPageStep(step * 4);
  slider->setValue(value);
  slider->setMinimumWidth(170);
  auto* shown = new QLabel(format(value));
  shown->setMinimumWidth(shown->fontMetrics().horizontalAdvance(QStringLiteral("00000 ms")));
  shown->setAlignment(Qt::AlignRight | Qt::AlignVCenter);
  QPalette dim = shown->palette();
  dim.setColor(QPalette::WindowText, dim.color(QPalette::Disabled, QPalette::WindowText));
  shown->setPalette(dim);
  layout->addWidget(name);
  layout->addWidget(slider, 1);
  layout->addWidget(shown);
  QObject::connect(slider, &QSlider::valueChanged, widget, [=](int v) {
    const int snapped = min + qRound(double(v - min) / step) * step;
    shown->setText(format(snapped));
    apply(snapped);
  });
  auto* action = new QWidgetAction(menu);
  action->setDefaultWidget(widget);
  menu->addAction(action);
}

// A set of mutually exclusive choices for one string setting.
void addChoices(QMenu* menu, const QList<QPair<QString, QString>>& choices, const QString& current,
                const std::function<void(const QString&)>& apply) {
  auto* group = new QActionGroup(menu);
  group->setExclusive(true);
  for (const auto& [value, text] : choices) {
    auto* a = menu->addAction(text);
    a->setCheckable(true);
    a->setChecked(value == current);
    group->addAction(a);
    QObject::connect(a, &QAction::triggered, menu, [apply, value] { apply(value); });
  }
}

QAction* addToggle(QMenu* menu, const QString& icon, const QString& text, bool checked,
                   const std::function<void(bool)>& apply) {
  auto* a = menu->addAction(QIcon::fromTheme(icon), text);
  a->setCheckable(true);
  a->setChecked(checked);
  QObject::connect(a, &QAction::toggled, menu, apply);
  return a;
}

QString ms(int v) { return QString("%1 ms").arg(v); }

// Calendar apps a click on the calendar can open, best first.
QString findCalendarApp() {
  const QString configured = QuaySettings::calendarApp();
  if (!configured.isEmpty() && findDesktopEntry(configured).isValid()) return configured;
  for (const QString id : {"org.kde.merkuro.calendar", "org.kde.korganizer", "org.gnome.Calendar",
                           "thunderbird"}) {
    if (findDesktopEntry(id).isValid()) return id;
  }
  return {};
}

}  // namespace

Bridge::Bridge(QQuickView* view, IconStore* icons, KWinEffects* kwin, Presets* presets, Trash* trash)
    : view_(view), icons_(icons), kwin_(kwin), presets_(presets), trash_(trash) {
  rebuildItems();
  connect(QuaySettings::self(), &QuaySettings::LaunchersChanged, this, &Bridge::rebuildItems);
  connect(trash_, &Trash::changed, this, &Bridge::trashChanged);
  connect(QuaySettings::self(), &QuaySettings::DrawersChanged, this, [this] {
    ++drawerRevision_;
    emit drawersChanged();
  });
  connect(QuaySettings::self(), &QuaySettings::CustomIconsChanged, this, [this] {
    ++iconRevision_;
    emit customIconsChanged();
  });
  connect(trash_, &Trash::emptied, this, [this] { playSound("trash-empty"); });

  // Which preset is current changes with any setting, so re-check after a pause.
  auto* presetCheck = new QTimer(this);
  presetCheck->setSingleShot(true);
  presetCheck->setInterval(300);
  connect(presetCheck, &QTimer::timeout, this, &Bridge::presetsChanged);
  const QMetaObject* meta = QuaySettings::self()->metaObject();
  for (int i = meta->propertyOffset(); i < meta->propertyCount(); ++i) {
    const QMetaProperty property = meta->property(i);
    if (property.hasNotifySignal()) {
      connect(QuaySettings::self(), property.notifySignal(), presetCheck,
              presetCheck->metaObject()->method(presetCheck->metaObject()->indexOfSlot("start()")));
    }
  }
  connect(kwin_, &KWinEffects::changed, presetCheck, qOverload<>(&QTimer::start));
  connect(presets_, &Presets::changed, this, &Bridge::presetsChanged);

  QDBusConnection::sessionBus().connect("org.kde.KWin", "/KWin", "org.kde.KWin", "showingDesktopChanged",
                                        this, SLOT(onShowingDesktop(bool)));

  // Badge counts and progress: the LauncherEntry API used by Discord, Telegram,
  // Thunderbird and others. Any app on the session bus may send it.
  QDBusConnection::sessionBus().connect(QString(), QString(), "com.canonical.Unity.LauncherEntry",
                                        "Update", this,
                                        SLOT(onLauncherEntryUpdate(QString, QVariantMap)));
  badgeSenders_.setConnection(QDBusConnection::sessionBus());
  badgeSenders_.setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
  connect(&badgeSenders_, &QDBusServiceWatcher::serviceUnregistered, this,
          [this](const QString& service) {
            // The app went away: drop its badges.
            bool changed = false;
            for (auto it = badgeOwners_.begin(); it != badgeOwners_.end();) {
              if (it.value() == service) {
                badges_.remove(it.key());
                it = badgeOwners_.erase(it);
                changed = true;
              } else {
                ++it;
              }
            }
            badgeSenders_.removeWatchedService(service);
            if (changed) {
              ++badgeRevision_;
              emit badgesChanged();
            }
          });
}

int Bridge::trashCount() const { return trash_->count(); }
bool Bridge::devBuild() const { return QUAY_DEV_BUILD; }
bool Bridge::imperial() const {
  return QLocale().measurementSystem() == QLocale::ImperialUSSystem;
}
QString Bridge::currentPreset() const { return presets_->current(); }

// ---- Icons ----------------------------------------------------------------------------

QString Bridge::iconUrl(const QVariant& decoration, const QString& key) {
  const QIcon icon = decoration.value<QIcon>();
  if (icon.isNull()) {
    return "image://icon/application-x-executable";
  }
  const QString storeKey = "task:" + key;
  icons_->put(storeKey, icon);
  return "image://icon/" + QString::fromUtf8(QUrl::toPercentEncoding(storeKey)) + "?" +
         QString::number(icon.cacheKey());
}

// ---- Custom icons ---------------------------------------------------------------------

QString Bridge::customIcon(const QString& key) const {
  if (key.isEmpty()) return {};
  const QString prefix = key + '|';
  for (const auto& entry : QuaySettings::customIcons()) {
    if (entry.startsWith(prefix, Qt::CaseInsensitive)) return entry.mid(prefix.size());
  }
  return {};
}

void Bridge::setCustomIcon(const QString& key, const QString& icon) {
  if (key.isEmpty()) return;
  QString value = icon.trimmed();
  if (value.startsWith("file://")) value = QUrl(value).toLocalFile();
  QStringList list = QuaySettings::customIcons();
  const QString prefix = key + '|';
  list.erase(std::remove_if(list.begin(), list.end(),
                            [&](const QString& e) { return e.startsWith(prefix, Qt::CaseInsensitive); }),
             list.end());
  if (!value.isEmpty()) list << prefix + value;
  QuaySettings::setCustomIcons(list);
}

// ---- Drawers --------------------------------------------------------------------------

QHash<QString, QStringList> Bridge::drawers() const {
  QHash<QString, QStringList> out;
  for (const auto& entry : QuaySettings::drawers()) {
    const int bar = entry.indexOf('|');
    if (bar <= 0) continue;
    out.insert(entry.left(bar), entry.mid(bar + 1).split(';', Qt::SkipEmptyParts));
  }
  return out;
}

QStringList Bridge::drawerNames() const {
  QStringList names;
  for (const auto& entry : QuaySettings::drawers()) {
    const int bar = entry.indexOf('|');
    if (bar > 0) names << entry.left(bar);
  }
  return names;
}

void Bridge::saveDrawers(const QHash<QString, QStringList>& drawers, const QStringList& order) {
  QStringList out;
  for (const auto& name : order) {
    if (drawers.contains(name)) out << name + '|' + drawers[name].join(';');
  }
  QuaySettings::setDrawers(out);
}

QVariantList Bridge::drawerApps(const QString& name) const {
  QVariantList out;
  for (const auto& id : drawers().value(name)) {
    const auto entry = findDesktopEntry(id);
    out << QVariantMap{{"id", id},
                       {"name", entry.isValid() ? entry.name : id},
                       {"icon", entry.isValid() ? entry.icon : QString("dialog-question")},
                       {"found", entry.isValid()}};
  }
  return out;
}

QVariantList Bridge::folderEntries(const QString& path) const {
  QDir dir(path);
  QDir::SortFlags sort = QDir::DirsFirst | QDir::IgnoreCase;
  const QString by = QuaySettings::folderSort();
  if (by == "date") sort = QDir::Time;
  else if (by == "kind") sort |= QDir::Type;
  else sort |= QDir::Name;
  const auto infos = dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot, sort);
  static const QMimeDatabase mimes;
  QVariantList out;
  for (const QFileInfo& fi : infos) {
    if (out.size() >= QuaySettings::folderStackLimit()) break;
    const QMimeType mime = mimes.mimeTypeForFile(fi, QMimeDatabase::MatchExtension);
    const bool picture = fi.isFile() && mime.name().startsWith("image/") && fi.size() < 40 * 1024 * 1024;
    QString icon = fi.isDir() ? folderIcon(fi.absoluteFilePath()) : mime.iconName();
    if (!fi.isDir() && !QIcon::hasThemeIcon(icon)) icon = mime.genericIconName();
    out << QVariantMap{{"id", fi.absoluteFilePath()},
                       {"url", QUrl::fromLocalFile(fi.absoluteFilePath()).toString()},
                       {"name", fi.fileName()},
                       {"icon", icon},
                       {"image", picture ? QUrl::fromLocalFile(fi.absoluteFilePath()).toString() : QString()},
                       {"dir", fi.isDir()}};
  }
  return out;
}

void Bridge::setDrawerApps(const QString& name, const QStringList& ids) {
  auto all = drawers();
  QStringList order = drawerNames();
  if (!order.contains(name)) order << name;
  all[name] = ids;
  saveDrawers(all, order);
}

void Bridge::addToDrawer(const QString& name, const QString& id) {
  QStringList ids = drawers().value(name);
  if (!ids.contains(id)) ids << id;
  setDrawerApps(name, ids);
}

void Bridge::removeFromDrawer(const QString& name, const QString& id) {
  QStringList ids = drawers().value(name);
  ids.removeAll(id);
  setDrawerApps(name, ids);
}

void Bridge::createDrawer(const QString& name, int index) {
  const QString n = name.trimmed();
  if (n.isEmpty() || n.contains('|')) return;
  if (!drawerNames().contains(n)) setDrawerApps(n, {});
  if (indexOfRaw("drawer:" + n) < 0) insertItem(index, "drawer:" + n);
}

void Bridge::renameDrawer(const QString& from, const QString& to) {
  const QString n = to.trimmed();
  if (n.isEmpty() || n == from || n.contains('|') || drawerNames().contains(n)) return;
  auto all = drawers();
  QStringList order = drawerNames();
  all.insert(n, all.take(from));
  order.replace(order.indexOf(from), n);
  saveDrawers(all, order);
  QStringList list = QuaySettings::launchers();
  for (auto& e : list) {
    if (e.trimmed() == "drawer:" + from) e = "drawer:" + n;
  }
  QuaySettings::setLaunchers(list);
}

void Bridge::askDrawerName(const QString& from, int index) {
  auto* dialog = new QInputDialog;
  dialog->setWindowTitle(from.isEmpty() ? "New Drawer" : "Rename Drawer");
  dialog->setWindowIcon(QIcon(":/quay/icons/quay.svg"));
  dialog->setLabelText(from.isEmpty() ? "A drawer holds a group of apps. Name it:" : "New name:");
  dialog->setTextValue(from.isEmpty() ? "Apps" : from);
  dialog->setAttribute(Qt::WA_DeleteOnClose);
  connect(dialog, &QInputDialog::textValueSelected, this, [this, from, index](const QString& name) {
    if (from.isEmpty()) createDrawer(name, index);
    else renameDrawer(from, name);
  });
  dialog->open();
}

// ---- The item list --------------------------------------------------------------------

void Bridge::rebuildItems() {
  const QVariantList items = resolveItems(QuaySettings::launchers());
  QStringList urls;
  for (const auto& v : items) {
    const QVariantMap item = v.toMap();
    if (item["type"] == "app") urls << item["url"].toString();
    if (item["type"] == "missing" && !item["raw"].toString().contains(':')) {
      std::fprintf(stderr, "quay: no desktop file for %s, skipped\n", qPrintable(item["raw"].toString()));
    }
  }
  if (urls != launcherUrls_ || items != items_) {
    launcherUrls_ = urls;
    items_ = items;
    emit itemsChanged();
  }
}

QVariantMap Bridge::describeLauncher(const QString& raw) const {
  const QVariantList items = resolveItems({raw});
  QVariantMap item = items.isEmpty() ? QVariantMap{} : items.first().toMap();
  item["found"] = item["type"] != "missing";
  return item;
}

QVariantList Bridge::appCatalog() const {
  QVariantList out;
  for (const auto& app : allApplications()) {
    out << QVariantMap{{"id", app.id},          {"name", app.name},
                       {"genericName", app.genericName}, {"comment", app.comment},
                       {"icon", app.icon},      {"keywords", app.keywords},
                       {"categories", app.categories}};
  }
  return out;
}

QVariantList Bridge::systemActionList() const {
  QVariantList out;
  for (const auto& a : systemActions()) out << QVariantMap{{"id", a.id}, {"name", a.name}, {"icon", a.icon}};
  return out;
}

int Bridge::indexOfRaw(const QString& raw) const {
  const QStringList list = QuaySettings::launchers();
  for (int i = 0; i < list.size(); ++i) {
    if (list[i].trimmed().compare(raw, Qt::CaseInsensitive) == 0) return i;
  }
  return -1;
}

int Bridge::defaultInsertIndex(const QString& raw) const {
  const QStringList list = QuaySettings::launchers();
  if (raw.startsWith("quay:")) {
    if (raw != "quay:trash") {
      const int trash = indexOfRaw("quay:trash");
      if (trash >= 0) return trash;
    }
    return list.size();
  }
  const int running = indexOfRaw("@running");
  return running >= 0 ? running : list.size();
}

void Bridge::insertItem(int index, const QString& raw) {
  const QString entry = raw.trimmed();
  if (entry.isEmpty()) return;
  QStringList list = QuaySettings::launchers();
  const bool repeatable = entry == "|" || entry == "space";
  const int existing = repeatable ? -1 : indexOfRaw(entry);
  if (index < 0 || index > list.size()) index = defaultInsertIndex(entry);
  if (existing >= 0) {
    moveItem(existing, index);
    return;
  }
  list.insert(index, entry);
  QuaySettings::setLaunchers(list);
}

void Bridge::removeItem(int index) {
  QStringList list = QuaySettings::launchers();
  if (index < 0 || index >= list.size()) return;
  list.removeAt(index);
  QuaySettings::setLaunchers(list);
}

void Bridge::moveItem(int from, int to) {
  QStringList list = QuaySettings::launchers();
  if (from < 0 || from >= list.size()) return;
  to = qBound(0, to, int(list.size()));
  const QString entry = list.takeAt(from);
  if (to > from) --to;
  list.insert(to, entry);
  QuaySettings::setLaunchers(list);
}

QString Bridge::desktopIdForUrl(const QString& url) const { return desktopIdFromUrl(url); }

bool Bridge::isPinned(const QString& id) const {
  for (const auto& v : items_) {
    const QVariantMap item = v.toMap();
    if (item["type"] == "app" && item["id"].toString().compare(id, Qt::CaseInsensitive) == 0) return true;
  }
  return false;
}

void Bridge::setPinned(const QString& id, bool pinned) {
  if (pinned) {
    if (!isPinned(id)) insertItem(-1, id);
    return;
  }
  QStringList list = QuaySettings::launchers();
  list.erase(std::remove_if(list.begin(), list.end(),
                            [&](const QString& l) {
                              QString s = l.trimmed();
                              if (s.endsWith(".desktop")) s.chop(8);
                              return s.compare(id, Qt::CaseInsensitive) == 0;
                            }),
             list.end());
  QuaySettings::setLaunchers(list);
}

// ---- Clicks on things that aren't apps ------------------------------------------------

void Bridge::activateItem(const QVariantMap& item) {
  const QString type = item["type"].toString();
  const QString id = item["id"].toString();
  if (type == "system" && id == "launchpad") {
    command("launchpad");
  } else if (type == "system") {
    runSystemAction(id);
  } else if (type == "folder") {
    openUrl(item["url"].toString());
  } else if (type == "widget" && id == "trash") {
    openTrash();
  } else if (type == "widget" && id == "calendar" && !QuaySettings::calendarApp().isEmpty()) {
    const auto entry = findDesktopEntry(QuaySettings::calendarApp());
    if (entry.isValid()) runExec(entry.exec);
  }
}

void Bridge::openUrl(const QString& url) {
  if (!QProcess::startDetached("kde-open", {url})) QProcess::startDetached("xdg-open", {url});
}

void Bridge::trashUrls(const QStringList& urls) {
  trash_->trash(urls);
  playSound("trash-empty");
}
void Bridge::emptyTrash() { trash_->empty(true); }
void Bridge::openTrash() { trash_->open(); }

void Bridge::openSystemSettings(const QString& module) {
  QProcess::startDetached("systemsettings", {module});
}

void Bridge::playSound(const QString& name) {
  if (!QuaySettings::sounds()) return;
  for (const QString dir : {"/usr/share/sounds/ocean/stereo/", "/usr/share/sounds/freedesktop/stereo/"}) {
    for (const QString ext : {".oga", ".ogg", ".wav"}) {
      const QString path = dir + name + ext;
      if (QFile::exists(path)) {
        if (!QProcess::startDetached("pw-play", {path})) QProcess::startDetached("paplay", {path});
        return;
      }
    }
  }
}

// ---- Windows --------------------------------------------------------------------------

void Bridge::setInputRect(qreal x, qreal y, qreal w, qreal h) {
  QRect rect = QRectF(x, y, w, h).toAlignedRect();
  if (rect.width() < 1) rect.setWidth(1);  // an empty mask would mean "everywhere"
  if (rect.height() < 1) rect.setHeight(1);
  const QRegion region(rect);
  if (region != inputRegion_) {
    inputRegion_ = region;
    view_->setMask(region);
  }
}

namespace {
QRegion roundedRegion(const QRect& rect, int radius) {
  const int d = qMin(2 * radius, qMin(rect.width(), rect.height()));
  QRegion region(rect.adjusted(d / 2, 0, -d / 2, 0));
  region += rect.adjusted(0, d / 2, 0, -d / 2);
  if (d > 0) {
    region += QRegion(rect.left(), rect.top(), d, d, QRegion::Ellipse);
    region += QRegion(rect.right() - d + 1, rect.top(), d, d, QRegion::Ellipse);
    region += QRegion(rect.left(), rect.bottom() - d + 1, d, d, QRegion::Ellipse);
    region += QRegion(rect.right() - d + 1, rect.bottom() - d + 1, d, d, QRegion::Ellipse);
  }
  return region;
}
}  // namespace

void Bridge::setBlurRect(qreal x, qreal y, qreal w, qreal h, qreal radius) {
  const QRect rect = QRectF(x, y, w, h).toAlignedRect();
  const bool on = rect.width() > 0 && rect.height() > 0;
  const QRegion region = on ? roundedRegion(rect, qRound(radius)) : QRegion();
  if (on == blurOn_ && region == blurRegion_) return;
  blurOn_ = on;
  blurRegion_ = region;
  KWindowEffects::enableBlurBehind(view_, on, region);
}

void Bridge::setBlurPolygon(const QVariantList& points) {
  QPolygon polygon;
  for (const auto& p : points) {
    const QPointF pt = p.toPointF();
    polygon << pt.toPoint();
  }
  const bool on = polygon.size() >= 3;
  const QRegion region = on ? QRegion(polygon) : QRegion();
  if (on == blurOn_ && region == blurRegion_) return;
  blurOn_ = on;
  blurRegion_ = region;
  KWindowEffects::enableBlurBehind(view_, on, region);
}

void Bridge::setWindowBlur(QObject* window, qreal x, qreal y, qreal w, qreal h, qreal radius) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  const QRect rect = QRectF(x, y, w, h).toAlignedRect();
  if (rect.width() <= 0 || rect.height() <= 0) {
    KWindowEffects::enableBlurBehind(win, false);
    return;
  }
  KWindowEffects::enableBlurBehind(win, true, roundedRegion(rect, qRound(radius)));
}

void Bridge::setupLayerWindow(QObject* window, const QString& scope, const QString& layer, bool keyboard) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  auto* l = LayerShellQt::Window::get(win);
  l->setScope(scope);
  l->setLayer(layer == "overlay"  ? LayerShellQt::Window::LayerOverlay
              : layer == "bottom" ? LayerShellQt::Window::LayerBottom
              : layer == "background" ? LayerShellQt::Window::LayerBackground
                                      : LayerShellQt::Window::LayerTop);
  l->setKeyboardInteractivity(keyboard ? LayerShellQt::Window::KeyboardInteractivityOnDemand
                                       : LayerShellQt::Window::KeyboardInteractivityNone);
  l->setActivateOnShow(false);
}

void Bridge::setLayerKeyboard(QObject* window, const QString& mode) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  auto* l = LayerShellQt::Window::get(win);
  l->setKeyboardInteractivity(mode == "exclusive"  ? LayerShellQt::Window::KeyboardInteractivityExclusive
                              : mode == "ondemand" ? LayerShellQt::Window::KeyboardInteractivityOnDemand
                                                   : LayerShellQt::Window::KeyboardInteractivityNone);
  l->setActivateOnShow(mode != "none");
  // Keyboard-taking overlays (Launchpad) open on the screen you're working on.
  if (mode != "none") l->setWantsToBeOnActiveScreen(true);
}

void Bridge::setLayerScreenLike(QObject* window, QObject* other) {
  auto* win = qobject_cast<QWindow*>(window);
  auto* ref = qobject_cast<QWindow*>(other);
  if (!win || !ref || !ref->screen()) return;
  auto* l = LayerShellQt::Window::get(win);
  // Pin the layer surface's own screen too: unpinned, the compositor puts it wherever the
  // pointer is.
  if (win->screen() == ref->screen() && l->screen() == ref->screen()) return;
  const bool wasVisible = win->isVisible();
  if (wasVisible) win->hide();  // a layer surface picks its screen when it's mapped
  l->setScreen(ref->screen());
  win->setScreen(ref->screen());
  if (wasVisible) win->show();
}

QVariantList Bridge::screenList() const {
  QVariantList out;
  const QString main = mainScreenName();
  for (QScreen* s : QGuiApplication::screens()) {
    const QRect g = s->geometry();
    QString label = QString("%1 (%2×%3%4)").arg(s->name()).arg(g.width()).arg(g.height())
                        .arg(g.x() == 0 && g.y() == 0 ? QString(", left") : QString(", right"));
    if (s->name() == main) label += " · main";
    out << QVariantMap{{"name", s->name()}, {"label", label}};
  }
  return out;
}

void Bridge::launchApp(const QString& desktopId) {
  const auto entry = findDesktopEntry(desktopId);
  if (entry.isValid()) runExec(entry.exec);
}

void Bridge::placeLayerWindow(QObject* window, const QString& anchors, int left, int top, int right,
                              int bottom, int exclusive) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  auto* l = LayerShellQt::Window::get(win);
  LayerShellQt::Window::Anchors a;
  if (anchors.contains("top")) a.setFlag(LayerShellQt::Window::AnchorTop);
  if (anchors.contains("bottom")) a.setFlag(LayerShellQt::Window::AnchorBottom);
  if (anchors.contains("left")) a.setFlag(LayerShellQt::Window::AnchorLeft);
  if (anchors.contains("right")) a.setFlag(LayerShellQt::Window::AnchorRight);
  l->setAnchors(a);
  l->setMargins(QMargins(left, top, right, bottom));
  l->setExclusiveZone(exclusive);
  // Stretched between opposite edges: let the compositor size it to whatever screen it's on.
  const bool wide = a.testFlag(LayerShellQt::Window::AnchorLeft) && a.testFlag(LayerShellQt::Window::AnchorRight);
  const bool tall = a.testFlag(LayerShellQt::Window::AnchorTop) && a.testFlag(LayerShellQt::Window::AnchorBottom);
  if (wide || tall) l->setDesiredSize(QSize(wide ? 0 : win->width(), tall ? 0 : win->height()));
}

void Bridge::setWindowInput(QObject* window, qreal x, qreal y, qreal w, qreal h) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  QRect rect = QRectF(x, y, w, h).toAlignedRect();
  if (rect.width() < 1) rect.setWidth(1);
  if (rect.height() < 1) rect.setHeight(1);
  win->setMask(QRegion(rect));
}

void Bridge::showBarMenu(QObject* window, qreal x, qreal y) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  menu->addSection(QIcon(":/quay/icons/quay.svg"), "Quay");
  menu->addAction(QIcon::fromTheme("configure"), "Quay Settings…", this, [this] { showSettings(); });
  menu->addAction(QIcon::fromTheme("view-split-top-bottom"), "Bar Settings…", this, [this] { showSettings("Bar"); });
  auto* s = QuaySettings::self();
  QMenu* style = menu->addMenu(QIcon::fromTheme("preferences-desktop-theme-global"), "Bar Style");
  addChoices(style, {{"frosted", "Acrylic"}, {"fade", "Clear"}}, s->barStyle(),
             [s](const QString& v) { s->setBarStyle(v); });
  QMenu* text = menu->addMenu(QIcon::fromTheme("format-text-color"), "Bar Text");
  addChoices(text, {{"auto", "Adapt to What's Behind It"}, {"light", "Always Light"}, {"dark", "Always Dark"}},
             s->barTextColor(), [s](const QString& v) { s->setBarTextColor(v); });
  menu->addAction(QIcon::fromTheme("systemsettings"), "System Settings", this,
                  [] { QProcess::startDetached("systemsettings", {}); });
  menu->addSeparator();
  for (const QString id : {"lock", "sleep", "restart", "shutdown", "logout"}) {
    const auto* a = findSystemAction(id);
    if (a) menu->addAction(QIcon::fromTheme(a->icon), a->name, this, [id] { runSystemAction(id); });
  }
  menu->winId();
  menu->windowHandle()->setTransientParent(win);
  connect(menu, &QMenu::aboutToHide, this, [this] {
    QTimer::singleShot(0, this, [this] { menuOpen_ = false; emit menuOpenChanged(); });
  });
  menuOpen_ = true;
  emit menuOpenChanged();
  syncLayerPosition(win);
  menu->popup(win->mapToGlobal(QPoint(qRound(x), qRound(y))));
}

void Bridge::showNotificationMenu(QObject* window, qreal x, qreal y, const QVariantMap& info) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win) return;
  auto* s = QuaySettings::self();
  const int id = info.value("id").toInt();
  const QString app = info.value("appName").toString();
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  if (!app.isEmpty()) menu->addSection(app);
  menu->addAction(QIcon::fromTheme("window-close"), "Dismiss", this,
                  [this, id] { emit notificationMenuAction(id, "dismiss"); });
  if (info.value("configurable").toBool())
    menu->addAction(QIcon::fromTheme("configure"), app.isEmpty() ? "Notification Settings for This App…"
                                                                 : QString("Notification Settings for %1…").arg(app),
                    this, [this, id] { emit notificationMenuAction(id, "configure"); });
  menu->addSection(QIcon(":/quay/icons/quay.svg"), "Notifications");
  QMenu* position = menu->addMenu(QIcon::fromTheme("transform-move"), "Position");
  addChoices(position, {{"top-right", "Top Right"}, {"top-left", "Top Left"}, {"top-center", "Top Centre"},
                        {"bottom-right", "Bottom Right"}, {"bottom-left", "Bottom Left"}},
             s->notificationPosition(), [s](const QString& v) { s->setNotificationPosition(v); });
  QMenu* style = menu->addMenu(QIcon::fromTheme("preferences-desktop-theme-global"), "Style");
  addChoices(style, {{"acrylic", "Acrylic (frosted, fades out after it closes)"},
                     {"translucent", "Translucent (no blur, hover brings a fading one back)"}},
             s->notificationStyle(), [s](const QString& v) { s->setNotificationStyle(v); });
  addToggle(menu, "chronometer", "Show Countdown", s->notificationCountdown(),
            [s](bool on) { s->setNotificationCountdown(on); });
  menu->addAction(QIcon::fromTheme("configure"), "Notification Popup Settings…", this,
                  [this] { showSettings("Notifications"); });
  menu->addAction(QIcon::fromTheme("preferences-desktop-notification-bell"), "Do Not Disturb and App Settings…", this,
                  [this] { openSystemSettings("kcm_notifications"); });
  menu->winId();
  menu->windowHandle()->setTransientParent(win);
  connect(menu, &QMenu::aboutToHide, this, [this] {
    QTimer::singleShot(0, this, [this] { menuOpen_ = false; emit menuOpenChanged(); });
  });
  menuOpen_ = true;
  emit menuOpenChanged();
  syncLayerPosition(win);
  menu->popup(win->mapToGlobal(QPoint(qRound(x), qRound(y))));
}

void Bridge::sendTestNotification() {
  static int count = 0;
  auto msg = QDBusMessage::createMethodCall("org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                                            "org.freedesktop.Notifications", "Notify");
  msg << QString("Quay") << uint(0) << QString("quay")
      << QString("Test notification %1").arg(++count)
      << QString("This is how notifications look. Hover to hold it; it fades once the countdown runs out.")
      << QStringList() << QVariantMap{{"desktop-entry", QString("quay")}} << int(-1);
  QDBusConnection::sessionBus().asyncCall(msg);
}

void Bridge::setDockMetrics(qreal thickness, qreal restBand) {
  if (qFuzzyCompare(thickness, thickness_) && qFuzzyCompare(restBand, restBand_)) return;
  thickness_ = thickness;
  restBand_ = restBand;
  emit dockMetricsChanged();
}

void Bridge::grabWindow(QObject* window, const QString& path) {
  if (auto* quick = qobject_cast<QQuickWindow*>(window)) quick->grabWindow().save(path);
}

namespace {

// One screenshot from KWin: it answers the D-Bus call with the image's size and format, then
// writes the pixels into our pipe from its own thread. Calls `done` once, with a null image if
// anything went wrong, then deletes itself.
class BackdropGrab : public QObject {
 public:
  BackdropGrab(int fd, std::function<void(const QImage&)> done, QObject* parent)
      : QObject(parent), fd_(fd), notifier_(fd, QSocketNotifier::Read, this), done_(std::move(done)) {
    connect(&notifier_, &QSocketNotifier::activated, this, [this] { readSome(); });
    QTimer::singleShot(3000, this, [this] { finish(false); });
  }
  ~BackdropGrab() override { ::close(fd_); }
  void setMeta(const QVariantMap& meta) {
    meta_ = meta;
    haveMeta_ = true;
    check();
  }
  void fail() { finish(false); }

 private:
  void readSome() {
    char buf[65536];
    for (;;) {
      const ssize_t n = ::read(fd_, buf, sizeof buf);
      if (n > 0) {
        data_.append(buf, n);
      } else if (n == 0) {
        eof_ = true;
        notifier_.setEnabled(false);
        break;
      } else if (errno != EINTR) {
        if (errno != EAGAIN) eof_ = true;
        break;
      }
    }
    check();
  }
  void check() {
    if (!haveMeta_) return;
    const int w = meta_.value("width").toInt(), h = meta_.value("height").toInt();
    const int stride = meta_.value("stride").toInt();
    if (w <= 0 || h <= 0 || stride <= 0) return finish(false);
    if (data_.size() >= qsizetype(stride) * h) finish(true);
    else if (eof_) finish(false);
  }
  void finish(bool ok) {
    if (finished_) return;
    finished_ = true;
    notifier_.setEnabled(false);
    QImage image;
    if (ok) {
      const auto format = QImage::Format(meta_.value("format").toInt());
      image = QImage(reinterpret_cast<const uchar*>(data_.constData()), meta_.value("width").toInt(),
                     meta_.value("height").toInt(), meta_.value("stride").toInt(), format)
                  .convertToFormat(QImage::Format_RGB32);
    }
    done_(image);
    deleteLater();
  }

  int fd_;
  QSocketNotifier notifier_;
  std::function<void(const QImage&)> done_;
  QByteArray data_;
  QVariantMap meta_;
  bool haveMeta_ = false;
  bool eof_ = false;
  bool finished_ = false;
};

}  // namespace

void Bridge::sampleBackdrop(const QString& tag, qreal x, qreal y, qreal w, qreal h, int columns,
                            const QVariantList& rows) {
  int fds[2];
  if (w < 1 || h < 1 || columns < 1 || rows.isEmpty() || ::pipe2(fds, O_CLOEXEC) != 0) {
    emit backdropSampled(tag, {});
    return;
  }
  // Only our end reads without blocking: KWin's end is a separate file description.
  ::fcntl(fds[0], F_SETFL, ::fcntl(fds[0], F_GETFL) | O_NONBLOCK);
  const qreal logicalH = h;
  auto* grab = new BackdropGrab(fds[0], [this, tag, columns, rows, logicalH](const QImage& image) {
    QVariantList out;
    if (!image.isNull()) {
      for (const QVariant& r : rows) {
        const int y = std::clamp(int(r.toReal() * image.height() / logicalH), 0, image.height() - 1);
        const auto* line = reinterpret_cast<const QRgb*>(image.constScanLine(y));
        QVariantList slices;
        for (int c = 0; c < columns; ++c) {
          const int x0 = c * image.width() / columns, x1 = std::max(x0 + 1, (c + 1) * image.width() / columns);
          qint64 red = 0, green = 0, blue = 0;
          for (int x = x0; x < x1; ++x) {
            red += qRed(line[x]);
            green += qGreen(line[x]);
            blue += qBlue(line[x]);
          }
          const int n = x1 - x0;
          slices << QColor(int(red / n), int(green / n), int(blue / n));
        }
        out << QVariant(slices);
      }
    }
    emit backdropSampled(tag, out);
  }, this);

  QDBusMessage call = QDBusMessage::createMethodCall("org.kde.KWin", "/org/kde/KWin/ScreenShot2",
                                                     "org.kde.KWin.ScreenShot2", "CaptureArea");
  // KWin leaves the caller's own windows out (hide-caller-windows, KWin 6.6), so the bar sees
  // what's behind it, not itself.
  const QVariantMap options{{"include-cursor", false}, {"native-resolution", false}, {"hide-caller-windows", true}};
  call << int(std::floor(x)) << int(std::floor(y)) << uint(std::ceil(w)) << uint(std::ceil(h)) << options
       << QVariant::fromValue(QDBusUnixFileDescriptor(fds[1]));  // a copy goes to KWin
  ::close(fds[1]);
  auto* watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call, 2000), this);
  QPointer<BackdropGrab> guard(grab);
  connect(watcher, &QDBusPendingCallWatcher::finished, this, [guard](QDBusPendingCallWatcher* w) {
    w->deleteLater();
    if (!guard) return;
    const QDBusMessage reply = w->reply();
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
      static bool warned = false;
      if (!warned) {
        warned = true;
        qWarning("Quay: KWin won't share what's behind the bar (%s). quay.desktop needs "
                 "X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2.",
                 qPrintable(reply.errorMessage()));
      }
      guard->fail();
      return;
    }
    guard->setMeta(qdbus_cast<QVariantMap>(reply.arguments().constFirst()));
  });
}

// ---- Menus ----------------------------------------------------------------------------

void Bridge::popup(QMenu* menu, qreal x, qreal y) {
  menu->winId();
  menu->windowHandle()->setTransientParent(view_);
  connect(menu, &QMenu::aboutToHide, this, [this] {
    QTimer::singleShot(0, this, [this] {
      menuOpen_ = false;
      emit menuOpenChanged();
    });
  });
  menuOpen_ = true;
  emit menuOpenChanged();
  syncLayerPosition(view_);
  menu->popup(view_->mapToGlobal(QPoint(qRound(x), qRound(y))));
}

void Bridge::showTaskMenu(qreal x, qreal y, const QVariantMap& info) { popup(buildTaskMenu(info), x, y); }
void Bridge::showItemMenu(qreal x, qreal y, const QVariantMap& info) { popup(buildItemMenu(info), x, y); }
void Bridge::showDockMenu(qreal x, qreal y, int insertIndex) { popup(buildDockMenu(insertIndex), x, y); }

void Bridge::dumpMenu(const QString& kind, const QVariantMap& info, const QString& path) {
  QMenu* menu = kind == "task" ? buildTaskMenu(info) : kind == "item" ? buildItemMenu(info)
                                                                       : buildDockMenu(-1);
  menu->ensurePolished();
  menu->adjustSize();
  menu->grab().save(path);
  menu->deleteLater();
}

QMenu* Bridge::buildTaskMenu(const QVariantMap& info) {
  const int row = info.value("row").toInt();
  const QString id = desktopIdFromUrl(info.value("launcherUrl").toString());
  const DesktopEntry entry = id.isEmpty() ? DesktopEntry{} : findDesktopEntry(id);
  const QVariantList windows = info.value("windows").toList();

  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  menu->setToolTipsVisible(true);
  menu->addSection(icons_->get("task:" + info.value("key").toString()), info.value("name").toString());

  // The app's own actions (its jump list).
  for (const auto& action : entry.actions) {
    const QString exec = action.exec;
    menu->addAction(QIcon::fromTheme(action.icon), action.name, this, [exec] { runExec(exec); });
  }
  if (!entry.actions.isEmpty()) menu->addSeparator();

  // Its windows: pick one to bring it forward.
  for (const auto& w : windows) {
    const QVariantMap window = w.toMap();
    QString title = window.value("title").toString();
    if (title.size() > 60) title = title.left(57) + "…";
    if (window.value("minimized").toBool()) title += "  (minimized)";
    auto* a = menu->addAction(QIcon::fromTheme("window"), title, this, [this, row, window] {
      emit taskMenuAction("activate", row, window.value("child").toInt());
    });
    if (window.value("active").toBool()) {
      QFont bold = a->font();
      bold.setBold(true);
      a->setFont(bold);  // the window that has focus
    }
  }
  if (!windows.isEmpty()) menu->addSeparator();

  if (windows.isEmpty()) {
    menu->addAction(QIcon::fromTheme("system-run"), "Open", this,
                    [this, row] { emit taskMenuAction("activate", row, -1); });
  } else if (info.value("canNewInstance").toBool()) {
    menu->addAction(QIcon::fromTheme("window-new"), "New Window", this,
                    [this, row] { emit taskMenuAction("newInstance", row, -1); });
  }

  if (!id.isEmpty()) {
    addToggle(menu, "window-pin", "Keep in Dock", isPinned(id), [this, id](bool on) { setPinned(id, on); });
  }
  if (!id.isEmpty()) addDrawerMenu(menu, id);
  const QString iconKey = info.value("key").toString().section('#', 0, 0);
  if (!iconKey.isEmpty() && !iconKey.startsWith("row")) {
    menu->addAction(QIcon::fromTheme("preferences-desktop-icons"), "Change Icon…", this,
                    [this, iconKey] { showSettings("Items:icon:" + iconKey); });
    if (!customIcon(iconKey).isEmpty()) {
      menu->addAction(QIcon::fromTheme("edit-undo"), "Use the App's Own Icon", this,
                      [this, iconKey] { setCustomIcon(iconKey, QString()); });
    }
  }

  if (!windows.isEmpty()) {
    menu->addSeparator();
    menu->addAction(QIcon::fromTheme("window-close"),
                    windows.size() > 1 ? QString("Close %1 Windows").arg(windows.size()) : QString("Close"),
                    this, [this, row] { emit taskMenuAction("close", row, -1); });
  }

  // The dock's own options follow right in this menu, under a "Quay" heading.
  menu->addSection(QIcon(":/quay/icons/quay.svg"), "Quay");
  const int index = info.value("index", -1).toInt();
  fillDockMenu(menu, index >= 0 ? index + 1 : -1);
  addSessionActions(menu);
  return menu;
}

QMenu* Bridge::buildItemMenu(const QVariantMap& info) {
  const QString type = info["type"].toString();
  const QString id = info["id"].toString();
  const int index = info["index"].toInt();
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  auto* s = QuaySettings::self();
  QString title = info["name"].toString();
  QIcon icon = QIcon::fromTheme(info["icon"].toString());
  if (type == "widget" && id == "trash") {
    icon = QIcon::fromTheme(trash_->count() > 0 ? "user-trash-full" : "user-trash");
  }
  menu->addSection(icon, title);

  if (type == "widget" && id == "calendar") {
    const QString app = findCalendarApp();
    if (!app.isEmpty()) {
      const auto entry = findDesktopEntry(app);
      menu->addAction(QIcon::fromTheme(entry.icon), "Open " + entry.name, this,
                      [exec = entry.exec] { runExec(exec); });
    }
    menu->addAction(QIcon::fromTheme("view-calendar-month"), "Show This Month", this,
                    [this, key = info["key"]] { command("show-popup", key); });
    addToggle(menu, "view-calendar-week", "Week Numbers", s->calendarWeekNumbers(),
              [](bool on) { QuaySettings::setCalendarWeekNumbers(on); });
  } else if (type == "widget" && id == "weather") {
    menu->addAction(QIcon::fromTheme("view-refresh"), "Refresh Now", this,
                    [this] { command("weather-refresh"); });
    const QString place = s->weatherPlace();
    menu->addAction(QIcon::fromTheme("mark-location"),
                    place.isEmpty() ? QString("Set Location…") : QString("Location: %1…").arg(place), this,
                    [this] { showSettings("Widgets"); });
    if (!place.isEmpty()) {
      const double lat = s->weatherLatitude(), lon = s->weatherLongitude();
      menu->addAction(QIcon::fromTheme("internet-web-browser"), "Open Forecast Map", this, [this, lat, lon] {
        openUrl(QString("https://www.windy.com/?%1,%2,9").arg(lat, 0, 'f', 3).arg(lon, 0, 'f', 3));
      });
    }
    QMenu* units = menu->addMenu(QIcon::fromTheme("measure"), "Units");
    addChoices(units, {{"auto", "From My Locale"}, {"metric", "Metric (°C, km/h)"}, {"imperial", "Imperial (°F, mph)"}},
               s->weatherUnits(), [](const QString& v) { QuaySettings::setWeatherUnits(v); });
    QMenu* anim = menu->addMenu(QIcon::fromTheme("media-playback-start"), "Animation");
    addChoices(anim, {{"always", "Always"}, {"hover", "While the Dock Is in Use"}, {"off", "Off"}},
               s->weatherAnimation(), [](const QString& v) { QuaySettings::setWeatherAnimation(v); });
    addToggle(menu, "temperature-normal", "Temperature on the Icon", s->weatherShowTemperature(),
              [](bool on) { QuaySettings::setWeatherShowTemperature(on); });
  } else if (type == "widget" && id == "trash") {
    const int n = trash_->count();
    menu->addAction(QIcon::fromTheme("document-open-folder"), "Open", this, [this] { openTrash(); });
    auto* empty = menu->addAction(QIcon::fromTheme("trash-empty"), "Empty Trash…", this, [this] { emptyTrash(); });
    empty->setEnabled(n > 0);
    auto* count = menu->addAction(n == 0 ? QString("The Trash is empty") : n == 1 ? QString("1 item")
                                                                                  : QString("%1 items").arg(n));
    count->setEnabled(false);
  } else if (type == "system") {
    menu->addAction(icon, title.endsWith("…") ? title : title, this, [id] { runSystemAction(id); });
  } else if (type == "drawer") {
    menu->addAction(QIcon::fromTheme("document-open-folder"), "Open", this,
                    [this, key = info["key"]] { command("show-popup", key); });
    menu->addAction(QIcon::fromTheme("document-edit"), "Edit Drawer…", this,
                    [this, id] { showSettings("Items:drawer:" + id); });
    menu->addAction(QIcon::fromTheme("edit-rename"), "Rename…", this, [this, id] { askDrawerName(id, -1); });
    QMenu* style = menu->addMenu(QIcon::fromTheme("view-list-icons"), "Style");
    addChoices(style, {{"fan", "Fan (a leaning stack)"}, {"grid", "Grid"}, {"list", "List"}},
               QuaySettings::drawerStyle(), [](const QString& v) { QuaySettings::setDrawerStyle(v); });
    addToggle(menu, "input-mouse", "Open on Hover", QuaySettings::drawerOpenOnHover(),
              [](bool on) { QuaySettings::setDrawerOpenOnHover(on); });
  } else if (type == "folder") {
    const QString url = info["url"].toString();
    const QString path = id;
    menu->addAction(QIcon::fromTheme("document-open-folder"), "Open in File Manager", this, [this, url] { openUrl(url); });
    menu->addAction(QIcon::fromTheme("utilities-terminal"), "Open in Terminal", this,
                    [path] { QProcess::startDetached("konsole", {"--workdir", path}); });
    menu->addSeparator();
    QMenu* opens = menu->addMenu(QIcon::fromTheme("view-list-icons"), "Clicking Opens");
    addChoices(opens, {{"stack", "A Stack of Its Files"}, {"window", "The File Manager"}},
               QuaySettings::folderOpensAs(), [](const QString& v) { QuaySettings::setFolderOpensAs(v); });
    QMenu* sortBy = menu->addMenu(QIcon::fromTheme("view-sort"), "Sort Stack By");
    addChoices(sortBy, {{"date", "Date (Newest First)"}, {"name", "Name"}, {"kind", "Kind"}},
               QuaySettings::folderSort(), [](const QString& v) { QuaySettings::setFolderSort(v); });
    QMenu* style = menu->addMenu(QIcon::fromTheme("view-list-details"), "Stack Style");
    addChoices(style, {{"fan", "Fan"}, {"grid", "Grid"}, {"list", "List"}},
               QuaySettings::drawerStyle(), [](const QString& v) { QuaySettings::setDrawerStyle(v); });
  }

  if (type == "system" || type == "folder" || (type == "widget" && id == "trash")) {
    const QString iconKey = info["key"].toString().section('#', 0, 0);
    menu->addSeparator();
    menu->addAction(QIcon::fromTheme("preferences-desktop-icons"), "Change Icon…", this,
                    [this, iconKey] { showSettings("Items:icon:" + iconKey); });
    if (!customIcon(iconKey).isEmpty()) {
      menu->addAction(QIcon::fromTheme("edit-undo"), "Use the Usual Icon", this,
                      [this, iconKey] { setCustomIcon(iconKey, QString()); });
    }
  }

  if (index >= 0) {
    menu->addSeparator();
    const QString remove = type == "separator" ? "Remove Separator"
                           : type == "space"   ? "Remove Blank Space"
                                               : "Remove from Dock";
    menu->addAction(QIcon::fromTheme("list-remove"), remove, this, [this, index] {
      command("poof-item", index);  // the dock plays the poof, then removes it
    });
  }
  menu->addSection(QIcon(":/quay/icons/quay.svg"), "Quay");
  fillDockMenu(menu, index >= 0 ? index + 1 : -1);
  addSessionActions(menu);
  return menu;
}

QMenu* Bridge::buildDockMenu(int insertIndex) {
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  menu->addSection(QIcon(":/quay/icons/quay.svg"), "Quay");
  fillDockMenu(menu, insertIndex);
  addSessionActions(menu);
  return menu;
}

void Bridge::addSessionActions(QMenu* menu) {
  if (!QuaySettings::menuSessionActions()) return;
  menu->addSeparator();
  for (const QString id : {"logout", "restart", "shutdown"}) {
    const auto* a = findSystemAction(id);
    if (a) menu->addAction(QIcon::fromTheme(a->icon), a->name, this, [id] { runSystemAction(id); });
  }
}

void Bridge::addToDockMenu(QMenu* add, int insertIndex) {
  add->addAction(QIcon::fromTheme("applications-all-symbolic", QIcon::fromTheme("list-add")),
                 "Application…", this, [this] { showSettings("Items:add"); });
  add->addSeparator();
  add->addAction(QIcon::fromTheme("distribute-horizontal-gap", QIcon::fromTheme("format-separator")),
                 "Separator", this, [this, insertIndex] { insertItem(insertIndex, "|"); });
  add->addAction(QIcon::fromTheme("distribute-horizontal-equal", QIcon::fromTheme("list-add")),
                 "Blank Space", this, [this, insertIndex] { insertItem(insertIndex, "space"); });
  add->addAction(QIcon::fromTheme("folder-open"), "New Drawer…", this,
                 [this, insertIndex] { askDrawerName(QString(), insertIndex); });
  add->addSeparator();

  struct Widget { QString raw, name, icon; };
  for (const Widget& w : {Widget{"quay:calendar", "Calendar", "view-calendar"},
                          Widget{"quay:weather", "Weather", "weather-few-clouds"},
                          Widget{"quay:trash", "Trash", "user-trash"}}) {
    const int at = indexOfRaw(w.raw);
    addToggle(add, w.icon, w.name, at >= 0, [this, raw = w.raw](bool on) {
      const int now = indexOfRaw(raw);
      if (on && now < 0) insertItem(-1, raw);
      if (!on && now >= 0) command("poof-item", now);
    });
  }
  add->addSeparator();

  QMenu* system = add->addMenu(QIcon::fromTheme("preferences-system"), "System");
  for (const auto& a : systemActions()) {
    const QString raw = "system:" + a.id;
    addToggle(system, a.icon, a.name, indexOfRaw(raw) >= 0, [this, raw, insertIndex](bool on) {
      const int now = indexOfRaw(raw);
      if (on && now < 0) insertItem(insertIndex, raw);
      if (!on && now >= 0) command("poof-item", now);
    });
  }

  QMenu* places = add->addMenu(QIcon::fromTheme("folder"), "Places");
  const QList<QPair<QString, QString>> folders = {
      {QDir::homePath(), "Home"},
      {QStandardPaths::writableLocation(QStandardPaths::DesktopLocation), "Desktop"},
      {QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation), "Documents"},
      {QStandardPaths::writableLocation(QStandardPaths::DownloadLocation), "Downloads"},
      {QStandardPaths::writableLocation(QStandardPaths::MusicLocation), "Music"},
      {QStandardPaths::writableLocation(QStandardPaths::PicturesLocation), "Pictures"},
      {QStandardPaths::writableLocation(QStandardPaths::MoviesLocation), "Videos"},
  };
  for (const auto& [path, name] : folders) {
    if (path.isEmpty() || !QFileInfo(path).isDir()) continue;
    const QString raw = "folder:" + QDir::cleanPath(path);
    addToggle(places, folderIcon(path), name, indexOfRaw(raw) >= 0, [this, raw, insertIndex](bool on) {
      const int now = indexOfRaw(raw);
      if (on && now < 0) insertItem(insertIndex, raw);
      if (!on && now >= 0) command("poof-item", now);
    });
  }
  places->addSeparator();
  places->addAction(QIcon::fromTheme("folder-open"), "Other Folder…", this,
                    [this, insertIndex] { chooseFolder(insertIndex); });
}

void Bridge::fillDockMenu(QMenu* menu, int insertIndex) {
  auto* s = QuaySettings::self();
  addToDockMenu(menu->addMenu(QIcon::fromTheme("list-add"), "Add to Dock"), insertIndex);
  menu->addSeparator();

  // Size: keeps the magnification ratio, so the zoom grows with the icons.
  QMenu* size = menu->addMenu(QIcon::fromTheme("zoom-fit-best"), "Icon Size");
  auto setSize = [](int v) {
    const double ratio = double(QuaySettings::zoomSize()) / qMax(1, QuaySettings::iconSize());
    QuaySettings::setIconSize(v);
    QuaySettings::setZoomSize(qBound(16, int(std::lround(v * ratio)), 320));
  };
  addSlider(size, "Size", 16, 128, 2, s->iconSize(), [](int v) { return QString("%1 px").arg(v); }, setSize);
  size->addSeparator();
  addChoices(size, {{"32", "Small"}, {"48", "Medium"}, {"64", "Large"}, {"96", "Huge"}},
             QString::number(s->iconSize()), [setSize](const QString& v) { setSize(v.toInt()); });

  QMenu* zoom = menu->addMenu(QIcon::fromTheme("zoom-in"), "Magnification");
  const int ratio = qRound(100.0 * s->zoomSize() / qMax(1, s->iconSize()));
  auto setRatio = [](int percent) {
    QuaySettings::setZoomSize(qBound(16, int(std::lround(QuaySettings::iconSize() * percent / 100.0)), 320));
  };
  addSlider(zoom, "Magnify", 100, 400, 5, ratio,
            [](int v) { return v <= 100 ? QString("Off") : QString("%1×").arg(v / 100.0, 0, 'f', 2); }, setRatio);
  addSlider(zoom, "Reach", 10, 80, 5, qRound(s->zoomReach() * 10),
            [](int v) { return QString("%1 icons").arg(v / 10.0, 0, 'f', 1); },
            [](int v) { QuaySettings::setZoomReach(v / 10.0); });
  zoom->addSeparator();
  const QString nearest = ratio <= 105 ? "100" : ratio < 175 ? "150" : ratio < 250 ? "200" : ratio < 350 ? "300" : "400";
  addChoices(zoom, {{"100", "Off"}, {"150", "Subtle"}, {"200", "Classic"}, {"300", "Big"}, {"400", "Showboat"}},
             nearest, [setRatio](const QString& v) { setRatio(v.toInt()); });
  zoom->addSeparator();
  zoom->addAction(QIcon::fromTheme("configure"), "Magnification Settings…", this,
                  [this] { showSettings("Magnification"); });

  QMenu* position = menu->addMenu(QIcon::fromTheme("transform-move"), "Position");
  addChoices(position, {{"left", "Left"}, {"bottom", "Bottom"}, {"right", "Right"}}, s->edge(),
             [](const QString& v) { QuaySettings::setEdge(v); });
  position->addSeparator();
  auto* clear = addToggle(position, "window", "Keep Windows Clear of the Dock", s->reserveSpace(),
                          [](bool on) { QuaySettings::setReserveSpace(on); });
  if (s->autoHide() != "off") {
    clear->setEnabled(false);
    clear->setToolTip("Not while the dock hides itself");
  }

  QMenu* hiding = menu->addMenu(QIcon::fromTheme("view-hidden"), "Hiding");
  addChoices(hiding, {{"off", "Never Hide"}, {"always", "Always Hide"},
                      {"dodge", "Hide When a Window Overlaps"},
                      {"dodge-active", "Hide When the Focused Window Overlaps"}},
             s->autoHide(), [](const QString& v) { QuaySettings::setAutoHide(v); });
  hiding->addSeparator();
  addSlider(hiding, "Show after", 0, 2000, 50, s->showDelayMs(), ms, [](int v) { QuaySettings::setShowDelayMs(v); });
  addSlider(hiding, "Hide after", 0, 5000, 100, s->hideDelayMs(), ms, [](int v) { QuaySettings::setHideDelayMs(v); });
  hiding->addSeparator();
  addChoices(hiding, {{"slide", "Slide Away"}, {"fade", "Fade Away"}, {"slide-fade", "Slide and Fade"},
                      {"ghost", "Fade to a Ghost"}, {"shrink", "Shrink Into the Edge"}},
             s->hideStyle(), [](const QString& v) { QuaySettings::setHideStyle(v); });
  if (s->hideStyle() == "ghost") {
    addSlider(hiding, "Ghost", 0, 90, 5, qRound(s->ghostOpacity() * 100),
              [](int v) { return QString("%1%").arg(v); }, [](int v) { QuaySettings::setGhostOpacity(v / 100.0); });
  }

  QMenu* style = menu->addMenu(QIcon::fromTheme("preferences-desktop-theme-global"), "Style");
  QMenu* background = style->addMenu(QIcon::fromTheme("preferences-desktop-wallpaper"), "Background");
  addChoices(background, {{"none", "None"}, {"glass", "Glass"}, {"frosted", "Frosted"}, {"shelf", "Glass Shelf"}},
             s->background(), [](const QString& v) { QuaySettings::setBackground(v); });
  QMenu* indicators = style->addMenu(QIcon::fromTheme("media-record"), "Running Indicators");
  addChoices(indicators, {{"dot", "Dot"}, {"dots", "One Dot per Window"}, {"line", "Line"},
                          {"glow", "Glow"}, {"none", "None"}},
             s->indicatorStyle(), [](const QString& v) { QuaySettings::setIndicatorStyle(v); });
  addToggle(style, "starred-symbolic", "Highlight the Focused App", s->activeIndicator(),
            [](bool on) { QuaySettings::setActiveIndicator(on); });
  addToggle(style, "object-flip-vertical", "Reflections", s->reflection(),
            [](bool on) { QuaySettings::setReflection(on); });
  addToggle(style, "label", "App Names", s->showTooltips(), [](bool on) { QuaySettings::setShowTooltips(on); });
  style->addSeparator();
  addSlider(style, "Resting opacity", 5, 100, 5, qRound(s->restOpacity() * 100),
            [](int v) { return QString("%1%").arg(v); }, [](int v) { QuaySettings::setRestOpacity(v / 100.0); });

  QMenu* presets = menu->addMenu(QIcon::fromTheme("games-config-theme", QIcon::fromTheme("bookmarks")), "Presets");
  const QString current = presets_->current();
  auto* group = new QActionGroup(presets);
  bool userHeader = false;
  for (const auto& v : presets_->list()) {
    const QVariantMap p = v.toMap();
    if (p["builtin"].toBool() && p["domains"].toStringList().contains("Desktop")) continue;  // looks live in Settings
    if (!p["builtin"].toBool() && !userHeader) {
      presets->addSection("Yours");
      userHeader = true;
    }
    auto* a = presets->addAction(p["name"].toString());
    a->setToolTip(p["description"].toString());
    a->setCheckable(true);
    a->setChecked(p["current"].toBool());
    group->addAction(a);
    connect(a, &QAction::triggered, this, [this, id = p["id"].toString()] { presets_->apply(id); });
  }
  presets->setToolTipsVisible(true);
  presets->addSeparator();
  presets->addAction(QIcon::fromTheme("document-save-as"), "Save Current Settings as a Preset…", this,
                     [this] { askPresetName(); });
  presets->addAction(QIcon::fromTheme("configure"), "Manage Presets…", this, [this] { showSettings("Presets"); });

  menu->addSeparator();
  addToggle(menu, s->lockIcons() ? "object-locked" : "object-unlocked", "Lock Icons", s->lockIcons(),
            [](bool on) { QuaySettings::setLockIcons(on); });
  menu->addSeparator();
  menu->addAction(QIcon::fromTheme("configure"), "Quay Settings…", this, [this] { showSettings(); });
}

void Bridge::askPresetName() {
  auto* dialog = new QInputDialog;
  dialog->setWindowTitle("Save Preset");
  dialog->setWindowIcon(QIcon(":/quay/icons/quay.svg"));
  dialog->setLabelText("Save the dock's current look and feel (and the Blur Out and Magic Lamp settings) as:");
  dialog->setTextValue("My Preset");
  dialog->setAttribute(Qt::WA_DeleteOnClose);
  connect(dialog, &QInputDialog::textValueSelected, this, [this](const QString& name) {
    presets_->saveCurrent(name);
  });
  dialog->open();
}

void Bridge::chooseFolder(int insertIndex) {
  auto* dialog = new QFileDialog(nullptr, "Add a Folder to the Dock", QDir::homePath());
  dialog->setFileMode(QFileDialog::Directory);
  dialog->setOption(QFileDialog::ShowDirsOnly);
  dialog->setAttribute(Qt::WA_DeleteOnClose);
  connect(dialog, &QFileDialog::fileSelected, this, [this, insertIndex](const QString& dir) {
    if (!dir.isEmpty()) insertItem(insertIndex, "folder:" + QDir::cleanPath(dir));
  });
  dialog->open();
}

// ---- Settings window ------------------------------------------------------------------

void Bridge::closeSettings() {
  if (settingsEngine_) {
    for (auto* object : settingsEngine_->rootObjects()) {
      if (auto* window = qobject_cast<QWindow*>(object)) window->close();
    }
  }
}

void Bridge::showSettings(const QString& page) {
  // Dev builds start a fresh engine whenever the window was closed, so QML edits show up.
  if (QUAY_DEV_BUILD && settingsEngine_) {
    bool anyVisible = false;
    for (auto* object : settingsEngine_->rootObjects()) {
      if (auto* window = qobject_cast<QWindow*>(object)) anyVisible |= window->isVisible();
    }
    if (!anyVisible) {
      settingsEngine_->deleteLater();
      settingsEngine_ = nullptr;
    }
  }
  if (!page.isEmpty()) {
    QTimer::singleShot(settingsEngine_ ? 0 : 500, this, [this, page] {
      if (!settingsEngine_) return;
      for (auto* object : settingsEngine_->rootObjects()) {
        QMetaObject::invokeMethod(object, "showPage", Q_ARG(QVariant, page));
      }
    });
  }
  if (!settingsEngine_) {
    settingsEngine_ = new QQmlApplicationEngine(this);
    // KDE's QML components call i18n(); this provides it.
    settingsEngine_->rootContext()->setContextObject(new KLocalizedQmlContext(settingsEngine_));
    auto* context = settingsEngine_->rootContext();
    context->setContextProperty("settings", QuaySettings::self());
    context->setContextProperty("kwin", kwin_);
    context->setContextProperty("bridge", this);
    context->setContextProperty("presets", presets_);
    settingsEngine_->load(QUrl(QStringLiteral(QUAY_SETTINGS_QML_URL "/SettingsWindow.qml")));
    return;
  }
  for (auto* object : settingsEngine_->rootObjects()) {
    if (auto* window = qobject_cast<QWindow*>(object)) {
      window->show();
      window->raise();
      window->requestActivate();
    }
  }
}

// ---- Badges ---------------------------------------------------------------------------

void Bridge::onLauncherEntryUpdate(const QString& appUri, const QVariantMap& properties) {
  QString key = appUri;
  if (key.startsWith("application://")) key = key.mid(14);
  key = key.toLower();
  if (key.isEmpty()) return;
  QVariantMap& entry = badges_[key];
  static const QHash<QString, QString> names = {{"count", "count"},
                                                {"count-visible", "countVisible"},
                                                {"progress", "progress"},
                                                {"progress-visible", "progressVisible"},
                                                {"urgent", "urgent"}};
  for (auto it = properties.begin(); it != properties.end(); ++it) {
    if (names.contains(it.key())) entry[names[it.key()]] = it.value();
  }
  if (calledFromDBus()) {
    const QString sender = message().service();
    badgeOwners_[key] = sender;
    if (!badgeSenders_.watchedServices().contains(sender)) badgeSenders_.addWatchedService(sender);
  }
  ++badgeRevision_;
  emit badgesChanged();
}

// ---- Which window is under the pointer (for the bar's menus) --------------------------
// Only KWin knows where the pointer is over other apps' windows, so a tiny KWin script reports
// the topmost window under it over D-Bus, whenever that changes.
void Bridge::setPointerWatch(bool on) {
  const QString name = QUAY_DEV_BUILD ? "quay-pointer-dev" : "quay-pointer";
  const QString service = QUAY_DEV_BUILD ? "org.kde.Quay.Dev" : "org.kde.Quay";
  loadKWinScript(name, on ? QStringLiteral(R"JS(// Written by Quay: tells it which window is under the pointer.
let last = "";
function report() {
    const p = workspace.cursorPos;
    const order = workspace.stackingOrder;
    let id = "desktop";
    for (let i = order.length - 1; i >= 0; --i) {
        const w = order[i];
        if (w.minimized || w.deleted || w.hidden) continue;
        if (!w.onAllDesktops && !w.desktops.some(d => d.id === workspace.currentDesktop.id)) continue;
        const g = w.frameGeometry;
        if (p.x < g.x || p.x >= g.x + g.width || p.y < g.y || p.y >= g.y + g.height) continue;
        if (w.desktopWindow) { id = "desktop"; break; }
        if (w.dock || w.popupWindow || w.specialWindow || w.outline) { id = "panel"; break; }
        if (!w.normalWindow && !w.dialog) continue;
        id = w.internalId.toString();
        break;
    }
    if (id === last) return;
    last = id;
    callDBus("%1", "/Quay", "org.kde.Quay", "PointerWindow", id);
}
workspace.cursorPosChanged.connect(report);
)JS").arg(service) : QString());
}

// "Add to Drawer ▸": each drawer, then New Drawer…
void Bridge::addDrawerMenu(QMenu* menu, const QString& id) {
  QMenu* drawerMenu = menu->addMenu(QIcon::fromTheme("folder-open"), "Add to Drawer");
  for (const auto& name : drawerNames()) {
    auto* a = drawerMenu->addAction(name, this, [this, name, id] { addToDrawer(name, id); });
    a->setEnabled(!drawers().value(name).contains(id));
  }
  if (!drawerNames().isEmpty()) drawerMenu->addSeparator();
  drawerMenu->addAction(QIcon::fromTheme("list-add"), "New Drawer…", this, [this, id] {
    auto* dialog = new QInputDialog;
    dialog->setWindowTitle("New Drawer");
    dialog->setLabelText("A drawer holds a group of apps. Name it:");
    dialog->setTextValue("Apps");
    dialog->setAttribute(Qt::WA_DeleteOnClose);
    connect(dialog, &QInputDialog::textValueSelected, this, [this, id](const QString& name) {
      createDrawer(name, -1);
      addToDrawer(name.trimmed(), id);
    });
    dialog->open();
  });
}

// Right-click on an app in Launchpad.
void Bridge::showAppMenu(QObject* window, const QString& id, qreal x, qreal y) {
  auto* win = qobject_cast<QWindow*>(window);
  if (!win || id.isEmpty()) return;
  const DesktopEntry entry = findDesktopEntry(id);
  auto* menu = new QMenu;
  menu->setAttribute(Qt::WA_DeleteOnClose);
  menu->addSection(QIcon::fromTheme(entry.icon), entry.name.isEmpty() ? id : entry.name);
  menu->addAction(QIcon::fromTheme("system-run"), "Open", this, [this, id] {
    launchApp(id);
    command("launchpad-close");
  });
  menu->addSeparator();
  if (isPinned(id))
    menu->addAction(QIcon::fromTheme("list-remove"), "Remove from Dock", this, [this, id] { setPinned(id, false); });
  else
    menu->addAction(QIcon::fromTheme("list-add"), "Add to Dock", this, [this, id] { setPinned(id, true); });
  addDrawerMenu(menu, id);
  menu->winId();
  menu->windowHandle()->setTransientParent(win);
  syncLayerPosition(win);
  menu->popup(win->mapToGlobal(QPoint(qRound(x), qRound(y))));
}

void syncLayerPosition(QWindow* win) {
  if (!win || !win->screen()) return;
  auto* l = LayerShellQt::Window::get(win);
  const auto a = l->anchors();
  const QMargins m = l->margins();
  const QRect sg = win->screen()->geometry();
  const int w = win->width(), h = win->height();
  const bool left = a.testFlag(LayerShellQt::Window::AnchorLeft), right = a.testFlag(LayerShellQt::Window::AnchorRight);
  const bool top = a.testFlag(LayerShellQt::Window::AnchorTop), bottom = a.testFlag(LayerShellQt::Window::AnchorBottom);
  const int x = left ? sg.x() + m.left() : right ? sg.x() + sg.width() - m.right() - w : sg.x() + (sg.width() - w) / 2;
  const int y = top ? sg.y() + m.top() : bottom ? sg.y() + sg.height() - m.bottom() - h : sg.y() + (sg.height() - h) / 2;
  if (win->position() != QPoint(x, y)) win->setPosition(x, y);
}

QVariantMap Bridge::nightLight() const {
  QDBusInterface nl("org.kde.KWin", "/org/kde/KWin/NightLight", "org.kde.KWin.NightLight");
  if (!nl.isValid()) return {{"available", false}};
  return {{"available", nl.property("available")},
          {"enabled", nl.property("enabled")},
          {"running", nl.property("running")},
          {"temperature", nl.property("currentTemperature")},
          {"daylight", nl.property("daylight")}};
}

void Bridge::setNightLight(bool on) {
  KConfigGroup group(KSharedConfig::openConfig("kwinrc", KConfig::NoGlobals), "NightColor");
  group.writeEntry("Active", on, KConfig::Notify | KConfig::Persistent);
  group.sync();
}

static QDBusInterface powerProfileInterface() {
  return QDBusInterface("org.kde.Solid.PowerManagement", "/org/kde/Solid/PowerManagement/Actions/PowerProfile",
                        "org.kde.Solid.PowerManagement.Actions.PowerProfile");
}

QVariantMap Bridge::powerProfile() const {
  QDBusInterface pp = powerProfileInterface();
  const QDBusReply<QStringList> choices = pp.call("profileChoices");
  if (!choices.isValid() || choices.value().isEmpty()) return {{"available", false}};
  const QDBusReply<QString> current = pp.call("currentProfile");
  const QDBusReply<QString> inhibited = pp.call("performanceInhibitedReason");
  const QDBusReply<QString> degraded = pp.call("performanceDegradedReason");
  return {{"available", true},
          {"choices", choices.value()},
          {"current", current.value()},
          {"inhibited", inhibited.value()},
          {"degraded", degraded.value()}};
}

QString Bridge::setPowerProfile(const QString& profile) {
  QDBusInterface pp = powerProfileInterface();
  const QDBusMessage reply = pp.call("setProfile", profile);
  if (reply.type() != QDBusMessage::ErrorMessage) return {};
  const QString why = reply.errorMessage();
  // power-profiles-daemon can't change the CPU's boost setting when the firmware has it off.
  if (why.contains("boost")) return QStringLiteral("CPU boost is off in the BIOS");
  return why.isEmpty() ? QStringLiteral("Couldn't switch") : why;
}

void Bridge::setKeepAwake(bool on) {
  QDBusInterface agent("org.kde.Solid.PowerManagement.PolicyAgent", "/org/kde/Solid/PowerManagement/PolicyAgent",
                       "org.kde.Solid.PowerManagement.PolicyAgent");
  if (on && awakeCookie_ == 0) {
    // 1 = sleep, 4 = screen dimming/off and locking. Released if Quay quits.
    const QDBusReply<uint> reply = agent.call("AddInhibition", 1u | 4u, QString("Quay"), QString("Keep Awake is on"));
    if (reply.isValid()) awakeCookie_ = reply.value();
  } else if (!on && awakeCookie_ != 0) {
    agent.call("ReleaseInhibition", awakeCookie_);
    awakeCookie_ = 0;
  }
}
