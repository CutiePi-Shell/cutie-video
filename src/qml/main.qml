import Cutie
import Cutie.Video
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

CutieWindow {
    id: mainWindow
    width: 420
    height: 820
    visible: true
    title: qsTr("Videos")
    // Keep full-window page stack even in landscape/wide mode so video playback never gets split or cleared on rotation
    allowSplitLayout: false

    // 0 = Folders (MX default), 1 = All Videos, 2 = Recent
    property int currentTab: 0
    property var pendingDeleteVideo: null

    function openPlayer(sourceUrl, startFromBeginning) {
        if (!sourceUrl || sourceUrl.toString().length === 0)
            return

        if (startFromBeginning)
            VideoLibrary.resetProgress(sourceUrl)

        var comp = Qt.createComponent("PlayerPage.qml")
        if (comp.status === Component.Ready) {
            mainWindow.pageStack.push(comp, {
                mainWindow: mainWindow,
                initialUrl: sourceUrl,
                startFromBeginning: Boolean(startFromBeginning)
            })
        } else {
            console.warn("Failed to load PlayerPage.qml:", comp.errorString())
            mainWindow.toastHandler.show(qsTr("Unable to open player"))
        }
    }

    function openFolder(folderData) {
        var comp = Qt.createComponent("FolderVideosPage.qml")
        if (comp.status === Component.Ready) {
            mainWindow.pageStack.push(comp, {
                folderPath: folderData.folderPath,
                folderName: folderData.folderName,
                playCallback: function(url, fromStart) { mainWindow.openPlayer(url, fromStart) },
                detailsCallback: function(data) {
                    mediaInfoSheet.info = data
                    mediaInfoSheet.open()
                },
                deleteCallback: function(data) {
                    mainWindow.pendingDeleteVideo = data
                    deleteDialog.open()
                }
            })
        }
    }

    Component.onCompleted: {
        if (VideoLibrary.initialSource !== "") {
            var target = VideoLibrary.initialSource
            VideoLibrary.clearInitialSource()
            Qt.callLater(function() { mainWindow.openPlayer(target, false) })
        }
    }

    FileDialog {
        id: filePicker
        title: qsTr("Open Video File")
        nameFilters: [
            qsTr("Video Files (*.mp4 *.mkv *.webm *.avi *.mov *.m4v *.3gp *.ts *.mpg *.mpeg *.ogv *.wmv)"),
            qsTr("All Files (*)")
        ]
        onAccepted: mainWindow.openPlayer(selectedFile, false)
    }

    FolderDialog {
        id: folderPicker
        title: qsTr("Add Video Folder")
        onAccepted: {
            VideoLibrary.addCustomFolder(selectedFolder)
            mainWindow.toastHandler.show(qsTr("Folder added to library"))
        }
    }

    NetworkStreamSheet {
        id: networkStreamSheet
        onStreamSelected: function(url) {
            mainWindow.openPlayer(url, false)
        }
    }

    MediaInfoSheet {
        id: mediaInfoSheet
        onCopiedPath: mainWindow.toastHandler.show(qsTr("Path copied to clipboard"))
    }

    Popup {
        id: deleteDialog
        anchors.centerIn: Overlay.overlay
        width: Math.min(mainWindow.width - 32, 360)
        modal: true
        focus: true
        padding: 20
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            radius: 16
            color: Atmosphere.primaryColor
            border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 14

            CutieLabel {
                text: qsTr("Delete Video?")
                font.pixelSize: 18
                font.bold: true
                Layout.fillWidth: true
            }

            CutieLabel {
                text: mainWindow.pendingDeleteVideo
                    ? qsTr("Permanently delete \"%1\" from storage?").arg(mainWindow.pendingDeleteVideo.fileName || "")
                    : ""
                font.pixelSize: 13
                opacity: 0.8
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Cancel")
                    color: Atmosphere.secondaryColor
                    onClicked: deleteDialog.close()
                }

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Delete")
                    color: "#dc2626"
                    onClicked: {
                        if (mainWindow.pendingDeleteVideo && VideoLibrary.deleteVideo(mainWindow.pendingDeleteVideo.filePath)) {
                            mainWindow.toastHandler.show(qsTr("Video deleted"))
                        } else {
                            mainWindow.toastHandler.show(qsTr("Could not delete video"))
                        }
                        mainWindow.pendingDeleteVideo = null
                        deleteDialog.close()
                    }
                }
            }
        }
    }

    initialPage: CutiePage {
        width: mainWindow.width
        height: mainWindow.height

        Flickable {
            anchors.fill: parent
            contentHeight: rootColumn.height + 36
            clip: true

            Column {
                id: rootColumn
                width: parent.width
                spacing: 14

                // ── Page Header & Top Action Bar ─────────────────────────────
                CutiePageHeader {
                    width: parent.width
                    title: mainWindow.title
                    description: VideoLibrary.totalCount > 0
                        ? qsTr("%1 video(s) • %2 new").arg(VideoLibrary.totalCount).arg(VideoLibrary.newCount)
                        : qsTr("Local folders & network streams")
                }

                // Quick MX Action Strip (Open File, Stream, Add Folder, Sort, Refresh)
                RowLayout {
                    width: parent.width - 32
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 8

                    CutieButton {
                        Layout.fillWidth: true
                        text: qsTr("Open")
                        onClicked: filePicker.open()
                    }

                    CutieButton {
                        Layout.fillWidth: true
                        text: qsTr("Stream")
                        onClicked: networkStreamSheet.open()
                    }

                    CutieButton {
                        text: qsTr("+Dir")
                        onClicked: folderPicker.open()
                    }

                    CutieButton {
                        text: qsTr("Sort")
                        onClicked: sortMenu.open()
                    }

                    CutieButton {
                        text: "↻"
                        implicitWidth: 38
                        onClicked: {
                            VideoLibrary.refresh()
                            mainWindow.toastHandler.show(qsTr("Library refreshed"))
                        }
                    }
                }

                // ── MX-Style Continue Watching Banner ────────────────────────
                Card {
                    visible: VideoLibrary.hasLastPlayed
                    padding: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            radius: 22
                            color: "#0ea5e9"

                            Text {
                                anchors.centerIn: parent
                                text: "▶"
                                font.pixelSize: 18
                                color: "#ffffff"
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            CutieLabel {
                                text: qsTr("Continue Watching")
                                font.pixelSize: 11
                                font.bold: true
                                color: "#38bdf8"
                            }

                            CutieLabel {
                                Layout.fillWidth: true
                                text: VideoLibrary.lastPlayed.title || VideoLibrary.lastPlayed.fileName || ""
                                font.pixelSize: 14
                                font.bold: true
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            CutieLabel {
                                Layout.fillWidth: true
                                text: VideoLibrary.lastPlayed.savedPositionText
                                    ? qsTr("Paused at %1%2")
                                        .arg(VideoLibrary.lastPlayed.savedPositionText)
                                        .arg(VideoLibrary.lastPlayed.durationText ? " / " + VideoLibrary.lastPlayed.durationText : "")
                                    : (VideoLibrary.lastPlayed.folderName || qsTr("Recently played"))
                                font.pixelSize: 11
                                opacity: 0.7
                                elide: Text.ElideRight
                            }
                        }

                        CutieButton {
                            text: qsTr("Resume")
                            onClicked: mainWindow.openPlayer(VideoLibrary.lastPlayed.fileUrl, false)
                        }
                    }

                    // Progress indicator
                    Rectangle {
                        visible: (VideoLibrary.lastPlayed.progress || 0) > 0.01
                        Layout.fillWidth: true
                        height: 3
                        radius: 2
                        color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.15)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            radius: 2
                            width: parent.width * Math.min(1.0, Math.max(0.0, VideoLibrary.lastPlayed.progress || 0))
                            color: "#38bdf8"
                        }
                    }
                }

                // ── Search Box ───────────────────────────────────────────────
                CutieSearchBox {
                    width: parent.width - 32
                    anchors.horizontalCenter: parent.horizontalCenter
                    placeholderText: qsTr("Search videos or folders...")
                    text: VideoLibrary.searchQuery
                    onTextChanged: {
                        if (VideoLibrary.searchQuery !== text)
                            VideoLibrary.searchQuery = text
                    }
                }

                // ── Segmented Cutie Tabs (Folders | All Videos | Recent) ─────
                Rectangle {
                    width: parent.width - 32
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 42
                    radius: 14
                    color: Qt.rgba(
                        Atmosphere.secondaryAlphaColor.r,
                        Atmosphere.secondaryAlphaColor.g,
                        Atmosphere.secondaryAlphaColor.b,
                        0.16
                    )

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 4

                        Repeater {
                            model: [ qsTr("Folders"), qsTr("All Videos"), qsTr("Recent") ]

                            delegate: Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 10
                                color: mainWindow.currentTab === index
                                    ? Atmosphere.primaryColor
                                    : "transparent"

                                Behavior on color {
                                    ColorAnimation { duration: 150 }
                                }

                                CutieLabel {
                                    anchors.centerIn: parent
                                    text: modelData
                                    font.pixelSize: 13
                                    font.bold: mainWindow.currentTab === index
                                    opacity: mainWindow.currentTab === index ? 1.0 : 0.72
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: mainWindow.currentTab = index
                                }
                            }
                        }
                    }
                }

                // ── TAB 0: MX Player Folders View ────────────────────────────
                Card {
                    visible: mainWindow.currentTab === 0
                    padding: 10
                    spacing: 4

                    CutieLabel {
                        visible: VideoLibrary.folders.length === 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("No videos found in Videos, Downloads, or DCIM.\nTap Open, Stream, or +Dir to add media.")
                        font.pixelSize: 13
                        opacity: 0.7
                        padding: 20
                    }

                    Repeater {
                        model: VideoLibrary.folders

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 68

                            Rectangle {
                                anchors.fill: parent
                                radius: 12
                                color: Atmosphere.secondaryAlphaColor
                                opacity: folderMouse.pressed ? 0.22 : 0.0
                            }

                            MouseArea {
                                id: folderMouse
                                anchors.fill: parent
                                onClicked: mainWindow.openFolder(modelData)
                            }

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: 8
                                    rightMargin: 8
                                }
                                spacing: 12

                                // Folder thumbnail / icon tile
                                Rectangle {
                                    Layout.preferredWidth: 56
                                    Layout.preferredHeight: 46
                                    radius: 10
                                    clip: true
                                    color: Qt.rgba(Atmosphere.primaryColor.r, Atmosphere.primaryColor.g, Atmosphere.primaryColor.b, 0.35)
                                    border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.14)
                                    border.width: 1

                                    Image {
                                        anchors.fill: parent
                                        visible: Boolean(modelData.previewThumbUrl)
                                        source: modelData.previewThumbUrl || ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        opacity: 0.85
                                    }

                                    CutieLabel {
                                        anchors.centerIn: parent
                                        visible: !Boolean(modelData.previewThumbUrl)
                                        text: "📁"
                                        font.pixelSize: 20
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        CutieLabel {
                                            text: modelData.folderName
                                            font.pixelSize: 15
                                            font.bold: true
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        // MX-style NEW count pill on folders
                                        Rectangle {
                                            visible: modelData.newCount > 0
                                            radius: 6
                                            color: "#0ea5e9"
                                            implicitWidth: folderNewTxt.implicitWidth + 10
                                            implicitHeight: folderNewTxt.implicitHeight + 4

                                            Text {
                                                id: folderNewTxt
                                                anchors.centerIn: parent
                                                text: qsTr("%1 NEW").arg(modelData.newCount)
                                                font.pixelSize: 9
                                                font.bold: true
                                                font.family: "Lato"
                                                color: "#ffffff"
                                            }
                                        }
                                    }

                                    CutieLabel {
                                        Layout.fillWidth: true
                                        text: qsTr("%1 video(s) • %2").arg(modelData.videoCount).arg(modelData.totalSize)
                                        font.pixelSize: 12
                                        opacity: 0.72
                                        elide: Text.ElideRight
                                    }
                                }

                                CutieLabel {
                                    text: "›"
                                    font.pixelSize: 22
                                    opacity: 0.55
                                }
                            }

                            Rectangle {
                                visible: index < VideoLibrary.folders.length - 1
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    bottom: parent.bottom
                                    leftMargin: 8
                                    rightMargin: 8
                                }
                                height: 1
                                color: Atmosphere.secondaryAlphaColor
                                opacity: 0.16
                            }
                        }
                    }
                }

                // ── TAB 1: All Videos View ───────────────────────────────────
                Card {
                    visible: mainWindow.currentTab === 1
                    padding: 10
                    spacing: 4

                    CutieLabel {
                        visible: VideoLibrary.videos.length === 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("No matching videos.")
                        font.pixelSize: 13
                        opacity: 0.7
                        padding: 20
                    }

                    Repeater {
                        model: VideoLibrary.videos

                        VideoRow {
                            videoData: modelData
                            showFolderBadge: true
                            showDivider: index < VideoLibrary.videos.length - 1
                            onPlayRequested: function(url, fromStart) {
                                mainWindow.openPlayer(url, fromStart)
                            }
                            onDetailsRequested: function(data) {
                                mediaInfoSheet.info = data
                                mediaInfoSheet.open()
                            }
                            onDeleteRequested: function(data) {
                                mainWindow.pendingDeleteVideo = data
                                deleteDialog.open()
                            }
                        }
                    }
                }

                // ── TAB 2: Recently Watched View ─────────────────────────────
                Card {
                    visible: mainWindow.currentTab === 2
                    padding: 10
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        visible: VideoLibrary.recentVideos.length > 0

                        CutieLabel {
                            text: qsTr("Playback History")
                            font.pixelSize: 14
                            font.bold: true
                            Layout.fillWidth: true
                            leftPadding: 6
                        }

                        CutieButton {
                            text: qsTr("Clear")
                            color: "transparent"
                            onClicked: {
                                VideoLibrary.clearHistory()
                                mainWindow.toastHandler.show(qsTr("Playback history cleared"))
                            }
                        }
                    }

                    CutieLabel {
                        visible: VideoLibrary.recentVideos.length === 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Videos you watch will appear here with saved resume positions.")
                        font.pixelSize: 13
                        opacity: 0.7
                        wrapMode: Text.WordWrap
                        padding: 20
                    }

                    Repeater {
                        model: VideoLibrary.recentVideos

                        VideoRow {
                            videoData: modelData
                            showFolderBadge: true
                            showDivider: index < VideoLibrary.recentVideos.length - 1
                            onPlayRequested: function(url, fromStart) {
                                mainWindow.openPlayer(url, fromStart)
                            }
                            onDetailsRequested: function(data) {
                                mediaInfoSheet.info = data
                                mediaInfoSheet.open()
                            }
                            onDeleteRequested: function(data) {
                                mainWindow.pendingDeleteVideo = data
                                deleteDialog.open()
                            }
                        }
                    }
                }
            }
        }

        // Sort Options Menu
        CutieMenu {
            id: sortMenu

            CutieMenuItem {
                text: (VideoLibrary.sortMode === "date" ? "✓ " : "") + qsTr("Sort by Date (Newest)")
                onTriggered: { VideoLibrary.sortMode = "date"; VideoLibrary.sortAscending = false }
            }
            CutieMenuItem {
                text: (VideoLibrary.sortMode === "name" ? "✓ " : "") + qsTr("Sort by Name (A–Z)")
                onTriggered: { VideoLibrary.sortMode = "name"; VideoLibrary.sortAscending = true }
            }
            CutieMenuItem {
                text: (VideoLibrary.sortMode === "size" ? "✓ " : "") + qsTr("Sort by Size (Largest)")
                onTriggered: { VideoLibrary.sortMode = "size"; VideoLibrary.sortAscending = false }
            }
            CutieMenuItem {
                text: (VideoLibrary.sortMode === "duration" ? "✓ " : "") + qsTr("Sort by Duration")
                onTriggered: { VideoLibrary.sortMode = "duration"; VideoLibrary.sortAscending = false }
            }
        }
    }
}
