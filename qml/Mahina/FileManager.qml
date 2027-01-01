pragma ComponentBehavior: Bound
import QtQuick
import QtQml.Models
import QtQuick.Controls.Basic as QQC
import Mahina

// Single-pane file browser: breadcrumb toolbar, a list or icon view of one
// folder, selection, keyboard navigation and inline rename. It shows files; it
// never touches the file system. The app lists the folder, and acts on the
// signals (open, rename, delete, context menu).
//
// Two ways to feed it:
//
//   // A plain array, for small, fixed lists. FileManager sorts it and hides
//   // dot files itself.
//   FileManager {
//       currentPath: "/home/user/projects"
//       fileEntries: [
//           { name: "src",       type: "dir",  size: 0,    modified: "2026-06-18" },
//           { name: "README.md", type: "file", size: 4096, modified: "2026-06-15" },
//       ]
//       onFileActivated:    name => openFile(name)
//       onDirectoryChanged: path => list(path)
//   }
//
//   // A QAbstractItemModel (or a ListModel), for real folders: rows stay in
//   // the model, nothing is copied to JS. The model sorts and filters: bind
//   // sortField, sortAscending and showHidden to it, or handle sortRequested.
//   FileManager {
//       model: folderModel              // roles below
//       viewMode: FileManager.ViewMode.Icons
//       onDirectoryChanged: path => folderModel.path = path
//       onRenameRequested: (from, to) => folderModel.rename(from, to)
//   }
//
// Roles (model) or keys (fileEntries), by name:
//   name        string, unique in the folder: selection is kept by name
//   displayName optional: the label shown instead of name (a standard folder
//               in the user's language, "Documentos" for "Documents"); the
//               selection, the signals and rename still use name
//   type        "dir" or "file"
//   size        bytes (number); not shown for folders
//   modified    a date, or text shown as it is
//   icon        optional: a Phosphor glyph (Icons.*) or any short text (emoji)
//   iconSource  optional: an image URL, shown instead of the glyph
//   iconColor   optional: glyph colour (defaults to primary for folders)
//
// Keyboard (when it has focus): arrows move, Shift extends the selection,
// Enter opens, Backspace or Alt+Up goes up, Ctrl+A selects all, F2 renames,
// Delete asks to delete.
Item {
    id: root

    enum ViewMode { List, Icons }

    property string currentPath:   "/"
    // Small fixed lists: [{name, type: "file"|"dir", size, modified, icon}]
    property var    fileEntries:   []
    // A QAbstractItemModel with the roles above; wins over fileEntries.
    property var    model:         null
    property int    viewMode:      FileManager.ViewMode.List
    property bool   showToolbar:   true
    // The rounded, bordered box. false for a FileManager that fills a
    // window (or a pane with its own edges): square corners, no border.
    property bool   framed:        true
    property string sortField:     "name"
    property bool   sortAscending: true
    property bool   showHidden:    false
    // Names of the selected entries.
    property var    selectedFiles: []

    // Double-click or Enter on a file. On a folder, currentPath changes and
    // directoryChanged fires instead.
    signal fileActivated(string name)
    signal directoryChanged(string path)
    signal selectionChanged(var files)
    // A column header was clicked. With fileEntries the view sorts itself too.
    signal sortRequested(string field, bool ascending)
    // Inline rename finished with a different, non-empty name.
    signal renameRequested(string oldName, string newName)
    signal deleteRequested(var names)
    // Right-click: names is the selection (the clicked entry is selected
    // first), or empty on blank space; x and y are in FileManager's coordinates.
    signal contextMenuRequested(var names, real x, real y)

    implicitWidth:  540
    implicitHeight: 400
    activeFocusOnTab: true

    // Starts inline rename of an entry (F2 does it for the current one).
    function startRename(name: string): void {
        const i = root._indexOf(name)
        if (i < 0) return
        root._view.currentIndex = i
        root._view.positionViewAtIndex(i, ListView.Contain)
        root._renaming = name
    }

    function selectAll(): void {
        const names = []
        for (let i = 0; i < root._count; i++) names.push(root._nameAt(i))
        root._select(names)
    }

    function goUp(): void {
        const parts = root.currentPath.split("/").filter(p => p !== "")
        if (parts.length === 0) return
        parts.pop()
        root._navigate("/" + parts.join("/"))
    }

    // ── Internals ────────────────────────────────────────────────────────────
    property string _renaming: ""
    property int    _anchor:   -1
    readonly property Item _view: root.viewMode === FileManager.ViewMode.Icons ? _grid : _list
    readonly property int  _count: _lookup.count

    readonly property var _sorted: {
        const items = root.fileEntries.filter(f => root.showHidden || !f.name.startsWith("."))
        return items.slice().sort((a, b) => {
            if (a.type === "dir" && b.type !== "dir") return -1
            if (a.type !== "dir" && b.type === "dir") return  1
            const va = a[root.sortField] || ""
            const vb = b[root.sortField] || ""
            const r = va < vb ? -1 : va > vb ? 1 : 0
            return root.sortAscending ? r : -r
        })
    }

    // fileEntries as a model, with every key present and typed alike, so both
    // feeds reach the delegates the same way.
    ListModel { id: _arrayModel }
    on_SortedChanged: root._fillArrayModel()
    Component.onCompleted: root._fillArrayModel()

    function _fillArrayModel(): void {
        if (root.model) return
        _arrayModel.clear()
        for (const f of root._sorted) {
            _arrayModel.append({
                name:       String(f.name ?? ""),
                displayName: String(f.displayName ?? ""),
                type:       f.type === "dir" ? "dir" : "file",
                size:       Number(f.size ?? 0),
                modified:   f.modified instanceof Date ? f.modified.toISOString() : String(f.modified ?? ""),
                icon:       String(f.icon ?? ""),
                iconSource: String(f.iconSource ?? ""),
                iconColor:  String(f.iconColor ?? "")
            })
        }
    }

    readonly property var _source: root.model ? root.model : _arrayModel

    // Reads any row's roles without a delegate (keyboard, range selection).
    DelegateModel {
        id: _lookup
        model: root._source
        delegate: Item {}
    }

    function _entry(i: int): var { return i >= 0 && i < _lookup.count ? _lookup.items.get(i).model : null }
    function _nameAt(i: int): string { const e = root._entry(i); return e ? String(e.name) : "" }
    function _isDirAt(i: int): bool { const e = root._entry(i); return !!e && e.type === "dir" }
    function _indexOf(name: string): int {
        for (let i = 0; i < _lookup.count; i++) if (root._nameAt(i) === name) return i
        return -1
    }

    function _select(names: var): void {
        root.selectedFiles = names
        root.selectionChanged(names)
    }

    function _navigate(path: string): void {
        root.currentPath = path === "" ? "/" : path
        root.directoryChanged(root.currentPath)
    }

    function _activate(i: int): void {
        const name = root._nameAt(i)
        if (name === "") return
        if (root._isDirAt(i))
            root._navigate(root.currentPath.replace(/\/$/, "") + "/" + name)
        else
            root.fileActivated(name)
    }

    // Click: select only this one; Ctrl toggles it; Shift selects the range
    // from the last plain click.
    function _press(i: int, modifiers: int): void {
        root.forceActiveFocus()
        const name = root._nameAt(i)
        root._view.currentIndex = i
        if ((modifiers & Qt.ShiftModifier) && root._anchor >= 0) {
            const names = []
            const from = Math.min(root._anchor, i), to = Math.max(root._anchor, i)
            for (let k = from; k <= to; k++) names.push(root._nameAt(k))
            root._select(names)
        } else if (modifiers & Qt.ControlModifier) {
            const sel = root.selectedFiles.slice()
            const at = sel.indexOf(name)
            if (at >= 0) sel.splice(at, 1)
            else sel.push(name)
            root._anchor = i
            root._select(sel)
        } else {
            root._anchor = i
            root._select([name])
        }
    }

    function _menu(i: int, item: Item, x: real, y: real): void {
        root.forceActiveFocus()
        if (i >= 0 && root.selectedFiles.indexOf(root._nameAt(i)) < 0) root._press(i, Qt.NoModifier)
        if (i < 0) root._select([])
        const p = item.mapToItem(root, x, y)
        root.contextMenuRequested(i >= 0 ? root.selectedFiles : [], p.x, p.y)
    }

    function _move(delta: int, modifiers: int): void {
        if (root._count === 0) return
        const from = root._view.currentIndex < 0 ? 0 : root._view.currentIndex
        const i = Math.max(0, Math.min(root._count - 1, from + delta))
        root._press(i, modifiers & Qt.ShiftModifier)
        root._view.positionViewAtIndex(i, ListView.Contain)
    }

    function _sortBy(field: string): void {
        if (root.sortField === field) root.sortAscending = !root.sortAscending
        else { root.sortField = field; root.sortAscending = true }
        root.sortRequested(root.sortField, root.sortAscending)
    }

    function _glyph(e: var): string {
        if (!e) return Icons.file
        if (e.icon) return e.icon
        if (e.type === "dir") return Icons.folder
        const ext = String(e.name).split(".").pop().toLowerCase()
        const map = {
            png: Icons.fileImage, jpg: Icons.fileImage, jpeg: Icons.fileImage, gif: Icons.fileImage,
            svg: Icons.fileImage, webp: Icons.fileImage,
            mp3: Icons.fileAudio, wav: Icons.fileAudio, flac: Icons.fileAudio, ogg: Icons.fileAudio,
            mp4: Icons.fileVideo, mkv: Icons.fileVideo, webm: Icons.fileVideo, mov: Icons.fileVideo,
            zip: Icons.fileZip, tar: Icons.fileZip, gz: Icons.fileZip, xz: Icons.fileZip,
            bz2: Icons.fileZip, zst: Icons.fileZip, "7z": Icons.fileZip,
            pdf: Icons.filePdf,
            js: Icons.fileCode, ts: Icons.fileCode, qml: Icons.fileCode, json: Icons.fileCode,
            c: Icons.fileCode, h: Icons.fileCode, cpp: Icons.fileCode, py: Icons.fileCode,
            sh: Icons.fileCode, html: Icons.fileCode, css: Icons.fileCode, xml: Icons.fileCode,
            txt: Icons.fileText, md: Icons.fileText
        }
        return map[ext] || Icons.file
    }

    // Phosphor glyphs live in the Private Use Area; anything else (an emoji)
    // is drawn as plain text.
    function _isGlyph(s: string): bool {
        const c = s.length > 0 ? s.charCodeAt(0) : 0
        return s.length === 1 && c >= 0xE000 && c <= 0xF8FF
    }

    function _fmtSize(bytes: var): string {
        if (!bytes) return ""
        if (bytes < 1024)       return bytes + " B"
        if (bytes < 1048576)    return (bytes / 1024).toFixed(1) + " KB"
        if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + " MB"
        return (bytes / 1073741824).toFixed(1) + " GB"
    }

    function _fmtDate(v: var): string {
        if (v instanceof Date) return v.toLocaleString(Qt.locale(), Locale.ShortFormat)
        return v ? String(v) : "—"
    }

    onCurrentPathChanged: {
        root._renaming = ""
        root._anchor = -1
        _list.currentIndex = -1
        _grid.currentIndex = -1
        if (root.selectedFiles.length > 0) root._select([])
    }

    Keys.onPressed: (event) => {
        if (root._renaming !== "") return
        const icons = root.viewMode === FileManager.ViewMode.Icons
        const perRow = icons ? Math.max(1, Math.floor(_grid.width / _grid.cellWidth)) : 1
        switch (event.key) {
        case Qt.Key_Down:  root._move(perRow, event.modifiers); break
        case Qt.Key_Up:
            if (event.modifiers & Qt.AltModifier) root.goUp()
            else root._move(-perRow, event.modifiers)
            break
        case Qt.Key_Right: if (!icons) return; root._move(1, event.modifiers); break
        case Qt.Key_Left:  if (!icons) return; root._move(-1, event.modifiers); break
        case Qt.Key_Home:  root._move(-root._count, event.modifiers); break
        case Qt.Key_End:   root._move(root._count, event.modifiers); break
        case Qt.Key_Return:
        case Qt.Key_Enter: root._activate(root._view.currentIndex); break
        case Qt.Key_Backspace: root.goUp(); break
        case Qt.Key_F2:
            if (root._view.currentIndex >= 0) root.startRename(root._nameAt(root._view.currentIndex))
            break
        case Qt.Key_Delete:
            if (root.selectedFiles.length > 0) root.deleteRequested(root.selectedFiles)
            break
        case Qt.Key_A:
            if (!(event.modifiers & Qt.ControlModifier)) return
            root.selectAll()
            break
        default: return
        }
        event.accepted = true
    }

    // The name field shown in place of a label while renaming.
    component RenameField: TextInput {
        id: _field
        required property string oldName
        text: oldName
        color: Theme.textPrimary
        selectionColor: Theme.primary
        selectedTextColor: Theme.textOnPrimary
        font { family: Theme.fontFamily; pixelSize: Theme.textSm }
        clip: true
        Component.onCompleted: {
            forceActiveFocus()
            // The name without its extension, as most file managers do.
            const dot = text.lastIndexOf(".")
            select(0, dot > 0 ? dot : text.length)
        }
        function finish(save: bool): void {
            if (root._renaming !== _field.oldName) return
            root._renaming = ""
            const to = _field.text.trim()
            if (save && to !== "" && to !== _field.oldName && to.indexOf("/") < 0)
                root.renameRequested(_field.oldName, to)
            root.forceActiveFocus()
        }
        Keys.onReturnPressed: finish(true)
        Keys.onEnterPressed:  finish(true)
        Keys.onEscapePressed: finish(false)
        onActiveFocusChanged: if (!activeFocus) finish(true)
        Rectangle {
            z: -1
            anchors { fill: parent; margins: -3 }
            radius: Theme.radiusSm
            color: Theme.surface
            border.color: Theme.primary; border.width: 1
        }
    }

    component EntryIcon: Item {
        id: _ei
        required property var entry
        property real glyphSize: 16
        width: glyphSize; height: glyphSize
        // A delegate can outlive its row for a moment when the model changes,
        // and the row's object turns null under it: read it with ?.
        readonly property string glyph: root._glyph(entry)
        readonly property bool hasImage: String(entry?.iconSource ?? "") !== "" && _img.status !== Image.Error
        Image {
            id: _img
            anchors.fill: parent
            visible: _ei.hasImage
            source: String(_ei.entry?.iconSource ?? "")
            sourceSize { width: _ei.glyphSize * 2; height: _ei.glyphSize * 2 }
            fillMode: Image.PreserveAspectFit
            asynchronous: true
        }
        Icon {
            anchors.centerIn: parent
            visible: !_ei.hasImage && root._isGlyph(_ei.glyph)
            name: _ei.glyph
            size: _ei.glyphSize
            color: _ei.entry?.iconColor ? _ei.entry.iconColor
                 : _ei.entry?.type === "dir" ? Theme.primary : Theme.textSecondary
        }
        Text {
            anchors.centerIn: parent
            visible: !_ei.hasImage && !root._isGlyph(_ei.glyph)
            text: _ei.glyph
            font.pixelSize: _ei.glyphSize * 0.9
        }
    }

    component ToolButton: Rectangle {
        id: _tb
        property string glyph: ""
        property bool checked: false
        signal clicked()
        width: 28; height: 28; radius: Theme.radiusSm
        color: _tb.checked ? root._selectedColor : (_tbH.hovered ? Theme.hover : "transparent")
        border.color: _tb.checked ? Theme.primary : (_tbH.hovered ? Theme.border : "transparent"); border.width: 1
        HoverHandler { id: _tbH }
        Icon { anchors.centerIn: parent; name: _tb.glyph; size: 15; color: _tb.checked ? Theme.primary : Theme.textSecondary }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: _tb.clicked() }
    }

    readonly property color _selectedColor:
        Qt.rgba(Qt.color(Theme.primary).r, Qt.color(Theme.primary).g, Qt.color(Theme.primary).b, 0.14)

    Rectangle {
        anchors.fill: parent
        color:  Theme.surface
        border.color: root.activeFocus ? Theme.primary : Theme.border
        border.width: root.framed ? 1 : 0
        radius: root.framed ? Theme.radiusMd : 0
        clip: true

        // Breadcrumb toolbar
        Rectangle {
            id: _toolbar
            visible: root.showToolbar
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: visible ? 40 : 0
            color: Theme.panel
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.border }

            Row {
                anchors { fill: parent; leftMargin: Theme.sp2; rightMargin: Theme.sp2; topMargin: 6; bottomMargin: 6 }
                spacing: Theme.sp2

                ToolButton { glyph: Icons.arrowUp; onClicked: root.goUp() }

                // Path
                Rectangle {
                    width:  parent.width - 28 * 4 - Theme.sp2 * 4
                    height: 28; radius: Theme.radiusSm
                    color:  Theme.surface
                    border.color: Theme.border; border.width: 1
                    clip: true
                    Row {
                        anchors { left: parent.left; leftMargin: Theme.sp2; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Repeater {
                            model: {
                                const parts = root.currentPath.split("/").filter(p => p !== "")
                                const out = [{ label: "", path: "/" }]
                                let built = ""
                                for (const part of parts) {
                                    built += "/" + part
                                    out.push({ label: part, path: built })
                                }
                                return out
                            }
                            delegate: Row {
                                id: _crumb
                                required property var  modelData
                                required property int  index
                                spacing: 2
                                Text {
                                    visible: _crumb.index > 0
                                    text: "›"; color: Theme.textDisabled; font.pixelSize: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Icon {
                                    visible: _crumb.index === 0
                                    name: Icons.hardDrives; size: 13; color: Theme.textSecondary
                                    anchors.verticalCenter: parent.verticalCenter
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root._navigate("/") }
                                }
                                Text {
                                    visible: _crumb.index > 0
                                    text:  _crumb.modelData.label
                                    color: Theme.textPrimary
                                    font { family: Theme.fontFamily; pixelSize: Theme.textSm }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: root._navigate(_crumb.modelData.path)
                                    }
                                }
                            }
                        }
                    }
                }

                ToolButton { glyph: Icons.arrowClockwise; onClicked: root.directoryChanged(root.currentPath) }
                ToolButton {
                    glyph: root.showHidden ? Icons.eye : Icons.eyeSlash
                    checked: root.showHidden
                    onClicked: root.showHidden = !root.showHidden
                }
                ToolButton {
                    glyph: root.viewMode === FileManager.ViewMode.Icons ? Icons.list : Icons.squaresFour
                    onClicked: root.viewMode = root.viewMode === FileManager.ViewMode.Icons
                                             ? FileManager.ViewMode.List : FileManager.ViewMode.Icons
                }
            }
        }

        // Column headers (list view)
        Rectangle {
            id: _header
            visible: root.viewMode === FileManager.ViewMode.List
            anchors { left: parent.left; right: parent.right; top: _toolbar.bottom }
            height: visible ? 28 : 0
            color: Theme.panel
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.border }
            Row {
                anchors { fill: parent; leftMargin: 24 + Theme.sp2 * 2; rightMargin: Theme.sp3 }
                Repeater {
                    model: [
                        { field: "name",     label: qsTr("Name")     },
                        { field: "size",     label: qsTr("Size"),     width: 72  },
                        { field: "modified", label: qsTr("Modified"), width: 130 },
                    ]
                    delegate: Rectangle {
                        id: _col
                        required property var modelData
                        width:  modelData.width || (parent.width - 72 - 130)
                        height: parent.height
                        color:  _colH.hovered ? Theme.hover : "transparent"
                        HoverHandler { id: _colH }
                        Row {
                            anchors { left: parent.left; leftMargin: Theme.sp2; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            Text {
                                text:  _col.modelData.label
                                color: root.sortField === _col.modelData.field ? Theme.primary : Theme.textSecondary
                                font { family: Theme.fontFamily; pixelSize: 11; weight: Font.Medium }
                            }
                            Text {
                                visible: root.sortField === _col.modelData.field
                                text:    root.sortAscending ? "▴" : "▾"
                                color:   Theme.primary; font.pixelSize: 9
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root._sortBy(_col.modelData.field) }
                    }
                }
            }
        }

        Item {
            id: _body
            anchors { left: parent.left; right: parent.right; top: _header.bottom; bottom: parent.bottom }

            // Blank space: a click clears the selection; right-click asks for
            // the folder's menu.
            MouseArea {
                id: _blank
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (mouse) => {
                    root.forceActiveFocus()
                    if (mouse.button === Qt.RightButton) root._menu(-1, _blank, mouse.x, mouse.y)
                    else root._select([])
                }
            }

            // ── List view ────────────────────────────────────────────────────
            ListView {
                id: _list
                anchors.fill: parent
                visible: root.viewMode === FileManager.ViewMode.List
                model: visible ? root._source : null
                clip: true
                currentIndex: -1
                boundsBehavior: Flickable.StopAtBounds
                QQC.ScrollBar.vertical: QQC.ScrollBar {}

                delegate: Rectangle {
                    id: _row
                    required property var model
                    required property int index
                    readonly property bool selected: root.selectedFiles.indexOf(String(model.name)) >= 0
                    readonly property bool renaming: root._renaming !== "" && root._renaming === String(model.name)
                    width:  _list.width
                    height: 32
                    color:  selected ? root._selectedColor : (_rowH.hovered ? Theme.hover : "transparent")
                    HoverHandler { id: _rowH }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.border }
                    Rectangle {
                        visible: root.activeFocus && _list.currentIndex === _row.index
                        anchors.fill: parent
                        color: "transparent"
                        border.color: Theme.primary; border.width: 1
                    }

                    MouseArea {
                        id: _rowArea
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) root._menu(_row.index, _rowArea, mouse.x, mouse.y)
                            else root._press(_row.index, mouse.modifiers)
                        }
                        onDoubleClicked: (mouse) => { if (mouse.button === Qt.LeftButton) root._activate(_row.index) }
                    }

                    Row {
                        anchors { left: parent.left; right: parent.right; leftMargin: Theme.sp2; rightMargin: Theme.sp3; verticalCenter: parent.verticalCenter }
                        spacing: Theme.sp2

                        Item {
                            width: 24; height: 20
                            anchors.verticalCenter: parent.verticalCenter
                            EntryIcon { anchors.centerIn: parent; entry: _row.model; glyphSize: 17 }
                        }

                        Item {
                            width:  parent.width - 24 - 72 - 130 - Theme.sp2 * 3
                            height: 20
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                visible: !_row.renaming
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                text:   String(_row.model.displayName || _row.model.name || "")
                                color:  Theme.textPrimary
                                font { family: Theme.fontFamily; pixelSize: Theme.textSm; weight: _row.model.type === "dir" ? Font.Medium : Font.Normal }
                                elide:  Text.ElideRight
                            }
                            Loader {
                                active: _row.renaming
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                sourceComponent: RenameField { oldName: String(_row.model.name) }
                            }
                        }

                        Text {
                            width:  72
                            text:   _row.model.type === "dir" ? "—" : root._fmtSize(_row.model.size)
                            color:  Theme.textDisabled
                            font { family: Theme.fontFamily; pixelSize: 11 }
                            horizontalAlignment: Text.AlignRight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            width:  130
                            text:   root._fmtDate(_row.model.modified)
                            color:  Theme.textDisabled
                            font { family: Theme.fontFamily; pixelSize: 11 }
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideLeft
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

            // ── Icon view ────────────────────────────────────────────────────
            GridView {
                id: _grid
                anchors { fill: parent; leftMargin: Theme.sp2; topMargin: Theme.sp2 }
                visible: root.viewMode === FileManager.ViewMode.Icons
                model: visible ? root._source : null
                clip: true
                currentIndex: -1
                cellWidth: 104
                cellHeight: 100
                boundsBehavior: Flickable.StopAtBounds
                QQC.ScrollBar.vertical: QQC.ScrollBar {}

                delegate: Item {
                    id: _cell
                    required property var model
                    required property int index
                    readonly property bool selected: root.selectedFiles.indexOf(String(model.name)) >= 0
                    readonly property bool renaming: root._renaming !== "" && root._renaming === String(model.name)
                    width: _grid.cellWidth - Theme.sp2
                    height: _grid.cellHeight - Theme.sp2

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusMd
                        color: _cell.selected ? root._selectedColor : (_cellH.hovered ? Theme.hover : "transparent")
                        border.color: root.activeFocus && _grid.currentIndex === _cell.index ? Theme.primary : "transparent"
                        border.width: 1
                    }
                    HoverHandler { id: _cellH }

                    MouseArea {
                        id: _cellArea
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) root._menu(_cell.index, _cellArea, mouse.x, mouse.y)
                            else root._press(_cell.index, mouse.modifiers)
                        }
                        onDoubleClicked: (mouse) => { if (mouse.button === Qt.LeftButton) root._activate(_cell.index) }
                    }

                    EntryIcon {
                        id: _cellIcon
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 8 }
                        entry: _cell.model
                        glyphSize: 40
                    }

                    Text {
                        visible: !_cell.renaming
                        anchors { left: parent.left; right: parent.right; top: _cellIcon.bottom; topMargin: 6; leftMargin: 4; rightMargin: 4 }
                        text: String(_cell.model.displayName || _cell.model.name || "")
                        color: Theme.textPrimary
                        font { family: Theme.fontFamily; pixelSize: 12 }
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Loader {
                        active: _cell.renaming
                        anchors { left: parent.left; right: parent.right; top: _cellIcon.bottom; topMargin: 8; leftMargin: 6; rightMargin: 6 }
                        sourceComponent: RenameField { oldName: String(_cell.model.name); horizontalAlignment: TextInput.AlignHCenter }
                    }
                }
            }
        }
    }
}
