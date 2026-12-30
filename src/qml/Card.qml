import Cutie
import QtQuick
import QtQuick.Layouts

// Rounded translucent panel matching Cutie's Card design.
Rectangle {
    id: card

    default property alias content: layout.data
    property alias spacing: layout.spacing
    property int padding: 16

    width: parent ? parent.width - 32 : 368
    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    height: layout.implicitHeight + padding * 2
    radius: 16
    color: Qt.rgba(
        Atmosphere.secondaryAlphaColor.r,
        Atmosphere.secondaryAlphaColor.g,
        Atmosphere.secondaryAlphaColor.b,
        0.12
    )

    ColumnLayout {
        id: layout
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: card.padding
        }
    }
}
