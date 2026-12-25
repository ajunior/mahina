pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as QQC
import Mahina

// Searchable single-select dropdown. Combines an Input with a Dropdown list.
//
// Usage:
//   ComboBox {
//       label: "Country"
//       model: ["Australia", "Brazil", "Canada", "Denmark"]
//       onSelectionChanged: (i, item) => saveCountry(item)
//   }
//
//   // Object items with value/label:
//   ComboBox {
//       model: [
//           { label: "Administrator", value: "admin"  },
//           { label: "Editor",        value: "editor" },
//           { label: "Viewer",        value: "viewer" },
//       ]
//       placeholder: "Choose role…"
//       onSelectionChanged: (i, item) => setRole(item.value)
//   }
//
//   // Pre-selected, clearable, non-searchable:
//   ComboBox { currentIndex: 2; clearable: true; searchable: false }
//
// The list scrolls once it is taller than popupMaxHeight, and stays inside
// the window. Up/Down move through it while typing; Enter picks the
// highlighted entry (the first match until you move).
Item {
    id: root

    property var    model:        []
    property int    currentIndex: -1
    property string placeholder:  "Select…"
    property bool   searchable:   true
    property bool   clearable:    false
    property string label:        ""
    property string helper:       ""
    property string errorText:    ""
    property bool   disabled:     false
    // The open list scrolls past this height.
    property real   popupMaxHeight: 280

    signal selectionChanged(int index, var item)

    implicitWidth:  260
    implicitHeight: _col.implicitHeight

    readonly property bool _hasError: root.errorText !== ""

    // Currently selected item
    readonly property var _selected: root.currentIndex >= 0 && root.currentIndex < root.model.length
                                     ? root.model[root.currentIndex]
                                     : null
    readonly property string _selectedLabel: {
        if (!_selected) return ""
        return typeof _selected === "string" ? _selected : (_selected.label ?? "")
    }

    // The matching entries, as indexes into model. Kept as indexes, not
    // items: a model built in a binding (model: list.map(...)) hands out new
    // objects on every read, so looking an item up again by identity fails.
    property string _search: ""
    readonly property var _matches: {
        const q = _search.toLowerCase()
        const all = root.model ?? []
        const out = []
        for (let i = 0; i < all.length; ++i) {
            const item = all[i]
            const label = typeof item === "string" ? item : (item.label ?? "")
            if (!root.searchable || q === "" || label.toLowerCase().indexOf(q) >= 0)
                out.push(i)
        }
        return out
    }

    function _pick(origIdx: int) {
        root.currentIndex = origIdx
        root.selectionChanged(origIdx, root.model[origIdx])
        _popup.close()
    }

    function _open() {
        root._search = ""
        _searchInput.text = ""
        _popup.open()
        // Start at the selected entry, or the top.
        const at = root._matches.indexOf(root.currentIndex)
        _list.currentIndex = at
        _list.positionViewAtIndex(Math.max(at, 0), ListView.Contain)
        if (root.searchable) _searchInput.forceActiveFocus()
        else _list.forceActiveFocus()
    }

    ColumnLayout {
        id:      _col
        width:   parent.width
        spacing: Theme.sp1

        Text {
            visible:        root.label !== ""
            text:           root.label
            color:          Theme.textSecondary
            font.family:    Theme.fontFamily
            font.pixelSize: Theme.textSm
            font.weight:    Theme.weightMedium
        }

        // ── Trigger ───────────────────────────────────────────────────────────
        Rectangle {
            id:              _trigger
            Layout.fillWidth: true
            height:          40
            color:           root.disabled ? Theme.panel : Theme.surface
            radius:          Theme.radiusMd
            border.color:    root._hasError   ? Theme.error
                           : _popup.opened    ? Theme.primary
                           : Theme.border
            border.width:    _popup.opened || root._hasError ? 2 : 1
            Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

            MouseArea {
                anchors.fill: parent
                cursorShape:  Qt.PointingHandCursor
                enabled:      !root.disabled
                onClicked: root._open()
            }

            RowLayout {
                anchors { fill: parent; leftMargin: Theme.sp3; rightMargin: Theme.sp2 }
                spacing: Theme.sp2

                // Search input (visible when popup open and searchable)
                TextInput {
                    id:             _searchInput
                    visible:        _popup.opened && root.searchable
                    color:          Theme.textPrimary
                    font.family:    Theme.fontFamily
                    font.pixelSize: Theme.textSm
                    Layout.fillWidth: true
                    onTextChanged: {
                        root._search = text
                        _list.currentIndex = -1
                        _list.positionViewAtBeginning()
                    }

                    Keys.onEscapePressed: _popup.close()
                    Keys.onDownPressed: _list.currentIndex = Math.min(_list.currentIndex + 1, _list.count - 1)
                    Keys.onUpPressed:   _list.currentIndex = Math.max(_list.currentIndex - 1, 0)
                    Keys.onReturnPressed: _list.pickCurrent()
                    Keys.onEnterPressed:  _list.pickCurrent()
                }

                // Display value (visible when popup closed or non-searchable)
                Text {
                    visible:          !(_popup.opened && root.searchable)
                    text:             root._selectedLabel !== "" ? root._selectedLabel : ""
                    color:            root.disabled ? Theme.textDisabled : Theme.textPrimary
                    font.family:      Theme.fontFamily
                    font.pixelSize:   Theme.textSm
                    Layout.fillWidth: true
                }

                // Placeholder
                Text {
                    visible: root._selectedLabel === "" && !(_popup.opened && root.searchable)
                    anchors.left: parent ? undefined : undefined
                    text:           root.placeholder
                    color:          Theme.textDisabled
                    font.family:    Theme.fontFamily
                    font.pixelSize: Theme.textSm
                    // Note: this overlaps TextInput/Text above; actual layout uses z or visibility
                }

                // Clear button
                Rectangle {
                    visible:  root.clearable && root.currentIndex >= 0
                    width: 20; height: 20; radius: 10
                    color: _clH.hovered ? Theme.hover : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                    HoverHandler { id: _clH }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => {
                            mouse.accepted = true
                            root.currentIndex = -1
                            root.selectionChanged(-1, null)
                        }
                    }
                    Icon { anchors.centerIn: parent; name: Icons.x; size: 10; color: Theme.textSecondary }
                }

                Icon {
                    name:  _popup.opened ? Icons.caretUp : Icons.caretDown
                    size:  14; color: Theme.textSecondary
                    Behavior on name { }
                }
            }
        }

        // Helper / error
        Text {
            visible:        root.helper !== "" && !root._hasError
            text:           root.helper
            color:          Theme.textDisabled
            font.family:    Theme.fontFamily
            font.pixelSize: Theme.textXs
        }
        Text {
            visible:        root._hasError
            text:           root.errorText
            color:          Theme.error
            font.family:    Theme.fontFamily
            font.pixelSize: Theme.textXs
        }
    }

    // ── Popup ─────────────────────────────────────────────────────────────────
    QQC.Popup {
        id:          _popup
        parent:      _trigger
        y:           _trigger.height + Theme.sp1
        x:           0
        width:       _trigger.width
        height:      Math.min(root.popupMaxHeight, _list.contentHeight + topPadding + bottomPadding
                              + (root._matches.length === 0 ? 48 : 0))
        // Keeps the list inside the window: it moves up or shrinks (and
        // scrolls) rather than running off the bottom.
        margins:     Theme.sp2
        padding:     Theme.sp1
        closePolicy: QQC.Popup.CloseOnEscape | QQC.Popup.CloseOnPressOutside
        focus:       !root.searchable

        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.durationFast } }
        exit:  Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.durationFast } }

        background: Rectangle {
            color:        Theme.surface
            radius:       Theme.radiusMd
            border.color: Theme.border
            border.width: 1
        }

        contentItem: ListView {
            id: _list

            clip:            true
            model:           root._matches
            boundsBehavior:  Flickable.StopAtBounds
            keyNavigationEnabled: true
            highlightMoveDuration: 0
            QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

            // Enter: the highlighted entry, or the first match.
            function pickCurrent() {
                if (count === 0) return
                root._pick(root._matches[currentIndex >= 0 ? currentIndex : 0])
            }

            Keys.onReturnPressed: pickCurrent()
            Keys.onEnterPressed:  pickCurrent()
            Keys.onEscapePressed: _popup.close()

            // Empty state
            Text {
                visible:          root._matches.length === 0
                anchors.centerIn: parent
                text:             "No results"
                color:            Theme.textDisabled
                font.family:      Theme.fontFamily
                font.pixelSize:   Theme.textSm
            }

            delegate: Rectangle {
                id: _rq1
                required property var modelData   // index into root.model
                required property int index

                readonly property var    _item:  root.model[modelData]
                readonly property string _label: typeof _item === "string" ? _item : (_item?.label ?? "")
                readonly property bool   _sel:   modelData === root.currentIndex
                readonly property bool   _hot:   ListView.isCurrentItem

                width:  ListView.view.width
                height: 36; radius: Theme.radiusSm
                color:  _sel ? Theme.primarySubtle
                      : _rH.hovered || _hot ? Theme.hover
                      : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                HoverHandler { id: _rH }

                RowLayout {
                    anchors { fill: parent; leftMargin: Theme.sp3; rightMargin: Theme.sp3 }

                    Text {
                        text:             _rq1._label
                        elide:            Text.ElideRight
                        color:            _rq1._sel ? Theme.primary : Theme.textPrimary
                        font.family:      Theme.fontFamily
                        font.pixelSize:   Theme.textSm
                        font.weight:      _rq1._sel ? Theme.weightMedium : Theme.weightRegular
                        Layout.fillWidth: true
                    }

                    Icon {
                        visible: _rq1._sel
                        name:    Icons.check; size: 14; color: Theme.primary
                    }
                }

                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked:    root._pick(_rq1.modelData)
                }
            }
        }
    }
}
