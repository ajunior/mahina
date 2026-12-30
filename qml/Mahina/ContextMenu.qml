pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as QQC
import Mahina

// Right-click context menu. Attach to any Item via the anchor property.
//
// Usage:
//   Item {
//       id: myCard
//       ContextMenu {
//           anchor: myCard
//           model: [
//               { label: "Copy",   icon: Icons.copy   },
//               { label: "Paste",  icon: Icons.clipboard },
//               null,
//               { label: "Delete", icon: Icons.trash, danger: true },
//           ]
//           onTriggered: (index, item) => handleAction(item)
//       }
//   }
//
// Null entries in model render as horizontal dividers.
// Item shape: { label, icon?, shortcut?, danger?, disabled? }
//
// Opened from code with popup(x, y), in the anchor's coordinates; for a menu
// that only opens that way (FileManager's contextMenuRequested, a "…"
// button), set openOnRightClick: false so it does not catch right-clicks:
//
//   FileManager {
//       id: files
//       onContextMenuRequested: (names, x, y) => menu.popup(x, y)
//   }
//   ContextMenu { id: menu; anchor: files; openOnRightClick: false; model: … }
Item {
    id: root

    property Item   anchor:  parent
    property var    model:   []
    property real   menuWidth: 220
    // Open on a right-click over the anchor. Off for menus opened only
    // through popup().
    property bool   openOnRightClick: true

    // Opens the menu at x, y in the anchor's coordinates (its top-left
    // corner there), kept inside the window.
    function popup(x: real, y: real) {
        _popup.x = x
        _popup.y = y
        _popup.open()
    }
    function close() { _popup.close() }
    readonly property bool opened: _popup.opened

    signal triggered(int index, var item)

    // Emitted with the click position (in the anchor's coordinates) just before
    // the menu opens, so a host can bring the thing under the pointer into the
    // state the menu is about to act on — a text editor moves its caret to the
    // click, which is what makes "Paste" paste where you right-clicked.
    signal opening(real x, real y)

    // Zero-size host — doesn't participate in layout
    width: 0; height: 0; visible: false

    // ── Right-click capture ───────────────────────────────────────────────────
    Loader {
        id: _maLoader
        sourceComponent: Component {
            MouseArea {
                parent:          root.anchor
                anchors.fill:    parent
                acceptedButtons: Qt.RightButton
                propagateComposedEvents: true
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) {
                        root.opening(mouse.x, mouse.y)
                        root.popup(mouse.x, mouse.y)
                        mouse.accepted = true
                    }
                }
            }
        }
        active: root.anchor !== null && root.openOnRightClick
    }

    // ── Popup ─────────────────────────────────────────────────────────────────
    QQC.Popup {
        id:          _popup
        parent:      root.anchor ?? root
        padding:     Theme.sp1
        width:       root.menuWidth
        closePolicy: QQC.Popup.CloseOnEscape | QQC.Popup.CloseOnPressOutside
        focus:       true
        // Flips back inside the window near its right or bottom edge.
        margins:     Theme.sp1

        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.durationFast } }
        exit:  Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.durationFast } }

        background: Rectangle {
            color:        Theme.surface
            radius:       Theme.radiusMd
            border.color: Theme.border
            border.width: 1

            Shadow { size: Shadow.Size.Md }
        }

        contentItem: Column {
            Repeater {
                model: root.model

                delegate: Item {
                    id: _rq1
                    required property var modelData
                    required property int index

                    readonly property bool isDivider: modelData === null
                    readonly property bool isDanger:  !isDivider && (modelData.danger   ?? false)
                    readonly property bool isDisabled:!isDivider && (modelData.disabled ?? false)

                    width:  _popup.width - Theme.sp1 * 2
                    height: isDivider ? Theme.sp1 * 2 + 1 : 36

                    // ── Divider variant ──────────────────────────────────────
                    Rectangle {
                        visible: _rq1.isDivider
                        anchors.centerIn: parent
                        width:  parent.width; height: 1; color: Theme.border
                    }

                    // ── Row variant ───────────────────────────────────────────
                    Rectangle {
                        visible: !_rq1.isDivider
                        anchors.fill: parent
                        radius: Theme.radiusSm
                        color: _rq1.isDisabled ? "transparent"
                             : _h.hovered ? (_rq1.isDanger ? Theme.errorSubtle : Theme.panel)
                             : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                        HoverHandler { id: _h; enabled: !_rq1.isDisabled && !_rq1.isDivider }

                        RowLayout {
                            anchors { fill: parent; leftMargin: Theme.sp3; rightMargin: Theme.sp3 }
                            spacing: Theme.sp2

                            Icon {
                                visible:  !_rq1.isDivider && _rq1.modelData.icon !== undefined && _rq1.modelData.icon !== ""
                                name:  !_rq1.isDivider && _rq1.modelData.icon ? _rq1.modelData.icon : ""
                                size:  15
                                color: _rq1.isDisabled ? Theme.textDisabled : _rq1.isDanger ? Theme.error : Theme.textSecondary
                            }

                            Text {
                                text:             !_rq1.isDivider ? (_rq1.modelData.label ?? "") : ""
                                color:            _rq1.isDisabled ? Theme.textDisabled : _rq1.isDanger ? Theme.error : Theme.textPrimary
                                font.family:      Theme.fontFamily
                                font.pixelSize:   Theme.textSm
                                Layout.fillWidth: true
                            }

                            Text {
                                visible:        !_rq1.isDivider && _rq1.modelData.shortcut !== undefined
                                text:           !_rq1.isDivider && _rq1.modelData.shortcut
                                                ? KeyLabels.sequence(_rq1.modelData.shortcut) : ""
                                color:          Theme.textDisabled
                                font.family:    Theme.fontFamily
                                font.pixelSize: Theme.textXs
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape:  Qt.PointingHandCursor
                            enabled:      !_rq1.isDisabled && !_rq1.isDivider
                            onClicked:    { _popup.close(); root.triggered(_rq1.index, _rq1.modelData) }
                        }
                    }
                }
            }
        }
    }
}
