#!/usr/bin/env python3
"""Sends LauncherEntry badge updates, the way Discord or Telegram would, to test Quay.

  dev/fake-badge.py org.kde.konsole 3            # badge "3" on Konsole
  dev/fake-badge.py google-chrome --progress 0.6 # progress bar at 60%
  dev/fake-badge.py org.kde.konsole 3 --hold 20  # keep it for 20 s, then quit (badge clears)

Quay drops an app's badges when the sending process leaves the bus, so this stays
connected for --hold seconds (default 30).
"""
import argparse
import time

import dbus


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app", help="desktop file id, e.g. org.kde.konsole")
    parser.add_argument("count", nargs="?", type=int, default=None)
    parser.add_argument("--progress", type=float, default=None)
    parser.add_argument("--urgent", action="store_true")
    parser.add_argument("--hold", type=float, default=30)
    args = parser.parse_args()

    props = {}
    if args.count is not None:
        props["count"] = dbus.Int64(args.count)
        props["count-visible"] = dbus.Boolean(args.count > 0)
    if args.progress is not None:
        props["progress"] = dbus.Double(args.progress)
        props["progress-visible"] = dbus.Boolean(True)
    if args.urgent:
        props["urgent"] = dbus.Boolean(True)

    bus = dbus.SessionBus()
    message = dbus.lowlevel.SignalMessage("/com/canonical/unity/launcherentry/quaytest",
                                          "com.canonical.Unity.LauncherEntry", "Update")
    message.append(f"application://{args.app}.desktop", dbus.Dictionary(props, signature="sv"))
    bus.send_message(message)
    bus.flush()
    time.sleep(args.hold)


if __name__ == "__main__":
    main()
