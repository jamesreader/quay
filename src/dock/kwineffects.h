// Reads and writes KWin settings in kwinrc for the settings window and presets:
//  - effect settings (Blur Out, Magic Lamp), reloading the effect after a change
//  - KWin options such as the screen edge timings, reconfiguring KWin after a change
//  - whether an effect (like the Screen Edge glow) is enabled
// Every write is debounced, so dragging a slider doesn't reload KWin on every step.

#pragma once

#include <QObject>
#include <QSet>
#include <QTimer>
#include <QVariant>
#include <QVariantMap>

#include <KSharedConfig>

class KWinEffects : public QObject {
  Q_OBJECT

 public:
  explicit KWinEffects(QObject* parent = nullptr);

  // value("Effect-blurout", "CloseDuration", 380); also any other kwinrc group.
  Q_INVOKABLE QVariant value(const QString& group, const QString& key,
                             const QVariant& fallback) const;
  // Writes an effect setting, then reloads `effectId` in KWin shortly after.
  Q_INVOKABLE void setValue(const QString& group, const QString& key, const QVariant& value,
                            const QString& effectId);
  // Writes a KWin option (e.g. [Windows] ElectricBorderDelay), then asks KWin to reload
  // its configuration shortly after.
  Q_INVOKABLE void setOption(const QString& group, const QString& key, const QVariant& value);
  // Removes a KWin option so KWin's default applies again.
  Q_INVOKABLE void resetOption(const QString& group, const QString& key);

  // [Plugins] <id>Enabled, falling back to whether KWin enables it by default.
  Q_INVOKABLE bool effectEnabled(const QString& effectId, bool enabledByDefault) const;
  Q_INVOKABLE void setEffectEnabled(const QString& effectId, bool enabled);

  // Blur Out's settings and their defaults (also used by presets).
  Q_INVOKABLE QVariantMap blurOutDefaults() const;

 signals:
  void changed();

 private:
  void flush();
  void writeEntry(const QString& group, const QString& key, const QVariant& value);

  KSharedConfigPtr config_;
  QTimer timer_;
  QSet<QString> pendingEffects_;
  bool pendingReconfigure_ = false;
};
