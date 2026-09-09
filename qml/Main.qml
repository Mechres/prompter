import QtQuick
import QtQuick.Window
import QtQuick.Controls as Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import org.kde.layershell 1.0 as LayerShell

Window {
    id: root
    visible: true
    width: 1100
    height: 280
    color: "transparent"
    title: "Prompter — Wayland Overlay"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    onClosing: Qt.quit()

    // LayerShell - the magic for Wayland "on top of everything"
    // Survives fullscreen LibreOffice (LayerOverlay), bottom of lockscreen.
    // Top-only anchor -> window centered horizontally, distance from top via margins.top
    // --- LayerShell placement: Overlay on ACTIVE screen by default, or specific screen if chosen ---
    // Fix: previously defaulted to primary screen (DP-1). Now defaults to active screen.
    property int selectedScreenIndex: -1 // -1 = active screen (follow compositor focus), 0..n-1 = pin to specific screen
    property var allScreens: Qt.application.screens

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.margins: ({left: 0, top: topMargin, right: 0, bottom: 0})
    LayerShell.Window.exclusionZone: 0
    // OnDemand only accepts keyboard input after the user focuses the overlay.
    // Keeping this enabled makes the documented shortcuts usable without
    // reserving the keyboard globally.
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand
    LayerShell.Window.screen: selectedScreenIndex >= 0 && selectedScreenIndex < allScreens.length ? allScreens[selectedScreenIndex] : null
    LayerShell.Window.wantsToBeOnActiveScreen: selectedScreenIndex === -1
    // Also set regular QWindow screen for fallback (non-layer-shell compositors)
    screen: LayerShell.Window.screen ? LayerShell.Window.screen : null
    onSelectedScreenIndexChanged: {
        console.log("Switching to screen index", selectedScreenIndex, selectedScreenIndex>=0 ? allScreens[selectedScreenIndex].name : "active")
        // Force layer re-evaluate by nudging margins
        var m = topMargin; topMargin = m+1; topMargin = m
    }

    // State
    property int topMargin: 120
    property bool playing: false
    property real baseSpeed: 45 // px/s at speed=1.0
    property real speedMultiplier: 1.0 // slider 0.2 .. 3.0
    property real opacityLevel: 0.78
    property int fontPixelSize: 32
    property string fontFamily: "Noto Sans"
    property bool showControls: true
    property bool controlsManuallyHidden: false
    property bool mirrorH: false
    property bool mirrorV: false
    readonly property bool compactControls: width < 800
    property real currentSegmentSpeed: 1.0
    property double lastFrameTime: 0
    property string currentFileName: InitialPromptName
    property string demoText: "Welcome to Wayland Prompter!\n\nThis is a demo text. It scrolls like a teleprompter.\n\nYou can load a file with the Open button.\n\n{speed:2.5} This paragraph scrolls faster at 2.5x.\n\n{speed:0.6} This paragraph is slower at 0.6x, which is useful for emphasis.\n\n{speed:1} Back to normal speed. Put speed tags at the start of paragraphs.\n\nThe prompter stays on top of fullscreen windows through layer shell.\n\nDrag the bottom edge to resize height, the side edges to resize width, or use the size buttons in compact mode.\n\nPress Play to start scrolling."
    property string rawText: InitialPromptProvided ? InitialPromptText : demoText

    // Parsed model: list of {text, speed}
    property var segments: []

    function parsePrompterText(raw) {
        var re = /\{speed:\s*([0-9]*\.?[0-9]+)x?\s*\}/gi
        var out = []
        var lastIdx = 0
        var curSpeed = 1.0
        var m
        while ((m = re.exec(raw)) !== null) {
            var chunk = raw.substring(lastIdx, m.index)
            if (chunk.length > 0) {
                out.push({text: chunk, speed: curSpeed})
            }
            curSpeed = parseFloat(m[1])
            if (isNaN(curSpeed) || curSpeed < 0.05) curSpeed = 0.05
            if (curSpeed > 10) curSpeed = 10
            lastIdx = re.lastIndex
        }
        var tail = raw.substring(lastIdx)
        if (tail.length > 0) out.push({text: tail, speed: curSpeed})
        if (out.length === 0) out.push({text: raw, speed: 1.0})
        return out
    }

    function rebuildSegments() {
        segments = parsePrompterText(rawText)
        // Rebuild column after next frame
        Qt.callLater(rebuildColumn)
    }

    // For scrolling with variable speed, we look up speed by contentY
    // Build helper: cumulative heights
    property var segmentOffsets: [] // {startY, endY, speed}

    function rebuildColumn() {
        // Force re-creation of segment delegates via model change already
        // After layout, compute offsets
        Qt.callLater(computeOffsets)
    }

    function computeOffsets() {
        var offsets = []
        var y = topSpacer.height
        for (var i = 0; i < repeater.count; i++) {
            // A Repeater is itself a child of Column, so indexing
            // column.children shifts every segment by one. itemAt() keeps the
            // rendered item aligned with its model entry.
            var item = repeater.itemAt(i)
            var seg = segments[i]
            if (!item || !seg) continue
            offsets.push({startY: y, endY: y + item.height, speed: seg.speed})
            y += item.height
        }
        segmentOffsets = offsets
        // Update content height tracking
        scrollContentHeight = column.height
        scrollPos = Math.max(0, Math.min(scrollPos, Math.max(0, column.height - scrollView.height)))
    }

    property real scrollContentHeight: 0

    function speedAtY(y) {
        // y is contentY + height/2 (reading line)
        // Find segment containing y
        for (var i = 0; i < segmentOffsets.length; i++) {
            var o = segmentOffsets[i]
            if (y >= o.startY && y < o.endY) return o.speed
        }
        // beyond last -> use last speed, before first -> first speed
        if (segmentOffsets.length === 0) return 1.0
        if (y < segmentOffsets[0].startY) return segmentOffsets[0].speed
        return segmentOffsets[segmentOffsets.length-1].speed
    }

    onRawTextChanged: rebuildSegments()
    onPlayingChanged: lastFrameTime = playing ? Date.now() : 0
    onFontPixelSizeChanged: Qt.callLater(computeOffsets)
    onWidthChanged: Qt.callLater(computeOffsets)
    Component.onCompleted: {
        rebuildSegments()
        hideTimer.restart()
    }

    // Flickable viewport
    property real scrollPos: 0 // contentY

    // Timer for smooth scroll at ~60fps
    Timer {
        id: scrollTimer
        interval: 16
        repeat: true
        running: root.playing
        onTriggered: {
            if (scrollView.contentHeight <= scrollView.height) return
            var now = Date.now()
            var centerY = scrollPos + scrollView.height / 2
            var segSpeed = speedAtY(centerY)
            root.currentSegmentSpeed = segSpeed
            var pxPerSec = root.baseSpeed * segSpeed * root.speedMultiplier
            var dt = lastFrameTime > 0 ? Math.min((now - lastFrameTime) / 1000.0, 0.05) : interval / 1000.0
            lastFrameTime = now
            var next = scrollPos + pxPerSec * dt
            // Loop or clamp? For prompter, scroll to end then stop, loop optional
            if (next + scrollView.height >= scrollView.contentHeight) {
                // reached end: pause at end
                scrollPos = scrollView.contentHeight - scrollView.height
                root.playing = false
            } else {
                scrollPos = next
            }
        }
    }

    Timer {
        id: hideTimer
        interval: 3500
        onTriggered: if (root.playing) root.showControls = false
    }

    // Main background
    Rectangle {
        id: bg
        anchors.fill: parent
        color: "#0f0f0f"
        opacity: root.opacityLevel
        radius: 10
        border.color: "#3a3a3a"
        border.width: 1

        // Header drag to move vertically (adjust topMargin) + close fix
        Rectangle {
            id: header
            height: 28
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 6
            color: headerDrag.containsMouse || headerDrag.drag.active ? "#2a2a2a" : "#1e1e1e"
            radius: 6
            border.color: "#333"
            border.width: 1

            // Drag area BEHIND the controls (z:0) so close button on top receives clicks
            MouseArea {
                id: headerDrag
                anchors.fill: parent
                z: 0
                hoverEnabled: true
                drag.target: null
                property real startGlobalY
                property int startMargin
                onPressed: function(mouse) {
                    startGlobalY = FileHelper.cursorY()
                    startMargin = root.topMargin
                    root.showControls = true
                    hideTimer.restart()
                }
                onPositionChanged: function(mouse) {
                    if (pressed) {
                        var dy = FileHelper.cursorY() - startGlobalY
                        root.topMargin = Math.max(0, Math.min(900, startMargin + dy))
                    }
                }
                onReleased: hideTimer.restart()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 6
                spacing: 6
                z: 1
                Text {
                    text: root.currentFileName + "  •  ⬍ Move  •  ↔ Resize  •  ↕ Height"
                    color: "#9a9a9a"
                    font.pixelSize: 11
                    font.family: root.fontFamily
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "Wayland Overlay • " + (root.playing ? "▶ Playing " + root.currentSegmentSpeed.toFixed(2) + "x" : "⏸ Paused")
                    color: root.playing ? "#6fdc6f" : "#aaa"
                    font.pixelSize: 11
                    font.family: root.fontFamily
                }
                // Screen selector - tiny Combo in header for quick move
                Controls.ComboBox {
                    id: screenComboHeader
                    visible: root.allScreens.length > 1
                    Layout.preferredWidth: 170
                    Layout.preferredHeight: 22
                    model: {
                        var names = ["Active (follow focus)"]
                        if (!root.allScreens) return names
                        for (var i=0;i<root.allScreens.length;i++) {
                            var s = root.allScreens[i]
                            var w = s && s.geometry ? s.geometry.width : "?"
                            var h = s && s.geometry ? s.geometry.height : "?"
                            names.push((s ? s.name : "Screen"+i) + " " + w + "x" + h)
                        }
                        return names
                    }
                    currentIndex: root.selectedScreenIndex + 1
                    onActivated: function(idx){ root.selectedScreenIndex = idx - 1 }
                    font.pixelSize: 10
                    z: 2
                }
                // Close / quit - FIXED: now above drag area
                Rectangle {
                    width: 28; height: 22; radius: 4
                    z: 2
                    color: closeMouse.containsMouse ? "#c0392b" : "#2d2d2d"
                    border.color: closeMouse.containsMouse ? "#e74c3c" : "#444"
                    border.width: 1
                    Text { anchors.centerIn: parent; text: "✕"; color: "white"; font.pixelSize: 13; font.bold: true }
                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            console.log("Close clicked - quitting")
                            Qt.quit()
                        }
                    }
                }
            }
        }

        // Scroll viewport
        Item {
            id: viewportContainer
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.topMargin: 6
            anchors.bottomMargin: 4
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            clip: true

            // Reading line indicator (middle)
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height/2 - 1
                width: parent.width * 0.96
                height: 1
                color: "#ffcc00"
                opacity: 0.35
                visible: root.playing
            }

            // Scroll view - manual contentY via scrollPos
            Flickable {
                id: scrollView
                anchors.fill: parent
                contentWidth: width
                contentHeight: column.height
                clip: true
                interactive: false // we control scroll
                contentY: root.scrollPos
                transform: Scale {
                    xScale: root.mirrorH ? -1 : 1
                    yScale: root.mirrorV ? -1 : 1
                    origin.x: scrollView.width / 2
                    origin.y: scrollView.height / 2
                }

                // Ensure column recomputes on width change
                onContentHeightChanged: root.computeOffsets()

                Column {
                    id: column
                    width: scrollView.width
                    spacing: 0
                    Item {
                        id: topSpacer
                        width: 1
                        height: scrollView.height / 2
                    }
                    // Segments as Text items
                    Repeater {
                        id: repeater
                        model: root.segments
                        delegate: Text {
                            width: column.width
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            text: modelData.text
                            color: {
                                // subtle tint for different speeds to visualize parsing
                                var s = modelData.speed
                                if (s > 1.6) return "#a8ffbf"
                                if (s < 0.8) return "#ffb3a8"
                                return "#eeeeee"
                            }
                            font.family: root.fontFamily
                            font.pixelSize: root.fontPixelSize
                            lineHeight: 1.25
                            // small indicator for speed change
                            Rectangle {
                                visible: index !== 0
                                width: parent.width
                                height: 1
                                color: "#333"
                                anchors.top: parent.top
                            }
                        }
                    }
                    Item {
                        width: 1
                        height: scrollView.height / 2
                    }
                }

                // Overlay for click to pause/play
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        root.playing = !root.playing
                        root.showControls = true
                        hideTimer.restart()
                    }
                    onDoubleClicked: {
                        // reset
                        root.scrollPos = 0
                    }
                }
            }

            // Fake scroll bar
            Rectangle {
                width: 4
                radius: 2
                color: "#555"
                opacity: 0.5
                visible: scrollView.contentHeight > scrollView.height
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 2
                Rectangle {
                    width: parent.width
                    height: Math.max(20, parent.height * (scrollView.height / scrollView.contentHeight))
                    y: (root.scrollPos / Math.max(1, scrollView.contentHeight - scrollView.height)) * (parent.height - height)
                    color: "#ddd"
                    radius: 2
                }
            }
        }

        // Controls bar
        Rectangle {
            id: controlsBar
            z: 5
            height: root.showControls ? (root.compactControls ? 122 : 84) : 0
            visible: height > 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 6
            color: "#1a1a1a"
            radius: 8
            border.color: "#2e2e2e"
            border.width: 1
            clip: true
            Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.InOutQuad } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                RowLayout {
                    spacing: 6
                    Controls.Button {
                        text: root.playing ? "⏸ Pause" : "▶ Play"
                        Layout.preferredWidth: 92
                        onClicked: {
                            root.playing = !root.playing
                            hideTimer.restart()
                        }
                    }
                    Controls.Button {
                        text: "⟲ Reset"
                        onClicked: {
                            root.scrollPos = 0
                            root.playing = false
                        }
                    }
                    Controls.Button {
                        text: "📂 Open"
                        onClicked: fileDialog.open()
                    }
                    Controls.Button {
                        text: "Hide"
                        onClicked: {
                            root.showControls = false
                            root.controlsManuallyHidden = true
                        }
                    }
                    // Screen selector moved here too for discoverability
                    Controls.ComboBox {
                        id: screenCombo
                        visible: root.allScreens.length > 1 && !root.compactControls
                        Layout.preferredWidth: 170
                        model: {
                            var names = ["Active screen"]
                            for (var i=0;i<root.allScreens.length;i++) names.push(root.allScreens[i].name)
                            return names
                        }
                        currentIndex: root.selectedScreenIndex + 1
                        onActivated: function(idx){ root.selectedScreenIndex = idx - 1 }
                        font.pixelSize: 10
                        Controls.ToolTip.text: "Choose which monitor the overlay appears on. 'Active screen' follows focus."
                        Controls.ToolTip.visible: hovered
                    }
                    Controls.Button {
                        text: "✕ Quit"
                        Layout.preferredWidth: 70
                        onClicked: Qt.quit()
                    }
                    Item { Layout.fillWidth: true }
                    Controls.Label {
                        text: "Base Speed"
                        visible: !root.compactControls
                        color: "#aaa"
                        font.pixelSize: 11
                    }
                    Controls.Slider {
                        id: speedSlider
                        visible: !root.compactControls
                        from: 0.2; to: 3.0; value: root.speedMultiplier; stepSize: 0.1
                        Layout.preferredWidth: 120
                        onValueChanged: root.speedMultiplier = value
                    }
                    Controls.Label {
                        text: speedSlider.value.toFixed(1) + "x"
                        visible: !root.compactControls
                        color: "#ddd"
                        font.pixelSize: 12
                        Layout.preferredWidth: 32
                    }
                }

                RowLayout {
                    spacing: 8
                    Controls.Label { text: "Font"; color: "#aaa"; font.pixelSize: 11 }
                    Controls.SpinBox {
                        from: 14; to: 72; value: root.fontPixelSize
                        onValueChanged: root.fontPixelSize = value
                        Layout.preferredWidth: 110
                    }
                    Controls.Label { text: "Opacity"; color: "#aaa"; font.pixelSize: 11 }
                    Controls.Slider {
                        from: 0.25; to: 1.0; value: root.opacityLevel; stepSize: 0.02
                        Layout.preferredWidth: 110
                        onValueChanged: root.opacityLevel = value
                    }
                    Controls.CheckBox {
                        text: "Mirror H"
                        checked: root.mirrorH
                        onToggled: root.mirrorH = checked
                        contentItem: Text { text: parent.text; color: "#ccc"; font.pixelSize: 11; leftPadding: parent.indicator.width + 4; verticalAlignment: Text.AlignVCenter }
                    }
                    Controls.CheckBox {
                        text: "Mirror V"
                        checked: root.mirrorV
                        onToggled: root.mirrorV = checked
                        contentItem: Text { text: parent.text; color: "#ccc"; font.pixelSize: 11; leftPadding: parent.indicator.width + 4; verticalAlignment: Text.AlignVCenter }
                    }
                    Controls.Label {
                        text: Math.round(root.scrollPos) + " / " + Math.round(scrollView.contentHeight)
                        color: "#666"
                        font.pixelSize: 10
                    }
                    Item { Layout.fillWidth: true }
                    Controls.Label {
                        text: "Top: " + root.topMargin + "px"
                        color: "#666"
                        font.pixelSize: 10
                    }
                    Controls.Slider {
                        from: 0; to: 600; value: root.topMargin; stepSize: 1
                        Layout.preferredWidth: 100
                        onValueChanged: root.topMargin = value
                    }
                }

                RowLayout {
                    visible: root.compactControls
                    spacing: 8
                    Controls.Label {
                        text: "Speed"
                        color: "#aaa"
                        font.pixelSize: 11
                    }
                    Controls.Slider {
                        from: 0.2
                        to: 3.0
                        value: root.speedMultiplier
                        stepSize: 0.1
                        Layout.fillWidth: true
                        onValueChanged: root.speedMultiplier = value
                    }
                    Controls.Label {
                        text: root.speedMultiplier.toFixed(1) + "x"
                        color: "#ddd"
                        font.pixelSize: 12
                        Layout.preferredWidth: 36
                    }
                    Controls.Button {
                        text: "W−"
                        Layout.preferredWidth: 38
                        onClicked: root.width = Math.max(500, root.width - 100)
                    }
                    Controls.Button {
                        text: "W+"
                        Layout.preferredWidth: 38
                        onClicked: root.width = Math.min(1800, root.width + 100)
                    }
                    Controls.Button {
                        text: "H−"
                        Layout.preferredWidth: 38
                        onClicked: root.height = Math.max(140, root.height - 50)
                    }
                    Controls.Button {
                        text: "H+"
                        Layout.preferredWidth: 38
                        onClicked: root.height = Math.min(800, root.height + 50)
                    }
                }
            }
        }

        // Hover to show controls
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onPositionChanged: {
                var nearBottom = mouseY > parent.height - 90
                if (nearBottom && !root.controlsManuallyHidden) {
                    root.showControls = true
                    hideTimer.restart()
                }
            }
        }

        // Resize handles - bottom edge
        Rectangle {
            width: parent.width
            height: 6
            anchors.bottom: parent.bottom
            color: bottomHandle.containsMouse || bottomHandle.drag.active ? "#4a90e2" : "transparent"
            MouseArea {
                id: bottomHandle
                anchors.fill: parent
                cursorShape: Qt.SizeVerCursor
                hoverEnabled: true
                property real startH
                property real startGlobalY
                onPressed: function(mouse) {
                    startH = root.height
                    startGlobalY = FileHelper.cursorY()
                }
                onPositionChanged: function(mouse) {
                    if (pressed) {
                        var dy = FileHelper.cursorY() - startGlobalY
                        var newH = Math.max(140, Math.min(800, startH + dy))
                        root.height = newH
                    }
                }
            }
        }
        // Left edge
        Rectangle {
            width: 6; height: parent.height
            anchors.left: parent.left
            color: leftHandle.containsMouse || leftHandle.drag.active ? "#4a90e2" : "transparent"
            MouseArea {
                id: leftHandle
                anchors.fill: parent
                cursorShape: Qt.SizeHorCursor
                hoverEnabled: true
                property real startW
                property real startGlobalX
                onPressed: function(mouse) {
                    startW = root.width
                    startGlobalX = FileHelper.cursorX()
                }
                onPositionChanged: function(mouse) {
                    if (pressed) {
                        var dx = FileHelper.cursorX() - startGlobalX
                        // dragging left edge leftwards should increase width
                        var newW = Math.max(500, Math.min(1800, startW - dx*2))
                        root.width = newW
                    }
                }
            }
        }
        // Right edge
        Rectangle {
            width: 6; height: parent.height
            anchors.right: parent.right
            color: rightHandle.containsMouse || rightHandle.drag.active ? "#4a90e2" : "transparent"
            MouseArea {
                id: rightHandle
                anchors.fill: parent
                cursorShape: Qt.SizeHorCursor
                hoverEnabled: true
                property real startW
                property real startGlobalX
                onPressed: function(mouse) {
                    startW = root.width
                    startGlobalX = FileHelper.cursorX()
                }
                onPositionChanged: function(mouse) {
                    if (pressed) {
                        var dx = FileHelper.cursorX() - startGlobalX
                        var newW = Math.max(500, Math.min(1800, startW + dx*2))
                        root.width = newW
                    }
                }
            }
        }
    }

    // File dialog
    Dialogs.FileDialog {
        id: fileDialog
        title: "Open teleprompter text"
        nameFilters: ["Text files (*.txt *.md *.srt)", "All files (*)"]
        onAccepted: {
            var result = FileHelper.readFile(selectedFile.toString())
            if (result.ok) {
                root.rawText = result.content
                root.currentFileName = result.path.split("/").pop()
                root.scrollPos = 0
            }
        }
    }

    Connections {
        target: FileHelper
        function onFileLoaded(path, content) {
            root.rawText = content
            root.currentFileName = path.split("/").pop()
            root.scrollPos = 0
        }
        function onError(msg) {
            console.log("File error:", msg)
        }
    }

    // Right-click menu to quit / move screen
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        z: 10
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) contextMenu.popup()
        }
    }
    Controls.Menu {
        id: contextMenu
        Controls.MenuItem { text: "Quit (Ctrl+Q)"; onTriggered: Qt.quit() }
        Controls.MenuItem { text: "Move to next screen"; onTriggered: {
            if (root.allScreens.length <= 1) return
            var next = root.selectedScreenIndex + 1
            if (next >= root.allScreens.length) next = -1
            root.selectedScreenIndex = next
        }}
        Controls.MenuItem { text: "Active screen (follow focus)"; checkable: true; checked: root.selectedScreenIndex === -1; onTriggered: root.selectedScreenIndex = -1 }
    }

    // Keyboard shortcuts - FIXED: now includes quit
    Shortcut { sequence: "Space"; onActivated: root.playing = !root.playing }
    Shortcut { sequence: "R"; onActivated: root.scrollPos = 0 }
    Shortcut { sequence: "Plus"; onActivated: root.speedMultiplier = Math.min(3.0, root.speedMultiplier + 0.2) }
    Shortcut { sequence: "Minus"; onActivated: root.speedMultiplier = Math.max(0.2, root.speedMultiplier - 0.2) }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            root.showControls = !root.showControls
            root.controlsManuallyHidden = !root.showControls
        }
    }
    Shortcut { sequence: "F11"; onActivated: root.visibility = (root.visibility === Window.FullScreen ? Window.Windowed : Window.FullScreen) }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }

}
