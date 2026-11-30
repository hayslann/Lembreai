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
