import QtQuick

// Thin entry point. KWin caches QML components by URL for its whole lifetime,
// so a changing query string makes script updates load without restarting KWin.
Loader {
    source: Qt.resolvedUrl("Assistant.qml") + "?v=" + Date.now()
}
