import Cutie
import Cutie.Video
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Pushed onto CutiePageStack when tapping a folder in MX Player's Folders view.
CutiePage {
    id: folderPage

    property string folderPath: ""
    property string folderName: ""
    property var playCallback: null
    property var detailsCallback: null
    property var deleteCallback: null

    property var folderVideos: []

    function reloadVideos() {
        folderVideos = VideoLibrary.videosInFolder(folderPath)
    }

    Component.onCompleted: reloadVideos()

    Connections {
        target: VideoLibrary
        function onLibraryChanged() { folderPage.reloadVideos() }
        function onSearchQueryChanged() { folderPage.reloadVideos() }
        function onSortModeChanged() { folderPage.reloadVideos() }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: mainColumn.height + 36
        clip: true

        Column {
            id: mainColumn
            width: parent.width
            spacing: 14

            CutiePageHeader {
                width: parent.width
                title: folderPage.folderName || qsTr("Folder")
                description: qsTr("%1 video(s) • %2").arg(folderVideos.length).arg(folderPage.folderPath)
            }

            // Quick Play All + Search row
            Card {
                padding: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    CutieSearchBox {
                        Layout.fillWidth: true
                        placeholderText: qsTr("Filter in %1...").arg(folderPage.folderName)
                        text: VideoLibrary.searchQuery
                        onTextChanged: {
                            if (VideoLibrary.searchQuery !== text)
                                VideoLibrary.searchQuery = text
                        }
                    }

                    CutieButton {
                        text: qsTr("Play All")
                        enabled: folderVideos.length > 0
                        onClicked: {
                            if (folderVideos.length > 0 && folderPage.playCallback)
                                folderPage.playCallback(folderVideos[0].fileUrl, false)
                        }
                    }
                }
            }

            Card {
                padding: 10
                spacing: 4

                CutieLabel {
                    visible: folderVideos.length === 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("No matching videos in this folder.")
                    font.pixelSize: 13
                    opacity: 0.7
                    padding: 18
                }

                Repeater {
                    model: folderPage.folderVideos

                    VideoRow {
                        videoData: modelData
                        showFolderBadge: false
                        showDivider: index < folderPage.folderVideos.length - 1
                        onPlayRequested: function(url, fromStart) {
                            if (folderPage.playCallback)
                                folderPage.playCallback(url, fromStart)
                        }
                        onDetailsRequested: function(data) {
                            if (folderPage.detailsCallback)
                                folderPage.detailsCallback(data)
                        }
                        onDeleteRequested: function(data) {
                            if (folderPage.deleteCallback)
                                folderPage.deleteCallback(data)
                        }
                    }
                }
            }
        }
    }
}
