/*
    Snap Assist for KWin (Plasma 6)

    When a window is snapped to the left or right half of the screen and the
    other half is empty, show thumbnails of the other windows there. Clicking
    one quick-tiles it into the empty half. Esc or clicking empty space closes.
*/
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.kwin

Item {
    id: root

    readonly property string overlayTitle: "Snap Assist Overlay"
    readonly property int tolerance: 24

    property var snapped: null      // window that was just snapped
    property string emptySide: ""   // "left" or "right": where suggestions go
    property var candidates: []
    property int current: 0         // keyboard selection

    // Debug log, off by default. Enable with:
    //   kwriteconfig6 --file kwinrc --group Script-snap-assist --key Debug true
    // then reload the script and watch: journalctl --user -f | grep snap-assist
    readonly property bool debug: String(KWin.readConfig("Debug", false)) === "true"
    function log(msg) {
        if (debug)
            console.warn("snap-assist: " + msg);
    }
    function desc(w) {
        if (!w) return "null";
        const g = w.frameGeometry;
        return "[" + w.resourceClass + " '" + w.caption.substring(0, 25) + "' "
            + Math.round(g.x) + "," + Math.round(g.y) + " " + Math.round(g.width) + "x" + Math.round(g.height) + "]";
    }

    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    // ---------------------------------------------------------------- hooks
    property var hooked: ({})

    // KWin applies its own placement to new windows, so position the
    // overlay through its KWin window object once it is mapped.
    property rect overlayRect
    property real openedAt: 0
    function placeOverlay() {
        const list = Workspace.stackingOrder;
        for (let i = list.length - 1; i >= 0; --i) {
            if (list[i].caption === overlayTitle) {
                list[i].frameGeometry = overlayRect;
                // Take focus: Esc works, and clicking any window (even the
                // one just snapped) changes activation, which closes us.
                Workspace.activeWindow = list[i];
                return;
            }
        }
    }

    function hook(w) {
        if (w && w.caption === overlayTitle) {
            placeOverlay();
            return;
        }
        if (!w || !w.normalWindow)
            return;
        const id = w.internalId.toString();
        if (hooked[id])
            return;
        const fn = () => schedule(w);
        hooked[id] = { w: w, fn: fn };
        w.quickTileModeChanged.connect(fn);
        w.tileChanged.connect(fn);
        w.interactiveMoveResizeFinished.connect(fn);
    }

    function unhook(id) {
        const h = hooked[id];
        if (!h)
            return;
        try {
            h.w.quickTileModeChanged.disconnect(h.fn);
            h.w.tileChanged.disconnect(h.fn);
            h.w.interactiveMoveResizeFinished.disconnect(h.fn);
        } catch (e) {}
        delete hooked[id];
    }

    // Disconnect from every window when the script is disabled or reloaded
    Component.onDestruction: {
        for (const id in hooked)
            unhook(id);
    }

    Component.onCompleted: {
        const list = Workspace.stackingOrder;
        for (let i = 0; i < list.length; ++i)
            hook(list[i]);
    }

    Connections {
        target: Workspace
        function onWindowAdded(w) { root.hook(w); }
        function onWindowRemoved(w) {
            root.unhook(w.internalId.toString());
            if (w === root.snapped)
                root.close();
        }
        function onCurrentDesktopChanged() { root.close(); }
        // Clicking anywhere outside the suggestions activates another window
        function onWindowActivated(w) {
            if (!overlay.visible || (w && w.caption === root.overlayTitle))
                return;
            // ignore the activation churn right after opening
            if (Date.now() - root.openedAt < 400)
                return;
            root.log("closed: activated " + root.desc(w));
            root.close();
        }
    }

    // Geometry settles a moment after the tile signals fire. Snapping one
    // window can move its neighbours too, so remember every window that
    // changed and check the active one (the one the user snapped) first.
    property var pending: []
    function schedule(w) {
        if (pending.indexOf(w) === -1)
            pending.push(w);
        checkTimer.restart();
    }
    Timer {
        id: checkTimer
        interval: 180
        onTriggered: {
            const list = root.pending;
            root.pending = [];
            const act = Workspace.activeWindow;
            list.sort((a, b) => (b === act) - (a === act));
            if (Date.now() < root.suppressUntil) {
                root.log("ignored (our own tiling)");
                return;
            }
            root.log("check " + list.length + " window(s), active=" + root.desc(act));
            for (const w of list) {
                if (root.check(w))
                    break;
            }
        }
    }

    // ------------------------------------------------------------- geometry
    function areaFor(w) {
        return Workspace.clientArea(KWin.MaximizeArea, w.output, Workspace.currentDesktop);
    }

    function near(a, b) { return Math.abs(a - b) <= tolerance; }

    // "left", "right" or "" depending on which side the window is snapped to.
    // Plasma lets the user drag the split line, so any split ratio counts:
    // full height, touching exactly one side edge.
    function halfOf(w) {
        if (!w || w.minimized)
            return "";
        const a = areaFor(w);
        const g = w.frameGeometry;
        if (!near(g.y, a.y) || !near(g.height, a.height))
            return "";
        if (g.width < a.width * 0.15 || g.width > a.width * 0.85)
            return "";
        const atLeft = near(g.x, a.x);
        const atRight = near(g.x + g.width, a.x + a.width);
        if (atLeft && !atRight)
            return "left";
        if (atRight && !atLeft)
            return "right";
        return "";
    }

    // The part of the screen beside a snapped window
    function emptyRect(w, side) {
        const a = areaFor(w);
        const g = w.frameGeometry;
        if (side === "right")
            return Qt.rect(g.x + g.width, a.y, a.x + a.width - (g.x + g.width), a.height);
        return Qt.rect(a.x, a.y, g.x - a.x, a.height);
    }

    function onCurrentDesktop(w) {
        return w.onAllDesktops || w.desktops.indexOf(Workspace.currentDesktop) !== -1;
    }

    function eligible(w) {
        return w && w.normalWindow && !w.skipSwitcher && !w.specialWindow
            && w.caption !== overlayTitle && onCurrentDesktop(w);
    }

    // ---------------------------------------------------------------- logic
    // returns true when the overlay was opened
    function check(w) {
        if (!w)
            return false;
        const side = halfOf(w);
        if (side === "" || w.move || w.resize) {
            log("skip " + desc(w) + ": not snapped (side='" + side + "' move=" + w.move + ") area="
                + JSON.stringify(areaFor(w)));
            if (w === snapped)
                close();
            return false;
        }
        const other = side === "left" ? "right" : "left";
        const order = Workspace.stackingOrder;
        const list = [];
        // top of the stack first = most recently used first
        for (let i = order.length - 1; i >= 0; --i) {
            const c = order[i];
            if (c === w || !eligible(c))
                continue;
            // windows from every screen are suggested, even when another
            // window already fills the other side (Esc dismisses)
            list.push(c);
        }
        if (list.length === 0) {
            log("skip " + desc(w) + ": no other windows");
            return false;
        }
        log("open on " + other + " for " + desc(w) + " with " + list.length + " candidate(s)");
        snapped = w;
        emptySide = other;
        candidates = list;
        current = 0;
        overlay.open(emptyRect(w, other));
        return true;
    }

    function choose(c) {
        const side = emptySide;
        const target = snapped ? snapped.output : c.output;
        const rect = snapped ? emptyRect(snapped, side) : null;
        close();
        // our own tiling below must not reopen the suggestions
        suppressUntil = Date.now() + 1000;
        if (c.minimized)
            c.minimized = false;
        // The quick-tile action works like Meta+Arrow: on a window that is
        // already tiled to that side it jumps to the next screen. Untile first.
        if (c.tile)
            c.tile = null;
        if (c.output !== target)
            Workspace.sendClientToScreen(c, target);
        log("chose " + desc(c) + " -> " + side);
        Workspace.activeWindow = c;
        if (side === "left")
            Workspace.slotWindowQuickTileLeft();
        else
            Workspace.slotWindowQuickTileRight();
        verify.win = c;
        verify.side = side;
        verify.output = target;
        verify.rect = rect;
        verify.restart();
    }

    property real suppressUntil: 0

    // Safety net: if the window did not end up in the empty side of the
    // right screen, put it there by geometry.
    Timer {
        id: verify
        interval: 300
        property var win
        property string side
        property var output
        property var rect
        onTriggered: {
            if (!win)
                return;
            if (win.output === output && root.halfOf(win) === side) {
                root.log("placed ok " + root.desc(win));
                return;
            }
            root.log("misplaced " + root.desc(win) + ", fixing by geometry");
            if (win.output !== output)
                Workspace.sendClientToScreen(win, output);
            if (rect)
                win.frameGeometry = rect;
        }
    }

    // Keyboard navigation (driven by the temporary KWin shortcuts below)
    function nav(action) {
        const n = candidates.length;
        if (!overlay.visible || n === 0)
            return;
        const cols = overlayGrid ? overlayGrid.columns : 1;
        log("key " + action);
        switch (action) {
        case "Escape": close(); break;
        case "Return": choose(candidates[current]); break;
        case "Right":  current = (current + 1) % n; break;
        case "Left":   current = (current - 1 + n) % n; break;
        case "Down":   current = Math.min(n - 1, current + cols); break;
        case "Up":     current = Math.max(0, current - cols); break;
        }
    }
    property var overlayGrid: null

    function close() {
        overlay.visible = false;
        snapped = null;
        candidates = [];
    }

    // KWin 6.8 never gives keyboard focus to script windows
    // (InternalWindow::acceptsFocus() is hard-coded false), so the keys are
    // KWin shortcuts that exist only while the suggestions are visible.
    // When the handlers are destroyed KDE keeps the entries but marks them
    // inactive, so the keys go back to normal apps (verified).
    Loader {
        active: overlay.visible
        sourceComponent: Component {
            Item {
                Repeater {
                    model: ["Escape", "Return", "Left", "Right", "Up", "Down"]
                    delegate: Item {
                        required property string modelData
                        ShortcutHandler {
                            name: "Snap Assist: " + modelData
                            text: "Snap Assist: " + modelData + " (only while suggestions are shown)"
                            sequence: modelData
                            onActivated: root.nav(modelData)
                        }
                    }
                }
            }
        }
    }

    // --------------------------------------------------------------- overlay
    // A Dialog (not a plain PlasmaCore.Window) so input is explicitly allowed:
    // KWin skips keyboard routing for internal windows that are output-only
    // or shown without activating.
    PlasmaCore.Dialog {
        id: overlay
        title: root.overlayTitle
        visible: false
        color: "transparent"
        type: PlasmaCore.Dialog.Normal
        location: PlasmaCore.Types.Floating
        outputOnly: false
        backgroundHints: PlasmaCore.Dialog.NoBackground
        flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        onActiveChanged: {
            if (!active && visible && Date.now() - root.openedAt > 400) {
                root.log("closed: overlay lost focus");
                root.close();
            }
        }

        function open(r) {
            root.overlayRect = Qt.rect(Math.round(r.x), Math.round(r.y),
                                       Math.round(r.width), Math.round(r.height));
            width = root.overlayRect.width;
            height = root.overlayRect.height;
            x = root.overlayRect.x;
            y = root.overlayRect.y;
            root.openedAt = Date.now();
            visible = true;
            Qt.callLater(root.placeOverlay);
        }

        mainItem: Item {
        width: overlay.width
        height: overlay.height

        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            radius: Kirigami.Units.cornerRadius * 2
            color: root.alpha(Kirigami.Theme.backgroundColor, 0.82)
            border.color: root.alpha(Kirigami.Theme.highlightColor, 0.6)
            border.width: 1

            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }

            Flickable {
                id: flick
                anchors.fill: parent
                anchors.margins: Kirigami.Units.gridUnit
                contentHeight: grid.height
                interactive: contentHeight > height
                clip: true

                // gaps between and below the thumbnails
                MouseArea {
                    z: -1
                    width: flick.width
                    height: Math.max(flick.height, grid.height)
                    onClicked: root.close()
                }

                Grid {
                    id: grid
                    Component.onCompleted: root.overlayGrid = grid
                    width: parent.width
                    spacing: Kirigami.Units.gridUnit
                    columns: Math.max(1, Math.min(3, Math.floor(width / (Kirigami.Units.gridUnit * 14))))
                    readonly property real cellW: (width - spacing * (columns - 1)) / columns


                    Repeater {
                        model: root.candidates
                        delegate: Rectangle {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property bool hot: hover.containsMouse || root.current === index
                            width: grid.cellW
                            height: width * 0.62 + Kirigami.Units.gridUnit * 2
                            radius: Kirigami.Units.cornerRadius
                            color: hot ? root.alpha(Kirigami.Theme.highlightColor, 0.25) : "transparent"
                            border.color: hot ? Kirigami.Theme.highlightColor : "transparent"
                            border.width: 2

                            Row {
                                id: header
                                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 6 }
                                spacing: 6
                                Kirigami.Icon {
                                    source: cell.modelData.icon
                                    width: Kirigami.Units.iconSizes.small
                                    height: width
                                }
                                Text {
                                    width: header.width - Kirigami.Units.iconSizes.small - 6
                                    text: cell.modelData.caption
                                    color: Kirigami.Theme.textColor
                                    elide: Text.ElideRight
                                }
                            }

                            WindowThumbnail {
                                wId: cell.modelData.internalId
                                anchors { top: header.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                                opacity: cell.modelData.minimized ? 0.6 : 1
                            }

                            MouseArea {
                                id: hover
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.choose(cell.modelData)
                            }
                        }
                    }
                }
            }
        }
        }
    }
}
