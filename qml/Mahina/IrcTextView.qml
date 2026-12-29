pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as QQC
import Mahina

// IRC message pane — flat, monospaced, selectable log of channel traffic.
//
// Renders classic IRC line formats ("[12:04] <nick> text") rather than chat
// bubbles, and understands mIRC control codes, per-nick colouring, highlights
// and clickable URLs.
//
// Usage:
//   IrcTextView {
//       selfNick: "alice"
//       lines: [
//           { kind: "message", time: "12:04", nick: "bob",   text: "morning all" },
//           { kind: "action",  time: "12:04", nick: "carol", text: "waves" },
//           { kind: "join",    time: "12:05", nick: "dave",  text: "has joined #qt" },
//       ]
//       onLinkClicked: (url) => Qt.openUrlExternally(url)
//   }
//
// Each entry: { kind, text, time?, nick?, prefix? }
//   kind:   "message" | "action" | "notice" | "join" | "part" | "quit" |
//           "mode" | "topic" | "kick" | "nick" | "error" | "self"
//   prefix: channel status prefix shown before the nick (e.g. "@", "+")
//
// Lines are held in a ring buffer capped at maxLines: the whole buffer is one
// TextEdit document, which is what makes cross-line selection and copy work.
// Keep maxLines bounded — this pane is not virtualised.
Item {
    id: root

    // ── API ──────────────────────────────────────────────────────────────────
    property var    lines:           []
    property string selfNick:        ""
    property var    highlightWords:  []      // extra words that trigger a highlight
    property bool   showTimestamps:  true
    property string timestampFormat: "time"  // "time" | "iso" | "short" | "none"
    property bool   showDateDividers: false  // subtle day-change header when entry.date changes
    property bool   colorNicks:      true
    property bool   parseFormatting: true    // honour mIRC \x03, \x02, \x1F … codes
    property bool   linkifyUrls:     true
    property bool   hangingIndent:   true    // wrap continuation lines under the text
    property int    maxLines:        2000
    property int    markerIndex:     -1      // draw an unread marker before this line
    property color  backgroundColor: Theme.surface
    property bool   copyOnSelect:    false   // mIRC-style: selecting text copies it

    // ── Opt-in modern flat layout features (all default to classic behavior) ─
    property bool   showBorder:         true  // set false when embedded between Dividers
    property bool   alignedColumns:     false // 3-column aligned: time | right-nick | body
    property bool   showColumnDivider:  false // subtle 1px hairline between nick & body columns
    property int    nickColumnWidth:    132   // width of the right-aligned nick column (px)
    property bool   proportionalBody:   false // use Theme.fontFamily (sans) for message body
    property bool   clickableNicks:     false // emit nickClicked() when a nick is clicked
    property bool   styledSystemLines:  false // subtle accent on error lines (never on MOTD/notices)
    property bool   highlightAccentBar: false // thin left accent strip on highlighted rows
    property int    lineSpacingPx:      2     // vertical padding per row in aligned mode

    signal linkClicked(string url)
    signal nickClicked(string nick)
    signal textCopied(string text)

    implicitWidth:  520
    implicitHeight: 360

    // ── Public methods ───────────────────────────────────────────────────────

    // Append one entry and scroll if the view was already at the bottom.
    function appendLine(entry: var): void {
        var wasAtBottom = root._atBottom
        var next = root.lines.slice()
        next.push(entry)
        if (next.length > root.maxLines) {
            var drop = next.length - root.maxLines
            next = next.slice(drop)
            if (root.markerIndex >= 0)
                root.markerIndex = Math.max(-1, root.markerIndex - drop)
        }
        root.lines = next
        if (wasAtBottom) Qt.callLater(root.scrollToBottom)
    }

    function clear(): void {
        root.lines = []
        root.markerIndex = -1
        _flick.contentY = 0
    }

    function scrollToBottom(): void {
        root._pendingScrollToBottom = true
        _flick.contentY = Math.max(0, _flick.contentHeight - _flick.height)
        Qt.callLater(function() {
            _flick.contentY = Math.max(0, _flick.contentHeight - _flick.height)
            root._pendingScrollToBottom = false
        })
    }

    // Mark the current end of the buffer as "read up to here".
    function markUnreadHere(): void {
        root.markerIndex = root.lines.length
    }

    // ── Internals ────────────────────────────────────────────────────────────

    property bool _pendingScrollToBottom: false

    readonly property bool _atBottom:
        _flick.contentHeight <= _flick.height ||
        _flick.contentY >= _flick.contentHeight - _flick.height - 4

    // Monospace advance width — lets the hanging indent be computed from the
    // exact character count of each line's prefix, so wrapped text aligns
    // under the message body rather than at a fixed offset.
    FontMetrics {
        id: _fm
        font.family:    Theme.fontFamilyMono
        font.pixelSize: Theme.textSm
    }

    // Format the timestamp according to timestampFormat ("time"|"iso"|"short"|"none").
    function _formatTimestamp(entry: var): var {
        if (!root.showTimestamps || root.timestampFormat === "none")
            return ""
        var t = String(entry.time ?? "")
        if (t === "") return ""
        var d = String(entry.date ?? "")
        if (root.timestampFormat === "iso" && d !== "")
            return d + " " + t
        if (root.timestampFormat === "short" && d.length === 10)
            return d.substring(8, 10) + "/" + d.substring(5, 7) + " " + t
        return t
    }

    function _timestampColumnWidth(): var {
        if (root.timestampFormat === "iso") return 132
        if (root.timestampFormat === "short") return 96
        return 46
    }

    // Characters consumed by the "[time] <nick> " prefix of a given entry.
    function _prefixChars(entry: var, kind: var): var {
        var n = 0
        var ts = root._formatTimestamp(entry)
        if (ts !== "")
            n += ts.length + 1
        var nick = String(entry.nick ?? "")
        if (root._isEvent(kind))
            n += 2 + (nick !== "" ? nick.length + 1 : 0)   // glyph + space
        else if (kind === "action")
            n += 2 + nick.length + 1                        // "* nick "
        else if (kind === "notice")
            n += nick !== "" ? (nick.length + 3) : 0        // "-nick- " or server notice
        else if (kind === "error")
            n += 0
        else
            n += String(entry.prefix ?? "").length + nick.length + 3  // "<@nick> "
        return n
    }

    // Colour tables and the nick-hash live in IrcPalette so this pane and
    // IrcNickList always agree on a given nick's colour.
    function _nickColor(nick: var): var {
        if (!root.colorNicks || nick === "") return Theme.textPrimary
        return IrcPalette.nickColor(nick)
    }

    function _kindColor(kind: var): var {
        switch (kind) {
            case "join":   return Theme.success
            case "part":
            case "quit":
            case "kick":   return Theme.textDisabled
            case "mode":
            case "nick":
            case "topic":  return Theme.info
            case "notice": return Theme.warning
            case "error":  return Theme.error
            case "action": return Theme.textPrimary
            default:       return Theme.textPrimary
        }
    }

    function _isEvent(kind: var): var {
        return kind === "join" || kind === "part" || kind === "quit" ||
               kind === "mode" || kind === "topic" || kind === "kick" ||
               kind === "nick"
    }

    // Escape first, always — IRC text is untrusted and this document is
    // rendered as rich text. Nothing may reach the TextEdit unescaped.
    function _esc(s: var): var {
        return String(s === undefined || s === null ? "" : s)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
    }

    // Preserve runs of whitespace (ASCII art, aligned tables) after escaping.
    function _preserveSpaces(s) {
        return s.replace(/ {2,}/g, function(run) {
            return Array(run.length + 1).join("&nbsp;")
        })
    }

    function _linkify(s) {
        if (!root.linkifyUrls) return s
        // Runs on already-escaped text, so no raw < > can appear in a match.
        return s.replace(/((?:https?:\/\/|www\.)[^\s<>"]+)/g, function(m) {
            var href = m.indexOf("www.") === 0 ? "http://" + m : m
            return '<a href="' + href + '" style="color:' + Theme.primary +
                   '; text-decoration:underline">' + m + '</a>'
        })
    }

    // Translate mIRC control codes into styled spans.
    // \x02 bold  \x1D italic  \x1F underline  \x1E strike  \x16 reverse
    // \x03 colour (fg[,bg])   \x0F reset
    function _formatCodes(raw: var): var {
        if (!root.parseFormatting)
            return root._linkify(root._preserveSpaces(root._esc(raw)))

        var out      = ""
        var buf      = ""
        var bold     = false
        var italic   = false
        var under    = false
        var strike   = false
        var reverse  = false
        var fg       = -1
        var bg       = -1

        function styleAttr() {
            var css = []
            var f = fg, b = bg
            if (reverse) { f = (bg >= 0 ? bg : 99); b = (fg >= 0 ? fg : 99) }
            if (f >= 0 && f <= 98) css.push("color:" + IrcPalette.mircColors[f])
            if (b >= 0 && b <= 98) css.push("background-color:" + IrcPalette.mircColors[b])
            if (bold)   css.push("font-weight:700")
            if (italic) css.push("font-style:italic")
            if (under && strike) css.push("text-decoration:underline line-through")
            else if (under)      css.push("text-decoration:underline")
            else if (strike)     css.push("text-decoration:line-through")
            return css.join("; ")
        }

        function flush() {
            if (buf === "") return
            var body = root._linkify(root._preserveSpaces(root._esc(buf)))
            var css  = styleAttr()
            out += css === "" ? body : '<span style="' + css + '">' + body + "</span>"
            buf = ""
        }

        var i = 0
        while (i < raw.length) {
            var c = raw.charAt(i)
            var code = raw.charCodeAt(i)

            if (code === 0x02)      { flush(); bold    = !bold;    i++ }
            else if (code === 0x1D) { flush(); italic  = !italic;  i++ }
            else if (code === 0x1F) { flush(); under   = !under;   i++ }
            else if (code === 0x1E) { flush(); strike  = !strike;  i++ }
            else if (code === 0x16) { flush(); reverse = !reverse; i++ }
            else if (code === 0x0F) {
                flush()
                bold = italic = under = strike = reverse = false
                fg = bg = -1
                i++
            }
            else if (code === 0x03) {
                flush()
                i++
                var m = raw.substring(i).match(/^(\d{1,2})(?:,(\d{1,2}))?/)
                if (m) {
                    fg = parseInt(m[1], 10)
                    bg = m[2] !== undefined ? parseInt(m[2], 10) : -1
                    i += m[0].length
                } else {
                    fg = -1; bg = -1   // bare \x03 clears colour
                }
            }
            else { buf += c; i++ }
        }
        flush()
        return out
    }

    function _rgbaHex(c: var, alpha: real): var {
        var col = Qt.color(c)
        var bg  = Qt.color(root.backgroundColor)
        var r = Math.round((col.r * alpha + bg.r * (1 - alpha)) * 255)
        var g = Math.round((col.g * alpha + bg.g * (1 - alpha)) * 255)
        var b = Math.round((col.b * alpha + bg.b * (1 - alpha)) * 255)
        function h(v) { return Math.max(0, Math.min(255, v)).toString(16).padStart(2, "0") }
        return "#" + h(r) + h(g) + h(b)
    }

    function _nickHtml(nick: var, color: var, weight: var): var {
        var escaped = root._esc(nick)
        var style = "color:" + color + "; font-weight:" + weight + "; text-decoration:none"
        if (root.clickableNicks && nick !== "")
            return '<a href="irc-nick:' + encodeURIComponent(nick) + '" style="' + style + '">' +
                   escaped + "</a>"
        return '<span style="' + style + '">' + escaped + "</span>"
    }

    // Render one entry as a table row (alignedColumns: true).
    function _renderAlignedRow(entry: var, idx: var): var {
        var kind = String(entry.kind ?? "message")
        var nick = String(entry.nick ?? "")
        var text = String(entry.text ?? "")

        var isSelf = kind === "self" ||
                     (root.selfNick !== "" && nick.toLowerCase() === root.selfNick.toLowerCase())
        var hit = root._isHighlight(text, kind, isSelf, nick)
        var isError = kind === "error"
        var isServerLine = (kind === "notice" && nick === "")

        var padV = Math.max(1, Math.round(root.lineSpacingPx))
        var bodyFont = root.proportionalBody
                       ? "font-family:'" + Theme.fontFamily + "'; "
                       : ""

        var rowBg = ""
        var accentCol = ""
        if (hit) {
            rowBg = root._rgbaHex(Theme.warning, Theme.dark ? 0.14 : 0.11)
            if (root.highlightAccentBar) accentCol = String(Theme.warning)
        } else if (root.styledSystemLines && isError) {
            rowBg = root._rgbaHex(Theme.error, Theme.dark ? 0.12 : 0.08)
            accentCol = String(Theme.error)
        }

        var bgCss = rowBg !== "" ? "background-color:" + rowBg + "; " : ""
        var dividerCol = Theme.dark ? "#222A3A" : "#E8ECF5"

        var html = ""
        if (idx === root.markerIndex)
            html += root._markerRow()

        html += "<tr>"

        // Thin 2px accent strip cell (only visible on mention highlight or error)
        if (root.highlightAccentBar || root.styledSystemLines) {
            html += '<td width="2" style="padding:0; background-color:' +
                    (accentCol !== "" ? accentCol : (rowBg !== "" ? rowBg : "transparent")) +
                    ';"></td>'
        }

        // Timestamp cell
        var showTsCol = root.showTimestamps && root.timestampFormat !== "none"
        if (showTsCol) {
            var ts = root._formatTimestamp(entry)
            var timeStr = ts !== "" ? root._esc(ts) : "&nbsp;"
            html += '<td width="' + root._timestampColumnWidth() + '" valign="top" style="' + bgCss +
                    'padding:' + padV + 'px 6px ' + padV + 'px 10px; ' +
                    'color:' + Theme.textDisabled + '; font-size:' + Theme.textXs + 'px; ' +
                    'white-space:nowrap;">' + timeStr + "</td>"
        }

        // Right-aligned nick / event symbol cell
        var leftHtml = ""
        if (isError) {
            leftHtml = '<span style="color:' + Theme.error + '; font-weight:700">!</span>'
        } else if (isServerLine) {
            leftHtml = '<span style="color:' + Theme.textDisabled + '">-</span>'
        } else if (root._isEvent(kind)) {
            leftHtml = '<span style="color:' + root._kindColor(kind) + '; font-weight:700">' +
                       root._eventGlyph(kind) + "</span>"
        } else if (kind === "action") {
            leftHtml = '<span style="color:' + root._nickColor(nick) + '; font-weight:700">*</span>'
        } else if (kind === "notice") {
            leftHtml = '<span style="color:' + Theme.warning + '; font-weight:600">-' +
                       root._esc(nick) + "-</span>"
        } else {
            var pfx = String(entry.prefix ?? "")
            if (pfx !== "")
                leftHtml += '<span style="color:' + IrcPalette.modeColor(pfx) +
                            '; font-weight:700">' + root._esc(pfx) + "</span>"
            leftHtml += root._nickHtml(nick, root._nickColor(nick), isSelf ? "700" : "600")
        }

        html += '<td width="' + root.nickColumnWidth + '" align="right" valign="top" style="' +
                bgCss + 'padding:' + padV + 'px 10px ' + padV + 'px 4px; white-space:nowrap;">' +
                leftHtml + "</td>"

        // Optional 1px subtle vertical hairline separating nicks from message body
        if (root.showColumnDivider) {
            html += '<td width="1" style="padding:0; background-color:' + dividerCol + ';"></td>'
        }

        // Message body cell
        var bodyHtml = ""
        if (root._isEvent(kind)) {
            var ec = root._kindColor(kind)
            if (nick !== "")
                bodyHtml += root._nickHtml(nick, Theme.textSecondary, "600") + " "
            bodyHtml += '<span style="color:' + (kind === "join" || kind === "part" || kind === "quit"
                                                 ? Theme.textDisabled : ec) + '">' +
                        root._formatCodes(text) + "</span>"
        } else if (kind === "action") {
            bodyHtml = root._nickHtml(nick, Theme.textPrimary, "600") + " " +
                       '<span style="color:' + Theme.textSecondary + '; font-style:italic">' +
                       root._formatCodes(text) + "</span>"
        } else if (isError) {
            bodyHtml = '<span style="color:' + Theme.error + '">' +
                       root._formatCodes(text) + "</span>"
        } else if (kind === "notice" && nick !== "") {
            bodyHtml = '<span style="color:' + Theme.warning + '">' +
                       root._formatCodes(text) + "</span>"
        } else if (isServerLine) {
            bodyHtml = '<span style="color:' + Theme.textSecondary + '">' +
                       root._formatCodes(text) + "</span>"
        } else {
            bodyHtml = '<span style="color:' + Theme.textPrimary + '">' +
                       root._formatCodes(text) + "</span>"
        }

        html += '<td valign="top" style="' + bgCss + bodyFont +
                'padding:' + padV + 'px 14px ' + padV + 'px 12px;">' +
                bodyHtml + "</td>"

        html += "</tr>"
        return html
    }

    function _markerRow(): var {
        var cols = 2 + (root.highlightAccentBar || root.styledSystemLines ? 1 : 0)
                     + (root.showTimestamps && root.timestampFormat !== "none" ? 1 : 0)
                     + (root.showColumnDivider ? 1 : 0)
        return '<tr><td colspan="' + cols + '" align="center" style="padding:6px 12px; ' +
               'color:' + Theme.primary + '; font-family:\'' + Theme.fontFamily +
               '\'; font-size:10px; font-weight:700;">' +
               "&#8212;&#8212;&#8212;&nbsp;&nbsp;NEW MESSAGES&nbsp;&nbsp;&#8212;&#8212;&#8212;</td></tr>"
    }

    function _dateDividerRow(dateStr: var): var {
        var cols = 2 + (root.highlightAccentBar || root.styledSystemLines ? 1 : 0)
                     + (root.showTimestamps && root.timestampFormat !== "none" ? 1 : 0)
                     + (root.showColumnDivider ? 1 : 0)
        return '<tr><td colspan="' + cols + '" align="center" style="padding:8px 12px 4px 12px; ' +
               'color:' + Theme.textDisabled + '; font-family:\'' + Theme.fontFamily +
               '\'; font-size:10px; font-weight:600;">' +
               "&#8212;&nbsp;&nbsp;" + root._esc(dateStr) + "&nbsp;&nbsp;&#8212;</td></tr>"
    }

    function _dateDividerBlock(dateStr: var): var {
        return '<div align="center" style="margin:8px 0 4px 0; color:' + Theme.textDisabled +
               '; font-family:\'' + Theme.fontFamily + '\'; font-size:10px; font-weight:600;">' +
               "&#8212;&nbsp;&nbsp;" + root._esc(dateStr) + "&nbsp;&nbsp;&#8212;</div>"
    }

    // Render one entry as a rich-text block (classic inline mode).
    function _renderLine(entry: var, idx: var): var {
        var kind = String(entry.kind ?? "message")
        var nick = String(entry.nick ?? "")
        var text = String(entry.text ?? "")

        var isSelf = kind === "self" ||
                     (root.selfNick !== "" && nick.toLowerCase() === root.selfNick.toLowerCase())
        var hit = root._isHighlight(text, kind, isSelf, nick)

        var ind = root.hangingIndent
                  ? Math.round(root._prefixChars(entry, kind) * _fm.advanceWidth("0"))
                  : 0

        var block = "margin:1px 0; " +
                    (ind > 0
                        ? "margin-left:" + ind + "px; text-indent:-" + ind + "px; "
                        : "") +
                    (hit ? "background-color:" + root._highlightBg() + "; " : "")

        var html = '<div style="' + block + '">'

        var ts = root._formatTimestamp(entry)
        if (ts !== "")
            html += '<span style="color:' + Theme.textDisabled + '">' +
                    root._esc(ts) + "</span> "

        if (root._isEvent(kind)) {
            var ec = root._kindColor(kind)
            html += '<span style="color:' + ec + '">' + root._eventGlyph(kind) + " </span>"
            if (nick !== "")
                html += root._nickHtml(nick, root._nickColor(nick), "400") + " "
            html += '<span style="color:' + ec + '">' + root._formatCodes(text) + "</span>"
        } else if (kind === "action") {
            html += '<span style="color:' + Theme.textSecondary + '">* </span>'
            html += root._nickHtml(nick, root._nickColor(nick), "400") + " "
            html += '<span style="color:' + Theme.textPrimary + '; font-style:italic">' +
                    root._formatCodes(text) + "</span>"
        } else if (kind === "notice") {
            if (nick !== "")
                html += '<span style="color:' + Theme.warning + '">-' + root._esc(nick) + "- </span>"
            html += '<span style="color:' + (nick !== "" ? Theme.warning : Theme.textSecondary) + '">' +
                    root._formatCodes(text) + "</span>"
        } else if (kind === "error") {
            html += '<span style="color:' + Theme.error + '">' + root._formatCodes(text) + "</span>"
        } else {
            var pfx = String(entry.prefix ?? "")
            html += '<span style="color:' + Theme.textSecondary + '">&lt;</span>'
            if (pfx !== "")
                html += '<span style="color:' + IrcPalette.modeColor(pfx) + '">' + root._esc(pfx) + "</span>"
            html += root._nickHtml(nick, root._nickColor(nick), isSelf ? "700" : "400")
            html += '<span style="color:' + Theme.textSecondary + '">&gt;</span> '
            html += '<span style="color:' + Theme.textPrimary + '">' +
                    root._formatCodes(text) + "</span>"
        }

        html += "</div>"

        if (idx === root.markerIndex)
            html = root._markerBlock() + html

        return html
    }

    function _eventGlyph(kind: var): var {
        switch (kind) {
            case "join": return "&#8594;"   // →
            case "part":
            case "quit": return "&#8592;"   // ←
            case "kick": return "&#10007;"  // ✗
            default:     return "&#8226;"   // •
        }
    }

    function _markerBlock(): var {
        return '<div style="margin:0; color:' + Theme.error + '">' +
               "&#8212;&#8212;&#8212; new messages &#8212;&#8212;&#8212;</div>"
    }

    function _highlightBg(): var {
        var c = Qt.color(Theme.warning)
        return Qt.rgba(c.r, c.g, c.b, Theme.dark ? 0.18 : 0.14)
    }

    function _isHighlight(text: var, kind: var, isSelf: var, nick: var): var {
        if (isSelf || root._isEvent(kind) || kind === "error") return false
        if (kind === "notice" && String(nick ?? "") === "") return false
        var lower = text.toLowerCase()
        if (root.selfNick !== "" && lower.indexOf(root.selfNick.toLowerCase()) !== -1)
            return true
        for (var i = 0; i < root.highlightWords.length; i++) {
            var w = String(root.highlightWords[i]).toLowerCase()
            if (w !== "" && lower.indexOf(w) !== -1) return true
        }
        return false
    }

    // Whole-document rebuild. Cheap enough at maxLines ≈ 2000; if you push it
    // much higher, cache per-line HTML instead of re-rendering the buffer.
    readonly property string _document: {
        // Touch theme/mode properties explicitly so QML re-evaluates on toggle.
        var _t = Theme.dark
        var _tf = root.timestampFormat
        var _dd = root.showDateDividers
        var parts = []
        var prevDate = ""
        if (root.alignedColumns) {
            parts.push('<table width="100%" cellspacing="0" cellpadding="0">')
            for (var i = 0; i < root.lines.length; i++) {
                var ed = String(root.lines[i].date ?? "")
                if (root.showDateDividers && ed !== "" && ed !== prevDate) {
                    parts.push(root._dateDividerRow(ed))
                    prevDate = ed
                }
                parts.push(root._renderAlignedRow(root.lines[i], i))
            }
            parts.push("</table>")
            return parts.join("")
        }
        for (var j = 0; j < root.lines.length; j++) {
            var jd = String(root.lines[j].date ?? "")
            if (root.showDateDividers && jd !== "" && jd !== prevDate) {
                parts.push(root._dateDividerBlock(jd))
                prevDate = jd
            }
            parts.push(root._renderLine(root.lines[j], j))
        }
        return parts.join("")
    }

    // ── View ─────────────────────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        color:        root.backgroundColor
        border.color: Theme.border
        border.width: root.showBorder ? 1 : 0
        clip:         true

        Flickable {
            id:              _flick
            anchors.fill:    parent
            anchors.margins: root.showBorder ? 1 : 0
            contentWidth:    width
            contentHeight:   _edit.implicitHeight + Theme.sp4
            boundsBehavior:  Flickable.StopAtBounds
            clip:            true

            // Clamp scroll offset whenever the document shrinks (e.g. switching
            // from a long buffer to a short query) so the viewport is never left
            // stranded below the last line, and honour pending scrollToBottom().
            onContentHeightChanged: {
                var maxY = Math.max(0, contentHeight - height)
                if (root._pendingScrollToBottom || contentY > maxY)
                    contentY = maxY
            }
            onHeightChanged: {
                var maxY = Math.max(0, contentHeight - height)
                if (contentY > maxY)
                    contentY = maxY
            }

            QQC.ScrollBar.vertical: QQC.ScrollBar {
                policy:      QQC.ScrollBar.AsNeeded
                contentItem: Rectangle { radius: 3; color: Theme.borderStrong }
                background:  Rectangle { color: "transparent" }
            }

            TextEdit {
                id:    _edit
                width: root.alignedColumns ? (_flick.width - Theme.sp2) : (_flick.width - Theme.sp4)
                x:     root.alignedColumns ? 0 : Theme.sp2
                y:     Theme.sp2

                text:           root._document
                textFormat:     TextEdit.RichText
                readOnly:       true
                selectByMouse:  true
                selectByKeyboard: true
                wrapMode:       TextEdit.Wrap
                activeFocusOnPress: true

                color:            Theme.textPrimary
                selectionColor:   Theme.primary
                selectedTextColor: Theme.textOnPrimary
                font.family:      Theme.fontFamilyMono
                font.pixelSize:   Theme.textSm

                onLinkActivated: (link) => {
                    if (link.indexOf("irc-nick:") === 0)
                        root.nickClicked(decodeURIComponent(link.substring(9)))
                    else
                        root.linkClicked(link)
                }

                // Copy-on-select (mIRC): copy the current selection to the
                // clipboard shortly after it stops changing, so a drag-select
                // finalises to the clipboard without spamming clipboard history.
                onSelectedTextChanged: {
                    if (root.copyOnSelect && _edit.selectedText.length > 0)
                        _copyOnSelectTimer.restart()
                }

                Timer {
                    id:       _copyOnSelectTimer
                    interval: 150
                    onTriggered: {
                        if (_edit.selectedText.length > 0) {
                            _edit.copy()
                            root.textCopied(_edit.selectedText)
                        }
                    }
                }

                // Hand cursor over links; IRC panes are read-only so no I-beam
                // override is needed elsewhere.
                MouseArea {
                    anchors.fill:     parent
                    acceptedButtons:  Qt.NoButton
                    cursorShape:      _edit.hoveredLink !== ""
                                      ? Qt.PointingHandCursor : Qt.IBeamCursor
                }
            }
        }

        // Jump-to-bottom affordance when scrolled back.
        Rectangle {
            visible: !root._atBottom
            anchors { right: parent.right; bottom: parent.bottom; margins: Theme.sp3 }
            width:   _jumpTxt.implicitWidth + Theme.sp4
            height:  26
            radius:  Theme.radiusFull
            color:   Theme.primary

            Text {
                id:               _jumpTxt
                anchors.centerIn: parent
                text:             "Jump to latest"
                color:            Theme.textOnPrimary
                font.family:      Theme.fontFamily
                font.pixelSize:   Theme.textXs
                font.weight:      Theme.weightMedium
            }

            MouseArea {
                anchors.fill: parent
                cursorShape:  Qt.PointingHandCursor
                onClicked:    root.scrollToBottom()
            }
        }
    }

    Component.onCompleted: Qt.callLater(root.scrollToBottom)
}
