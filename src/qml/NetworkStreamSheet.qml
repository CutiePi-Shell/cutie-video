import Cutie
import Cutie.Video
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// MX Player-style Network Stream popup (HTTP / HTTPS / HLS .m3u8 / RTSP).
Popup {
    id: root

    signal streamSelected(string url)

    anchors.centerIn: Overlay.overlay
    width: Math.min(parent ? parent.width - 32 : 360, 420)
    modal: true
    focus: true
    padding: 20
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    onOpened: {
        urlField.forceActiveFocus()
    }

    background: Rectangle {
        radius: 18
        color: Atmosphere.primaryColor
        border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
        border.width: 1
    }

    contentItem: ColumnLayout {
        spacing: 14

        CutieLabel {
            text: qsTr("Network Stream")
            font.pixelSize: 20
            font.bold: true
            Layout.fillWidth: true
        }

        CutieLabel {
            text: qsTr("Enter an HTTP, HTTPS, HLS (.m3u8), or RTSP video URL to play.")
            font.pixelSize: 12
            opacity: 0.75
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        CutieTextField {
            id: urlField
            Layout.fillWidth: true
            placeholderText: qsTr("https://example.com/video.mp4")
            inputMethodHints: Qt.ImhUrlCharactersOnly
            onAccepted: launchStream()
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            CutieButton {
                Layout.fillWidth: true
                text: qsTr("Cancel")
                color: Atmosphere.secondaryColor
                onClicked: root.close()
            }

            CutieButton {
                Layout.fillWidth: true
                text: qsTr("Play Stream")
                enabled: urlField.text.trim().length > 0
                onClicked: launchStream()
            }
        }

        // Recent Streams History
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            visible: VideoLibrary.recentStreams.length > 0

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Atmosphere.textColor
                opacity: 0.15
            }

            CutieLabel {
                text: qsTr("Recent Streams")
                font.pixelSize: 13
                font.bold: true
                opacity: 0.8
            }

            Repeater {
                model: VideoLibrary.recentStreams.slice(0, 5)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    CutieButton {
                        Layout.fillWidth: true
                        text: modelData
                        color: Atmosphere.secondaryAlphaColor
                        onClicked: {
                            urlField.text = modelData
                            launchStream()
                        }
                    }

                    CutieButton {
                        text: "×"
                        implicitWidth: 34
                        color: "transparent"
                        onClicked: VideoLibrary.removeStreamUrl(modelData)
                    }
                }
            }
        }
    }

    function launchStream() {
        var trimmed = urlField.text.trim()
        if (trimmed.length === 0)
            return
        VideoLibrary.recordStreamUrl(trimmed)
        root.close()
        root.streamSelected(trimmed)
    }
}
