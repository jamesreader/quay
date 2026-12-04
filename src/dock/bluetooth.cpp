#include "bluetooth.h"

#include <QDBusConnection>
#include <QDBusError>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QRandomGenerator>

namespace {

constexpr auto kBluez = "org.bluez";
constexpr auto kDevice = "org.bluez.Device1";
constexpr auto kProps = "org.freedesktop.DBus.Properties";
constexpr auto kAgentPath = "/org/kde/quay/BluetoothAgent";

QDBusConnection bus() { return QDBusConnection::systemBus(); }

QString deviceProperty(const QString& device, const QString& name) {
  auto get = QDBusMessage::createMethodCall(kBluez, device, kProps, "Get");
  get << QString(kDevice) << name;
  const QDBusMessage reply = bus().call(get, QDBus::Block, 1000);
  if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) return {};
  return reply.arguments().first().value<QDBusVariant>().variant().toString();
}

// Failures that aren't: it was already paired, connected or gone.
bool harmless(const QDBusError& e) {
  const QString n = e.name();
  return n.endsWith(".AlreadyExists") || n.endsWith(".AlreadyConnected") || n.endsWith(".NotConnected");
}

// Something short for under the device's name. Empty when you cancelled it yourself.
QString describe(const QDBusError& e) {
  const QString name = e.name(), text = e.message();
  if (name.endsWith(".AuthenticationCanceled") || name.endsWith(".InProgress")) return {};
  if (name.endsWith(".AuthenticationFailed")) return "Pairing failed: wrong code, or it said no";
  if (name.endsWith(".AuthenticationRejected")) return "It turned the pairing down";
  if (name.endsWith(".AuthenticationTimeout") || e.type() == QDBusError::NoReply || e.type() == QDBusError::Timeout)
    return "No answer: is it nearby and ready to pair?";
  if (text.contains("Page Timeout", Qt::CaseInsensitive) || text.contains("Host is down", Qt::CaseInsensitive))
    return "Couldn't reach it: is it on and nearby?";
  if (text.contains("profile-unavailable")) return "Nothing on it this computer can use";
  return text.isEmpty() ? name.section('.', -1) : text;
}

}  // namespace

BluetoothAgent::BluetoothAgent(Bluetooth* owner) : owner_(owner) {}

void BluetoothAgent::Release() { owner_->clearPrompt(); }

QString BluetoothAgent::RequestPinCode(const QDBusObjectPath& device, const QDBusMessage& msg) {
  Q_UNUSED(msg);
  // An old (pre-2.1) device. A keyboard takes whatever PIN you type on it, so make one up and
  // show it; everything else (headsets, mice) has 0000 built in.
  if (deviceProperty(device.path(), "Icon") == "input-keyboard") {
    const QString pin = QString("%1").arg(QRandomGenerator::global()->bounded(1000000), 6, 10, QChar('0'));
    owner_->ask("display", device.path(), pin, {});
    return pin;
  }
  return "0000";
}

void BluetoothAgent::DisplayPinCode(const QDBusObjectPath& device, const QString& pin) {
  owner_->ask("display", device.path(), pin, {});
}

uint BluetoothAgent::RequestPasskey(const QDBusObjectPath& device, const QDBusMessage& msg) {
  // Quay says it can't type (DisplayYesNo), so BlueZ shouldn't ask.
  Q_UNUSED(device);
  msg.setDelayedReply(true);
  bus().send(msg.createErrorReply("org.bluez.Error.Rejected", "Quay can't enter a passkey"));
  return 0;
}

void BluetoothAgent::DisplayPasskey(const QDBusObjectPath& device, uint passkey, ushort entered) {
  Q_UNUSED(entered);
  owner_->ask("display", device.path(), QString("%1").arg(passkey, 6, 10, QChar('0')), {});
}

void BluetoothAgent::RequestConfirmation(const QDBusObjectPath& device, uint passkey, const QDBusMessage& msg) {
  msg.setDelayedReply(true);
  owner_->ask("confirm", device.path(), QString("%1").arg(passkey, 6, 10, QChar('0')), msg);
}

void BluetoothAgent::RequestAuthorization(const QDBusObjectPath& device, const QDBusMessage& msg) {
  if (device.path() == owner_->pairing_) return;  // you just clicked it: yes
  msg.setDelayedReply(true);
  owner_->ask("authorize", device.path(), {}, msg);
}

void BluetoothAgent::AuthorizeService(const QDBusObjectPath& device, const QString& uuid) {
  Q_UNUSED(device);
  Q_UNUSED(uuid);  // a device paired from here may use its services
}

void BluetoothAgent::Cancel() { owner_->clearPrompt(); }

Bluetooth::Bluetooth(QObject* parent) : QObject(parent), agent_(this) {
  bus().registerObject(kAgentPath, &agent_, QDBusConnection::ExportAllSlots);
}

