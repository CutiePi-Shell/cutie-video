import Cutie
import Cutie.Video
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// MX Player-style video item row rendered with Cutie Atmosphere styling.
Item {
    id: root

    property var videoData: ({})
    property bool showFolderBadge: false
    property bool showDivider: false

    signal playRequested(string fileUrl, bool startFromBeginning)
    signal detailsRequested(var videoData)
    signal deleteRequested(var videoData)

    Layout.fillWidth: true
    implicitHeight: rowContent.implicitHeight + 16 + (showDivider ? 1 : 0)

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: Atmosphere.secondaryAlphaColor
        opacity: rowMouse.pressed ? 0.22 : 0.0

        Behavior on opacity {
            NumberAnimation { duration: 120 }
        }
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        onClicked: {
            if (videoData && videoData.fileUrl)
                root.playRequested(videoData.fileUrl, false)
        }
        onPressAndHold: contextMenu.open()
    }

    RowLayout {
        id: rowContent
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 6
            rightMargin: 4
        }
        spacing: 12

        // ── 16:9 Thumbnail Container with Duration, NEW badge & Progress ─────
        Rectangle {
            id: thumbBox
            Layout.preferredWidth: 112
            Layout.preferredHeight: 64
            radius: 10
            clip: true
            color: Qt.rgba(Atmosphere.primaryColor.r, Atmosphere.primaryColor.g, Atmosphere.primaryColor.b, 0.35)
            border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.12)
            border.width: 1

            // Fallback cinema badge when thumbnail is not yet cached
            Column {
                anchors.centerIn: parent
                spacing: 2
                visible: !thumbImg.visible || thumbImg.status !== Image.Ready

                CutieLabel {
                    text: "▶"
                    font.pixelSize: 18
                    opacity: 0.75
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                CutieLabel {
                    text: videoData.extension ? videoData.extension : "VIDEO"
                    font.pixelSize: 9
                    font.bold: true
                    opacity: 0.65
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }

            Image {
                id: thumbImg
                anchors.fill: parent
                visible: Boolean(videoData.hasThumb) && Boolean(videoData.thumbUrl)
                source: visible ? videoData.thumbUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            // MX-style "NEW" badge for unwatched local videos
            Rectangle {
                visible: Boolean(videoData.isNew)
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 4
                radius: 4
                color: "#0ea5e9"
                width: newLabel.implicitWidth + 8
                height: newLabel.implicitHeight + 3

                Text {
                    id: newLabel
                    anchors.centerIn: parent
                    text: qsTr("NEW")
                    font.pixelSize: 8
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }
            }

            // Extension badge (top-right) when thumbnail is present
            Rectangle {
                visible: Boolean(videoData.extension) && thumbImg.status === Image.Ready
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 4
                radius: 4
                color: Qt.rgba(0, 0, 0, 0.62)
                width: extLabel.implicitWidth + 7
                height: extLabel.implicitHeight + 2

                Text {
                    id: extLabel
                    anchors.centerIn: parent
                    text: videoData.extension || ""
                    font.pixelSize: 8
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }
            }

            // Duration pill (bottom-right)
            Rectangle {
                visible: Boolean(videoData.durationText)
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 4
                anchors.bottomMargin: progressBarBg.visible ? 7 : 4
                radius: 4
                color: Qt.rgba(0, 0, 0, 0.72)
                width: durLabel.implicitWidth + 8
                height: durLabel.implicitHeight + 2

                Text {
                    id: durLabel
                    anchors.centerIn: parent
                    text: videoData.durationText || ""
                    font.pixelSize: 9
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }
            }

            // MX-style bottom watch progress bar
            Rectangle {
                id: progressBarBg
                visible: (videoData.progress || 0) > 0.01
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 3
                color: Qt.rgba(1, 1, 1, 0.25)

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * Math.min(1.0, Math.max(0.0, videoData.progress || 0))
                    color: "#38bdf8"
                }
            }
        }

        // ── Video Title & Metadata ───────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            CutieLabel {
                Layout.fillWidth: true
                text: videoData.title || videoData.fileName || qsTr("Untitled Video")
                font.pixelSize: 14
                font.bold: true
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                CutieLabel {
                    text: videoData.fileSize || ""
                    font.pixelSize: 11
                    opacity: 0.7
                    visible: text !== ""
                }

                CutieLabel {
                    text: "•"
                    font.pixelSize: 11
                    opacity: 0.45
                    visible: Boolean(videoData.fileSize) && (Boolean(videoData.resolution) || Boolean(videoData.lastModified))
                }

                CutieLabel {
                    text: videoData.resolution ? videoData.resolution : (videoData.lastModified || "")
                    font.pixelSize: 11
                    opacity: 0.7
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: (root.showFolderBadge && Boolean(videoData.folderName))
                         || Boolean(videoData.savedPositionText)

                CutieLabel {
                    visible: root.showFolderBadge && Boolean(videoData.folderName)
                    text: videoData.folderName || ""
                    font.pixelSize: 10
                    opacity: 0.6
                    elide: Text.ElideRight
                }

                CutieLabel {
                    visible: Boolean(videoData.savedPositionText)
                    text: qsTr("Resume %1").arg(videoData.savedPositionText || "")
                    font.pixelSize: 10
                    font.bold: true
                    color: "#38bdf8"
                }
            }
        }

        // ── Overflow Menu Button ─────────────────────────────────────────────
        CutieButton {
            text: "⋮"
            implicitWidth: 34
            implicitHeight: 34
            color: "transparent"
            onClicked: contextMenu.open()
        }
    }

    Rectangle {
        visible: root.showDivider
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            leftMargin: 6
            rightMargin: 6
        }
        height: 1
        color: Atmosphere.secondaryAlphaColor
        opacity: 0.16
    }

    CutieMenu {
        id: contextMenu

        CutieMenuItem {
            text: Boolean(videoData.savedPositionText) ? qsTr("Resume (%1)").arg(videoData.savedPositionText) : qsTr("Play")
            onTriggered: root.playRequested(videoData.fileUrl, false)
        }

        CutieMenuItem {
            visible: Boolean(videoData.savedPositionText)
            text: qsTr("Play from Beginning")
            onTriggered: root.playRequested(videoData.fileUrl, true)
        }

        CutieMenuItem {
            text: qsTr("Video Properties")
            onTriggered: root.detailsRequested(videoData)
        }

        CutieMenuItem {
            visible: Boolean(videoData.filePath)
            text: qsTr("Delete File")
            onTriggered: root.deleteRequested(videoData)
        }
    }
}
