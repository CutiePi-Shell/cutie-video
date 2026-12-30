import Cutie
import Cutie.Video
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// MX Player-style video properties sheet.
Popup {
    id: root

    property var info: ({})
    signal copiedPath()

    anchors.centerIn: Overlay.overlay
    width: Math.min(parent ? parent.width - 32 : 360, 420)
    modal: true
    focus: true
    padding: 20
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        radius: 18
        color: Atmosphere.primaryColor
        border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 12

        CutieLabel {
            text: qsTr("Video Properties")
            font.pixelSize: 20
            font.bold: true
            Layout.fillWidth: true
        }

        InfoLine { label: qsTr("Title"); value: root.info.title || root.info.fileName || "-" }
        InfoLine { label: qsTr("Format"); value: root.info.extension || "-" }
        InfoLine { label: qsTr("Resolution"); value: root.info.resolution || qsTr("Unknown") }
        InfoLine { label: qsTr("Duration"); value: root.info.durationText || qsTr("Unknown") }
        InfoLine { label: qsTr("Size"); value: root.info.fileSize || "-" }
        InfoLine { label: qsTr("Modified"); value: root.info.lastModified || "-" }
        InfoLine { label: qsTr("Location"); value: root.info.filePath || root.info.fileUrl || "-" }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            spacing: 10

            CutieButton {
                Layout.fillWidth: true
                text: qsTr("Copy Path")
                color: Atmosphere.secondaryColor
                onClicked: {
                    VideoLibrary.copyText(root.info.filePath || root.info.fileUrl || "")
                    root.copiedPath()
                }
            }

            CutieButton {
                Layout.fillWidth: true
                text: qsTr("Close")
                onClicked: root.close()
            }
        }
    }

    component InfoLine: ColumnLayout {
        property string label: ""
        property string value: ""
        Layout.fillWidth: true
        spacing: 2

        CutieLabel {
            text: label
            font.pixelSize: 11
            font.bold: true
            opacity: 0.65
        }

        CutieLabel {
            text: value
            font.pixelSize: 13
            wrapMode: Text.WrapAnywhere
            Layout.fillWidth: true
        }
    }
}
