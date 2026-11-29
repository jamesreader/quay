#include "kwineffects.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>

#include <KConfigGroup>

KWinEffects::KWinEffects(QObject* parent)
    : QObject(parent), config_(KSharedConfig::openConfig("kwinrc", KConfig::NoGlobals)) {
  timer_.setSingleShot(true);
  timer_.setInterval(250);
  connect(&timer_, &QTimer::timeout, this, &KWinEffects::flush);
}

QVariant KWinEffects::value(const QString& group, const QString& key,
                            const QVariant& fallback) const {
  config_->reparseConfiguration();
  const KConfigGroup g(config_, group);
  if (!g.hasKey(key)) {
    return fallback;
  }
  // Return the stored text converted to the fallback's type (QML passes numbers as double).
  QVariant stored = g.readEntry(key, QString());
  if (fallback.isValid() && stored.canConvert(fallback.metaType())) {
    if (fallback.typeId() == QMetaType::Bool) {
      return stored.toString() == "true" || stored.toString() == "1";
    }
    stored.convert(fallback.metaType());
  }
  return stored;
}

void KWinEffects::writeEntry(const QString& group, const QString& key, const QVariant& value) {
  KConfigGroup g(config_, group);
  if (value.typeId() == QMetaType::Double) {
    const double d = value.toDouble();
    if (d == static_cast<double>(static_cast<qint64>(d))) {
      g.writeEntry(key, static_cast<qint64>(d));  // write 380, not 380.0
    } else {
      g.writeEntry(key, d);
    }
  } else {
    g.writeEntry(key, value);
  }
  config_->sync();
  emit changed();
}

void KWinEffects::setValue(const QString& group, const QString& key, const QVariant& value,
                           const QString& effectId) {
  writeEntry(group, key, value);
  if (effectId.isEmpty()) {
    pendingReconfigure_ = true;
  } else {
    pendingEffects_.insert(effectId);
  }
  timer_.start();
}

void KWinEffects::setOption(const QString& group, const QString& key, const QVariant& value) {
  writeEntry(group, key, value);
  pendingReconfigure_ = true;
  timer_.start();
}

void KWinEffects::resetOption(const QString& group, const QString& key) {
  KConfigGroup g(config_, group);
  g.deleteEntry(key);
  config_->sync();
  emit changed();
  pendingReconfigure_ = true;
  timer_.start();
}

bool KWinEffects::effectEnabled(const QString& effectId, bool enabledByDefault) const {
  return value("Plugins", effectId + "Enabled", enabledByDefault).toBool();
}

void KWinEffects::setEffectEnabled(const QString& effectId, bool enabled) {
  writeEntry("Plugins", effectId + "Enabled", enabled);
  auto message = QDBusMessage::createMethodCall("org.kde.KWin", "/Effects", "org.kde.kwin.Effects",
                                                enabled ? "loadEffect" : "unloadEffect");
  message << effectId;
  QDBusConnection::sessionBus().asyncCall(message);
}

QVariantMap KWinEffects::blurOutDefaults() const {
  return {{"CloseDuration", 380}, {"OpenDuration", 320},       {"CloseBlurRadius", 28},
          {"OpenBlurRadius", 28}, {"CloseScale", 1.04},        {"OpenScale", 1.04},
          {"CloseCurve", "Linear"}, {"OpenCurve", "Linear"},   {"CloseFadeStart", 0.2},
          {"OpenFadeStart", 0.2}, {"Glow", 0.0},               {"AnimateOpen", true},
          {"CloseStyle", "blur"}, {"OpenStyle", "blur"}};
}

void KWinEffects::flush() {
  for (const auto& effectId : std::as_const(pendingEffects_)) {
    auto message = QDBusMessage::createMethodCall("org.kde.KWin", "/Effects",
                                                  "org.kde.kwin.Effects", "reconfigureEffect");
    message << effectId;
    QDBusConnection::sessionBus().asyncCall(message);
  }
  pendingEffects_.clear();
  if (pendingReconfigure_) {
    pendingReconfigure_ = false;
    QDBusConnection::sessionBus().asyncCall(
        QDBusMessage::createMethodCall("org.kde.KWin", "/KWin", "org.kde.KWin", "reconfigure"));
  }
}
