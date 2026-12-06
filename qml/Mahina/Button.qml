pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Mahina

AbstractButton {
    id: root

    // ── API ──────────────────────────────────────────────────────────────────
    // Tonal: primary-tinted fill. Neutral: grey fill. New variants go at the
    // end so the numeric values of the older ones never change.
    enum Variant { Filled, Outlined, Ghost, Danger, Tonal, Neutral }
    enum Size    { Sm, Md, Lg }

    property int variant: Button.Variant.Filled
    property int size:    Button.Size.Md
    property string iconName:   ""
    property int    iconWeight: Icon.Weight.Regular
    property bool   loading:    false
    property bool   iconOnly:   false
    property real   radius:     Theme.radiusSm

    // ── Sizing ───────────────────────────────────────────────────────────────
    readonly property real _hPad: size === Button.Size.Sm ? Theme.sp3
                                : size === Button.Size.Lg ? Theme.sp6
                                : Theme.sp4

    readonly property real _vPad: size === Button.Size.Sm ? Theme.sp1 + 2
                                : size === Button.Size.Lg ? Theme.sp3
                                : Theme.sp2

    readonly property real _fontSize: size === Button.Size.Sm ? Theme.textSm
                                    : size === Button.Size.Lg ? Theme.textLg
                                    : Theme.textBase

    readonly property real _iconSize: size === Button.Size.Sm ? 14
                                    : size === Button.Size.Lg ? 20
                                    : 16

    readonly property real _radius: radius

    // ── Resolved colors ───────────────────────────────────────────────────────
    readonly property color _bg: {
        if (!enabled)              return Theme.surfaceVariant
        if (variant === Button.Variant.Filled) {
            if (pressed)           return Theme.primaryActive
            if (_hovered)          return Theme.primaryHover
            return Theme.primary
        }
        if (variant === Button.Variant.Danger) {
            if (pressed)           return Qt.darker(Theme.error, 1.15)
            if (_hovered)          return Qt.darker(Theme.error, 1.07)
            return Theme.error
        }
        // Hover and press on the filled tones come from _tint, drawn over this.
        if (variant === Button.Variant.Tonal)   return Theme.primarySubtle
        if (variant === Button.Variant.Neutral) return Theme.surfaceVariant
        if (pressed)               return Theme.primarySubtle
        if (_hovered)              return Theme.primarySubtle
        return Qt.rgba(Theme.primarySubtle.r, Theme.primarySubtle.g, Theme.primarySubtle.b, 0)
    }

    readonly property color _fg: {
        if (!enabled)                              return Theme.textDisabled
        if (variant === Button.Variant.Filled)     return Theme.textOnPrimary
        if (variant === Button.Variant.Danger)     return Theme.textOnPrimary
        if (variant === Button.Variant.Tonal)      return Theme.primary
        if (variant === Button.Variant.Neutral)    return Theme.textPrimary
        if (_hovered || pressed)                   return Theme.primary
        return variant === Button.Variant.Outlined ? Theme.primary : Theme.textPrimary
    }

    readonly property color _border: {
        if (!enabled)                              return Theme.border
        if (variant === Button.Variant.Outlined)   return _hovered ? Theme.primaryHover : Theme.primary
        return "transparent"
    }

    // ── Layout ───────────────────────────────────────────────────────────────
    implicitWidth:  iconOnly ? implicitHeight : _row.implicitWidth + _hPad * 2
    implicitHeight: Math.max(_iconSize, _fontSize) + _vPad * 2

    focusPolicy: Qt.TabFocus
    enabled: !loading

    // Hover comes from a HoverHandler, not AbstractButton's own `hovered`:
    // that property is gated on Qt.styleHints.useHoverEffects, which is false on
    // some platforms (Qt's own vnc and offscreen plugins among them), and Button
    // was the one component in the library whose highlight could silently vanish
    // while every HoverHandler-based component kept working.
    HoverHandler { id: _hover; cursorShape: Qt.PointingHandCursor }
    readonly property bool _hovered: _hover.hovered

    // ── Background ────────────────────────────────────────────────────────────
    background: Rectangle {
        color:        root._bg
        radius:       root._radius
        border.color: root._border
        border.width: root.variant === Button.Variant.Outlined ? 1 : 0

        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

        // Tonal and Neutral keep their fill and darken it on hover and press
        // with the theme's hover tint, so it works the same in light and dark.
        Rectangle {
            id: _tint
            anchors.fill: parent
            radius:  parent.radius
            color:   Theme.hover
            visible: root.enabled
                     && (root.variant === Button.Variant.Tonal || root.variant === Button.Variant.Neutral)
                     && (root._hovered || root.pressed)
            opacity: root.pressed ? 1 : 0.7
        }
    }

    // ── Focus ring ────────────────────────────────────────────────────────────
    Rectangle {
        visible:      root.activeFocus
        anchors.fill: parent
        anchors.margins: -3
        radius:       root._radius + 3
        color:        "transparent"
        border.color: Theme.primary
        border.width: 2
        opacity:      0.6
    }

    // ── Content ───────────────────────────────────────────────────────────────
    // Wrapper Item lets AbstractButton resize it to the full button area while
    // the inner Row centers itself freely without conflicting with C++ layout.
    contentItem: Item {
        Row {
            id: _row
            anchors.centerIn: parent
            spacing: root.iconName !== "" && root.text !== "" ? Theme.sp2 : 0

            Icon {
                id: _icon
                name:    root.iconName
                weight:  root.iconWeight
                size:    root._iconSize
                color:   root._fg
                visible: root.iconName !== "" && !root.loading
                anchors.verticalCenter: parent.verticalCenter
            }

            // The spinner is an icon of its own rather than a rotation applied
            // to the one above. An animator writes the angle it stopped at back
            // to the property, and it does so after any handler that reacts to
            // it stopping — so the icon cannot be shared: the button would come
            // out of a load with its check mark frozen at 37°, which reads as a
            // rendering fault rather than a result. Kept apart, that leftover
            // angle lands on an item that is hidden by then.
            Icon {
                id: _spinner
                name:    Icons.spinner
                weight:  root.iconWeight
                size:    root._iconSize
                color:   root._fg
                visible: root.loading
                anchors.verticalCenter: parent.verticalCenter

                RotationAnimator on rotation {
                    running: _spinner.visible
                    from: 0; to: 360
                    duration: 800
                    loops: Animation.Infinite
                }
            }

            Text {
                id: _label
                text:              root.text
                visible:           root.text !== "" && !root.iconOnly
                color:             root._fg
                font.family:       Theme.fontFamily
                font.pixelSize:    root._fontSize
                font.weight:       Theme.weightMedium
                verticalAlignment: Text.AlignVCenter
                anchors.verticalCenter: parent.verticalCenter

                Behavior on color { ColorAnimation { duration: Theme.durationFast } }
            }
        }
    }
}
