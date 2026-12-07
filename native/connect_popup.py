"""Relay notifications posted by the Flutter plugin to our private Android receiver."""
import json
from pathlib import Path
from urllib.parse import unquote, urljoin, urlparse

config = Path(".dart_tool/package_config.json").resolve()
package = next(p for p in json.loads(config.read_text())["packages"]
               if p["name"] == "flutter_local_notifications")
root = Path(unquote(urlparse(urljoin(config.as_uri(), package["rootUri"])).path))
plugin = next(root.glob("android/src/main/java/**/FlutterLocalNotificationsPlugin.java"))
source = plugin.read_text()
anchor = "notificationManagerCompat.notify(notificationDetails.id, notification);"
relay = """
      Intent popup = new Intent();
      popup.setClassName(context, context.getPackageName() + ".PopupReceiver");
      popup.putExtra("id", notificationDetails.id.intValue());
      popup.putExtra("title", notificationDetails.title);
      context.sendBroadcast(popup);"""
if relay not in source:
    if source.count(anchor) != 1:
        raise ValueError("Delivery hook unavailable in this plugin version")
    plugin.write_text(source.replace(anchor, anchor + relay))


def register_proactive_receiver():
    # This source is copied by the existing native/*.kt loop. Register it at
    # the existing integration step without changing the release workflow.
    import xml.etree.ElementTree as ET

    manifest = Path("android/app/src/main/AndroidManifest.xml")
    ns = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", ns)
    android = "{" + ns + "}"
    tree = ET.parse(manifest)
    app = tree.getroot().find("application")
    if app is None:
        raise ValueError("Android manifest has no application")
    name = ".ProactiveReceiver"
    receivers = [element for element in app.findall("receiver")
                 if element.get(android + "name") == name]
    if len(receivers) > 1:
        raise ValueError("Duplicate proactive receiver in Android manifest")
    wanted = {"android.intent.action." + action for action in (
        "BOOT_COMPLETED", "TIME_SET", "TIMEZONE_CHANGED", "MY_PACKAGE_REPLACED",
    )}
    if receivers:
        receiver = receivers[0]
        actions = {element.get(android + "name") for element in receiver.findall("intent-filter/action")}
        if receiver.get(android + "exported") != "false" or actions != wanted:
            raise ValueError("Unsafe or incomplete proactive receiver configuration")
        return
    receiver = ET.SubElement(app, "receiver", {android + "name": name, android + "exported": "false"})
    intent_filter = ET.SubElement(receiver, "intent-filter")
    for action in sorted(wanted):
        ET.SubElement(intent_filter, "action", {android + "name": action})
    tree.write(manifest, encoding="utf-8", xml_declaration=True)


register_proactive_receiver()
