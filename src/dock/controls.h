// Sound and screen brightness for the control centre: the default output's volume through
// PipeWire's wpctl, and brightness through KDE's org.kde.ScreenBrightness service.

#pragma once

#include <QObject>
#include <QTimer>

class Controls : public QObject {
  Q_OBJECT
  Q_PROPERTY(double volume READ volume NOTIFY soundChanged)
  Q_PROPERTY(bool muted READ muted NOTIFY soundChanged)
  Q_PROPERTY(bool hasBrightness READ hasBrightness NOTIFY brightnessChanged)
  Q_PROPERTY(double brightness READ brightness NOTIFY brightnessChanged)

 public:
  explicit Controls(QObject* parent = nullptr);
  double volume() const { return volume_; }
  bool muted() const { return muted_; }
  bool hasBrightness() const { return maxBrightness_ > 0; }
  double brightness() const { return maxBrightness_ > 0 ? double(brightness_) / maxBrightness_ : 0; }

  // Re-read everything (the control centre calls this when it opens).
  Q_INVOKABLE void refresh();
  Q_INVOKABLE void setVolume(double v);   // 0..1.5
  Q_INVOKABLE void toggleMute();
  Q_INVOKABLE void setBrightness(double v);  // 0..1
  Q_INVOKABLE void run(const QString& program, const QStringList& args);

 signals:
  void soundChanged();
  void brightnessChanged();

 private:
  void readSound();
  void readBrightness();
  double volume_ = 0;
  bool muted_ = false;
  int brightness_ = 0;
  int maxBrightness_ = 0;
  double pendingVolume_ = -1;
  QTimer volumeTimer_;
};
