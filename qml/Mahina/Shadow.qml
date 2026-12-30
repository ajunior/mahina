pragma ComponentBehavior: Bound
import QtQuick
import Mahina

// Soft drop shadow under a raised surface: a menu, a popover, a dialog.
// Drawn as stacked translucent rounded rectangles rather than a shader effect,
// so it looks the same with hardware, software and offscreen rendering.
//
// Make it a child of the surface: it fills the surface and sits behind it
// (z: -1). Give it the surface's corner radius. The surface must not clip.
//
// Usage:
//   Rectangle {
//       width: 220; height: 160
//       radius: Theme.radiusMd
//       color:  Theme.surface
//       Shadow { size: Shadow.Size.Md; radius: Theme.radiusMd }
//   }
Item {
    id: root

    enum Size { Sm, Md, Lg }

    // ── API ──────────────────────────────────────────────────────────────────
    // Sm: chips, small cards. Md: menus, dropdowns. Lg: popovers, dialogs.
    property int  size:     Shadow.Size.Md
    property real radius:   Theme.radiusMd
    // Scales the opacity, to fade the shadow with its surface (opacity) or
    // to soften it for a large one.
    property real strength: 1.0

    // ── Theme's elevation tokens for the size ────────────────────────────────
    readonly property real _blur:    size === Shadow.Size.Lg ? Theme.shadowLgBlur
                                   : size === Shadow.Size.Sm ? Theme.shadowSmBlur
                                   : Theme.shadowMdBlur
    readonly property real _offsetY: size === Shadow.Size.Lg ? Theme.shadowLgYOffset
                                   : size === Shadow.Size.Sm ? Theme.shadowSmYOffset
                                   : Theme.shadowMdYOffset
    readonly property real _opacity: size === Shadow.Size.Lg ? Theme.shadowLgOpacity
                                   : size === Shadow.Size.Sm ? Theme.shadowSmOpacity
                                   : Theme.shadowMdOpacity
    // A shadow on a dark background shows far less than on a light one.
    readonly property real _alpha: _opacity * (Theme.dark ? 3 : 1) * strength
    readonly property int  _rings: Math.max(4, Math.round(_blur / 1.5))
    // The strength comes from the tokens alone: a theme may give shadowColor
    // an alpha of its own, which would fade the shadow twice.
    readonly property color _color: Qt.rgba(Theme.shadowColor.r, Theme.shadowColor.g, Theme.shadowColor.b, 1)

    anchors.fill: parent
    z:            -1
    enabled:      false

    // ── Contact: a tight edge just under the surface ─────────────────────────
    Repeater {
        model: 2

        Rectangle {
            required property int index
            readonly property real grow: (index + 1) * 0.8

            x:       -grow
            y:       -grow + 1
            width:   root.width  + grow * 2
            height:  root.height + grow * 2
            radius:  root.radius + grow
            color:   root._color
            opacity: root._alpha * 0.45 * (1 - index / 2)
        }
    }

    // ── Key: wider, softer and lower, fading out to the blur radius ──────────
    // Each ring's opacity follows (1 - t)², and the rings add up where they
    // overlap: 3 / rings makes the sum about the token's opacity.
    Repeater {
        model: root._rings

        Rectangle {
            required property int index
            readonly property real t:    (index + 1) / root._rings
            readonly property real grow: t * root._blur

            x:       -grow
            y:       -grow + root._offsetY * (0.4 + 0.6 * t)
            width:   root.width  + grow * 2
            height:  root.height + grow * 2
            radius:  root.radius + grow
            color:   root._color
            opacity: root._alpha * 3 / root._rings * (1 - t) * (1 - t)
        }
    }
}
