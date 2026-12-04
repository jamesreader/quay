// Bluetooth for the control centre's device list: pairing, connecting, disconnecting and
// forgetting, so the list can show what's in flight and why something failed.
//
// Quay pairs through its own BlueZ agent. BlueZ asks the agent of whoever called Pair, so a
// code to check shows in the list itself; Plasma's agent (in kded6) still answers everything
// else, like a device that starts pairing on its own.

#pragma once

#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QObject>
#include <QVariantMap>

#include <functional>

class Bluetooth;

// org.bluez.Agent1, on the system bus. It only hands requests to Bluetooth.
class BluetoothAgent : public QObject {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.bluez.Agent1")

 public:
  explicit BluetoothAgent(Bluetooth* owner);

 public slots:
  void Release();
  QString RequestPinCode(const QDBusObjectPath& device, const QDBusMessage& msg);
  void DisplayPinCode(const QDBusObjectPath& device, const QString& pin);
  uint RequestPasskey(const QDBusObjectPath& device, const QDBusMessage& msg);
  void DisplayPasskey(const QDBusObjectPath& device, uint passkey, ushort entered);
  void RequestConfirmation(const QDBusObjectPath& device, uint passkey, const QDBusMessage& msg);
  void RequestAuthorization(const QDBusObjectPath& device, const QDBusMessage& msg);
  void AuthorizeService(const QDBusObjectPath& device, const QString& uuid);
  void Cancel();

 private:
  Bluetooth* owner_;
};

class Bluetooth : public QObject {
  Q_OBJECT
  // What pairing needs from you now: {} or {kind, device, name, code}. kind is "confirm"
  // (does the device show this code?), "display" (type this code on the device) or
  // "authorize" (pair with it?).
  Q_PROPERTY(QVariantMap prompt READ prompt NOTIFY promptChanged)
  // Devices (object paths) with something in flight: path → "pairing", "connecting",
  // "disconnecting" or "forgetting".
  Q_PROPERTY(QVariantMap busy READ busy NOTIFY busyChanged)
  // What last went wrong, per device: path → message. Cleared when you try again.
  Q_PROPERTY(QVariantMap errors READ errors NOTIFY errorsChanged)

 public:
  explicit Bluetooth(QObject* parent = nullptr);
  QVariantMap prompt() const { return prompt_; }
  QVariantMap busy() const { return busy_; }
  QVariantMap errors() const { return errors_; }

  // Pairs, then trusts it (so it can reconnect by itself) and connects.
  Q_INVOKABLE void pair(const QString& device);
  Q_INVOKABLE void connectDevice(const QString& device);
  Q_INVOKABLE void disconnectDevice(const QString& device);
  Q_INVOKABLE void forget(const QString& device);
  // Answers the prompt: yes (pair) or no (cancels the pairing).
  Q_INVOKABLE void accept();
  Q_INVOKABLE void refuse();
  Q_INVOKABLE void clearErrors();
  // For the debug hook: a pretend "confirm" prompt (answering it just clears it).
  Q_INVOKABLE void testPrompt();

 signals:
  void promptChanged();
  void busyChanged();
  void errorsChanged();

 private:
  friend class BluetoothAgent;
  void ask(const QString& kind, const QString& device, const QString& code, const QDBusMessage& msg);
  void clearPrompt();
  void setBusy(const QString& device, const QString& what);
  void setError(const QString& device, const QString& message);
  // Calls a method on a device (or its adapter), busy meanwhile; a failure goes in errors.
  void call(const QString& device, const QString& busyAs, QDBusMessage msg, int timeout,
            std::function<void(bool ok)> done = {});

  BluetoothAgent agent_;
  QString pairing_;       // the device being paired, if any
  QDBusMessage pending_;  // the request the prompt answers, if it needs an answer
  QVariantMap prompt_, busy_, errors_;
};