void Bluetooth::ask(const QString& kind, const QString& device, const QString& code, const QDBusMessage& msg) {
  if (pending_.type() == QDBusMessage::MethodCallMessage)
    bus().send(pending_.createErrorReply("org.bluez.Error.Canceled", "Superseded"));
  pending_ = msg;
  const QString name = deviceProperty(device, "Alias");
  prompt_ = {{"kind", kind}, {"device", device}, {"name", name.isEmpty() ? "the device" : name}, {"code", code}};
  emit promptChanged();
}

void Bluetooth::clearPrompt() {
  pending_ = QDBusMessage();
  if (prompt_.isEmpty()) return;
  prompt_.clear();
  emit promptChanged();
}

void Bluetooth::accept() {
  if (pending_.type() == QDBusMessage::MethodCallMessage) bus().send(pending_.createReply());
  clearPrompt();
}

void Bluetooth::refuse() {
  if (pending_.type() == QDBusMessage::MethodCallMessage)
    bus().send(pending_.createErrorReply("org.bluez.Error.Rejected", "Refused"));
  if (!pairing_.isEmpty())
    bus().asyncCall(QDBusMessage::createMethodCall(kBluez, pairing_, kDevice, "CancelPairing"));
  clearPrompt();
}

void Bluetooth::testPrompt() {
  clearPrompt();
  prompt_ = {{"kind", "confirm"}, {"device", ""}, {"name", "Test Headphones"}, {"code", "042917"}};
  emit promptChanged();
}

void Bluetooth::setBusy(const QString& device, const QString& what) {
  if (what.isEmpty() ? !busy_.remove(device) : busy_.value(device) == what) return;
  if (!what.isEmpty()) busy_.insert(device, what);
  emit busyChanged();
}

void Bluetooth::setError(const QString& device, const QString& message) {
  if (message.isEmpty() ? !errors_.remove(device) : errors_.value(device) == message) return;
  if (!message.isEmpty()) errors_.insert(device, message);
  emit errorsChanged();
}

void Bluetooth::clearErrors() {
  if (errors_.isEmpty()) return;
  errors_.clear();
  emit errorsChanged();
}

void Bluetooth::call(const QString& device, const QString& busyAs, QDBusMessage msg, int timeout,
                     std::function<void(bool)> done) {
  setError(device, {});
  setBusy(device, busyAs);
  auto* watcher = new QDBusPendingCallWatcher(bus().asyncCall(msg, timeout), this);
  connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, device, done](QDBusPendingCallWatcher* w) {
    w->deleteLater();
    setBusy(device, {});
    const QDBusError err = w->error();
    const bool ok = !err.isValid() || harmless(err);
    if (!ok) setError(device, describe(err));
    if (done) done(ok);
  });
}

void Bluetooth::pair(const QString& device) {
  if (busy_.contains(device)) return;
  // BlueZ asks the agent of whoever calls Pair, so register ours first. Again is harmless
  // (and covers bluetoothd having restarted); on the same connection it lands before Pair.
  auto reg = QDBusMessage::createMethodCall(kBluez, "/org/bluez", "org.bluez.AgentManager1", "RegisterAgent");
  reg << QVariant::fromValue(QDBusObjectPath(kAgentPath)) << QString("DisplayYesNo");
  bus().asyncCall(reg);
  pairing_ = device;
  call(device, "pairing", QDBusMessage::createMethodCall(kBluez, device, kDevice, "Pair"), 120000,
       [this, device](bool ok) {
         pairing_.clear();
         clearPrompt();
         if (!ok) return;
         // Trusted, so it can reconnect by itself later. Then connect what it offers.
         auto set = QDBusMessage::createMethodCall(kBluez, device, kProps, "Set");
         set << QString(kDevice) << QString("Trusted") << QVariant::fromValue(QDBusVariant(true));
         bus().asyncCall(set);
         connectDevice(device);
       });
}

void Bluetooth::connectDevice(const QString& device) {
  if (busy_.contains(device)) return;
  call(device, "connecting", QDBusMessage::createMethodCall(kBluez, device, kDevice, "Connect"), 60000);
}

void Bluetooth::disconnectDevice(const QString& device) {
  if (busy_.contains(device)) return;
  call(device, "disconnecting", QDBusMessage::createMethodCall(kBluez, device, kDevice, "Disconnect"), 30000);
}

void Bluetooth::forget(const QString& device) {
  if (busy_.contains(device) && busy_.value(device) != "connecting") return;
  auto remove = QDBusMessage::createMethodCall(kBluez, device.section('/', 0, -2), "org.bluez.Adapter1", "RemoveDevice");
  remove << QVariant::fromValue(QDBusObjectPath(device));
  call(device, "forgetting", remove, 15000);
}
