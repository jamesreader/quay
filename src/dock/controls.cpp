#include "controls.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusVariant>
#include <QProcess>
#include <QRegularExpression>

namespace {
const char* kBrightness = "org.kde.ScreenBrightness";
const char* kDisplay = "/org/kde/ScreenBrightness/display0";

QVariant brightnessProperty(const QString& name) {
  auto m = QDBusMessage::createMethodCall(kBrightness, kDisplay, "org.freedesktop.DBus.Properties", "Get");
  m << QString("org.kde.ScreenBrightness.Display") << name;
  const QDBusMessage reply = QDBusConnection::sessionBus().call(m, QDBus::Block, 500);
  if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) return {};
  return reply.arguments().first().value<QDBusVariant>().variant();
}
}  // namespace

Controls::Controls(QObject* parent) : QObject(parent) {
  // Dragging the slider sends many values; apply the latest one every 60 ms.
  volumeTimer_.setInterval(60);
  volumeTimer_.setSingleShot(true);
  connect(&volumeTimer_, &QTimer::timeout, this, [this] {
    if (pendingVolume_ < 0) return;
    QProcess::startDetached("wpctl", {"set-volume", "@DEFAULT_AUDIO_SINK@", QString::number(pendingVolume_, 'f', 2)});
    pendingVolume_ = -1;
  });
  refresh();
}

void Controls::refresh() {
  readSound();
  readBrightness();
}

void Controls::readSound() {
  QProcess p;
  p.start("wpctl", {"get-volume", "@DEFAULT_AUDIO_SINK@"});
  if (!p.waitForFinished(500)) return;
  const QString out = QString::fromUtf8(p.readAllStandardOutput());
  const auto m = QRegularExpression("Volume:\\s*([0-9.]+)").match(out);
  if (m.hasMatch()) volume_ = m.captured(1).toDouble();
  muted_ = out.contains("[MUTED]");
  emit soundChanged();
}

void Controls::readBrightness() {
  maxBrightness_ = brightnessProperty("MaxBrightness").toInt();
  brightness_ = brightnessProperty("Brightness").toInt();
  emit brightnessChanged();
}

void Controls::setVolume(double v) {
  volume_ = qBound(0.0, v, 1.5);
  pendingVolume_ = volume_;
  if (!volumeTimer_.isActive()) volumeTimer_.start();
  if (muted_ && volume_ > 0) toggleMute();
  emit soundChanged();
}

void Controls::toggleMute() {
  muted_ = !muted_;
  QProcess::startDetached("wpctl", {"set-mute", "@DEFAULT_AUDIO_SINK@", muted_ ? "1" : "0"});
  emit soundChanged();
}

void Controls::setBrightness(double v) {
  if (maxBrightness_ <= 0) return;
  brightness_ = qRound(qBound(0.0, v, 1.0) * maxBrightness_);
  auto m = QDBusMessage::createMethodCall(kBrightness, kDisplay, "org.kde.ScreenBrightness.Display", "SetBrightness");
  m << brightness_ << uint(0);
  QDBusConnection::sessionBus().asyncCall(m);
  emit brightnessChanged();
}

void Controls::run(const QString& program, const QStringList& args) { QProcess::startDetached(program, args); }
