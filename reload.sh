#!/usr/bin/env bash
# Reinstall the script and reload it in KWin, then show recent errors.
cd "$(dirname "$0")"
kpackagetool6 -t KWin/Script -u . >/dev/null 2>&1 || kpackagetool6 -t KWin/Script -i . >/dev/null
kwriteconfig6 --file kwinrc --group Plugins --key snap-assistEnabled false
qdbus-qt6 org.kde.KWin /KWin reconfigure; sleep 1
kwriteconfig6 --file kwinrc --group Plugins --key snap-assistEnabled true
qdbus-qt6 org.kde.KWin /KWin reconfigure; sleep 2
echo "loaded: $(qdbus-qt6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded snap-assist)"
journalctl --user --since "-4s" | grep -E 'snap-assist|Assistant.qml' | tail
