import Cutie
import Cutie.Video
import QtMultimedia
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window

CutiePage {
    id: playerPage

    // Disable CutiePageStack horizontal swipe-back so horizontal drag always scrubs video
    swipeNavigationEnabled: false
    focus: true

    property var mainWindow: null
    property url initialUrl: ""
    property bool startFromBeginning: false

    // Playlist & Track State
    property var playlist: []
    property int currentIndex: 0
    property url currentUrl: ""
    property string currentTitle: ""
    property string currentResolution: ""
    property double pendingResumePos: 0
    property bool showResumeBanner: false
    property string resumeBannerText: ""

    // MX Playback Controls State
    property bool controlsVisible: true
    property bool screenLocked: false
    property bool lockHintVisible: false
    property bool showRemainingTime: false
    property real basePlaybackRate: 1.0
    property bool speedBoostActive: false
    property real volumeLevel: 0.85
    property bool isMuted: false

    // Aspect Mode: 0 = Fit, 1 = Crop, 2 = Stretch, 3 = 100% Original
    property int aspectMode: 0
    readonly property var aspectModeNames: [
        qsTr("Fit"), qsTr("Crop"), qsTr("Stretch"), qsTr("100%")
    ]
    property real videoZoom: 1.0
    property real videoPanX: 0.0
    property real videoPanY: 0.0
    property int videoRotation: 0

    // Loop Mode: 0 = Off, 1 = Repeat One, 2 = Repeat All
    property int loopMode: 0
    readonly property var loopModeNames: [ qsTr("Off"), qsTr("Repeat One"), qsTr("Repeat All") ]

    // A-B Repeat
    property int abRepeatA: -1
    property int abRepeatB: -1

    // Sleep Timer
    property int sleepMinutesRemaining: 0
    property bool sleepAfterCurrent: false

    // Gesture & HUD State
    property string gestureMode: "" // "", "seek", "brightness", "volume"
    property double seekPreviewMs: 0
    property double seekDeltaMs: 0
    property string centerHudText: ""
    property string centerHudSubText: ""
    property bool centerHudVisible: false
    property bool skipLeftFlash: false
    property bool skipRightFlash: false
    property int skipAccumSeconds: 0

    readonly property bool isPlaying: mediaPlayer.playbackState === MediaPlayer.PlayingState
    readonly property bool isBuffering: mediaPlayer.mediaStatus === MediaPlayer.LoadingMedia
                                        || mediaPlayer.mediaStatus === MediaPlayer.BufferingMedia
                                        || mediaPlayer.mediaStatus === MediaPlayer.StalledMedia
    readonly property bool hasPrevious: playlist.length > 1 && (currentIndex > 0 || loopMode === 2)
    readonly property bool hasNext: playlist.length > 1 && (currentIndex < playlist.length - 1 || loopMode === 2)

    function showCenterHud(mainText, subText) {
        centerHudText = mainText
        centerHudSubText = subText || ""
        centerHudVisible = true
        hudHideTimer.restart()
    }

    function showToast(msg) {
        if (mainWindow && mainWindow.toastHandler)
            mainWindow.toastHandler.show(msg)
        else
            showCenterHud(msg, "")
    }

    function resetAutoHide() {
        if (controlsVisible && isPlaying && !screenLocked)
            autoHideTimer.restart()
        else
            autoHideTimer.stop()
    }

    function saveCurrentProgress() {
        if (currentUrl.toString().length === 0)
            return
        if (mediaPlayer.duration > 0 || mediaPlayer.position > 0) {
            VideoLibrary.saveProgress(
                currentUrl,
                mediaPlayer.position,
                mediaPlayer.duration,
                currentResolution
            )
        }
    }

    function loadTrack(targetUrl, fromBeginning) {
        saveCurrentProgress()

        currentUrl = targetUrl
        var info = VideoLibrary.videoInfoForUrl(targetUrl)
        currentTitle = info.title || info.fileName || targetUrl.toString()
        currentResolution = info.resolution || ""

        abRepeatA = -1
        abRepeatB = -1
        videoZoom = 1.0
        videoPanX = 0.0
        videoPanY = 0.0
        showResumeBanner = false

        pendingResumePos = fromBeginning ? 0 : VideoLibrary.savedPosition(targetUrl)
        VideoLibrary.markPlayed(targetUrl, currentTitle)
        SubtitleManager.autoLoadForVideo(targetUrl)

        mediaPlayer.stop()
        mediaPlayer.source = targetUrl
        mediaPlayer.playbackRate = basePlaybackRate
        mediaPlayer.play()

        controlsVisible = true
        resetAutoHide()
    }

    function playNext() {
        if (playlist.length <= 1)
            return
        if (currentIndex < playlist.length - 1) {
            currentIndex += 1
        } else if (loopMode === 2) {
            currentIndex = 0
        } else {
            return
        }
        loadTrack(playlist[currentIndex].fileUrl, false)
    }

    function playPrevious() {
        if (mediaPlayer.position > 4000) {
            mediaPlayer.position = 0
            showCenterHud(qsTr("Restarted"), "00:00")
            return
        }
        if (playlist.length <= 1)
            return
        if (currentIndex > 0) {
            currentIndex -= 1
        } else if (loopMode === 2) {
            currentIndex = playlist.length - 1
        } else {
            return
        }
        loadTrack(playlist[currentIndex].fileUrl, false)
    }

    function togglePlayPause() {
        if (isPlaying) {
            mediaPlayer.pause()
            controlsVisible = true
            autoHideTimer.stop()
            saveCurrentProgress()
        } else {
            mediaPlayer.play()
            resetAutoHide()
        }
    }

    function seekRelative(deltaMs) {
        if (mediaPlayer.duration <= 0)
            return
        var nextPos = Math.max(0, Math.min(mediaPlayer.duration, mediaPlayer.position + deltaMs))
        mediaPlayer.position = nextPos
        SubtitleManager.updatePosition(nextPos)
    }

    function cycleAspectMode() {
        aspectMode = (aspectMode + 1) % 4
        videoZoom = 1.0
        videoPanX = 0.0
        videoPanY = 0.0
        showCenterHud(aspectModeNames[aspectMode], qsTr("Aspect Ratio"))
        resetAutoHide()
    }

    function cycleRotation() {
        videoRotation = (videoRotation + 90) % 360
        showCenterHud(videoRotation + "°", qsTr("Rotation"))
    }

    function toggleFullscreen() {
        if (!mainWindow)
            return
        if (mainWindow.visibility === Window.FullScreen)
            mainWindow.showNormal()
        else
            mainWindow.showFullScreen()
    }

    function exitPlayer() {
        saveCurrentProgress()
        mediaPlayer.stop()
        VideoLibrary.playbackActive = false
        if (mainWindow && mainWindow.visibility === Window.FullScreen)
            mainWindow.showNormal()
        if (mainWindow && mainWindow.pageStack)
            mainWindow.pageStack.pop()
    }

    function setSleepTimer(minutes, afterVideo) {
        sleepAfterCurrent = afterVideo
        sleepMinutesRemaining = minutes
        if (minutes > 0) {
            sleepCountdownTimer.restart()
            showToast(qsTr("Sleep timer set for %1 min").arg(minutes))
        } else if (afterVideo) {
            sleepCountdownTimer.stop()
            showToast(qsTr("Will pause after current video"))
        } else {
            sleepCountdownTimer.stop()
            showToast(qsTr("Sleep timer turned off"))
        }
    }

    Component.onCompleted: {
        VideoLibrary.playbackActive = true
        playlist = VideoLibrary.playlistForSource(initialUrl, true)
        currentIndex = 0
        for (var i = 0; i < playlist.length; ++i) {
            if (playlist[i].fileUrl === initialUrl.toString()) {
                currentIndex = i
                break
            }
        }
        loadTrack(initialUrl, startFromBeginning)
    }

    Component.onDestruction: {
        saveCurrentProgress()
        mediaPlayer.stop()
        SubtitleManager.clear()
        VideoLibrary.playbackActive = false
        if (mainWindow && mainWindow.visibility === Window.FullScreen)
            mainWindow.showNormal()
    }

    onIsCurrentItemChanged: {
        if (!isCurrentItem) {
            saveCurrentProgress()
            if (isPlaying)
                mediaPlayer.pause()
        }
    }

    // Keyboard shortcuts (great on desktop & Cutie keyboard devices)
    Keys.onPressed: function(event) {
        if (screenLocked) {
            if (event.key === Qt.Key_L || event.key === Qt.Key_Escape) {
                screenLocked = false
                controlsVisible = true
                showCenterHud(qsTr("Unlocked"), "")
                event.accepted = true
            }
            return
        }

        if (event.key === Qt.Key_Space || event.key === Qt.Key_MediaTogglePlayPause) {
            togglePlayPause()
            showCenterHud(isPlaying ? "▶" : "❚❚", isPlaying ? qsTr("Playing") : qsTr("Paused"))
            event.accepted = true
        } else if (event.key === Qt.Key_Left) {
            seekRelative(-10000)
            showCenterHud("« 10s", VideoLibrary.formatDuration(mediaPlayer.position))
            event.accepted = true
        } else if (event.key === Qt.Key_Right) {
            seekRelative(10000)
            showCenterHud("10s »", VideoLibrary.formatDuration(mediaPlayer.position))
            event.accepted = true
        } else if (event.key === Qt.Key_Up) {
            isMuted = false
            volumeLevel = Math.min(1.0, volumeLevel + 0.05)
            showCenterHud(qsTr("Volume"), Math.round(volumeLevel * 100) + "%")
            event.accepted = true
        } else if (event.key === Qt.Key_Down) {
            volumeLevel = Math.max(0.0, volumeLevel - 0.05)
            showCenterHud(qsTr("Volume"), Math.round(volumeLevel * 100) + "%")
            event.accepted = true
        } else if (event.key === Qt.Key_M) {
            isMuted = !isMuted
            showCenterHud(isMuted ? qsTr("Muted") : qsTr("Unmuted"), "")
            event.accepted = true
        } else if (event.key === Qt.Key_F) {
            toggleFullscreen()
            event.accepted = true
        } else if (event.key === Qt.Key_L) {
            screenLocked = true
            controlsVisible = false
            lockHintVisible = true
            lockHintTimer.restart()
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            if (mainWindow && mainWindow.visibility === Window.FullScreen)
                mainWindow.showNormal()
            else
                exitPlayer()
            event.accepted = true
        }
    }

    // ── Timers ───────────────────────────────────────────────────────────────
    Timer {
        id: autoHideTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (isPlaying && !seekSlider.pressed && !speedSheet.opened
                && !audioSheet.opened && !subtitleSheet.opened && !moreSheet.opened) {
                controlsVisible = false
            }
        }
    }

    Timer {
        id: hudHideTimer
        interval: 950
        repeat: false
        onTriggered: centerHudVisible = false
    }

    Timer {
        id: lockHintTimer
        interval: 2800
        repeat: false
        onTriggered: lockHintVisible = false
    }

    Timer {
        id: resumeBannerTimer
        interval: 5500
        repeat: false
        onTriggered: showResumeBanner = false
    }

    Timer {
        id: progressAutosaveTimer
        interval: 5000
        running: playerPage.isPlaying
        repeat: true
        onTriggered: playerPage.saveCurrentProgress()
    }

    Timer {
        id: sleepCountdownTimer
        interval: 60000
        repeat: true
        onTriggered: {
            if (sleepMinutesRemaining > 1) {
                sleepMinutesRemaining -= 1
            } else {
                sleepMinutesRemaining = 0
                stop()
                if (isPlaying) {
                    mediaPlayer.pause()
                    controlsVisible = true
                }
                showCenterHud(qsTr("Sleep Timer"), qsTr("Playback paused"))
            }
        }
    }

    Timer {
        id: skipFlashTimer
        interval: 650
        repeat: false
        onTriggered: {
            skipLeftFlash = false
            skipRightFlash = false
            skipAccumSeconds = 0
        }
    }

    // ── Core Qt6 Multimedia Player ───────────────────────────────────────────
    MediaPlayer {
        id: mediaPlayer
        audioOutput: AudioOutput {
            id: audioOut
            volume: playerPage.isMuted ? 0.0 : playerPage.volumeLevel
            muted: playerPage.isMuted
        }
        videoOutput: videoOutput

        onPositionChanged: {
            SubtitleManager.updatePosition(position)
            if (playerPage.abRepeatA >= 0 && playerPage.abRepeatB > playerPage.abRepeatA
                && position >= playerPage.abRepeatB) {
                mediaPlayer.position = playerPage.abRepeatA
            }
        }

        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia) {
                if (videoOutput.videoSink && videoOutput.videoSink.videoSize.width > 0) {
                    var sz = videoOutput.videoSink.videoSize
                    playerPage.currentResolution = sz.width + "×" + sz.height
                }

                if (playerPage.pendingResumePos > 3000 && mediaPlayer.seekable
                    && (mediaPlayer.duration <= 0 || playerPage.pendingResumePos < mediaPlayer.duration - 2500)) {
                    var resumeAt = playerPage.pendingResumePos
                    playerPage.pendingResumePos = 0
                    mediaPlayer.position = resumeAt
                    playerPage.resumeBannerText = qsTr("Resumed from %1").arg(VideoLibrary.formatDuration(resumeAt))
                    playerPage.showResumeBanner = true
                    resumeBannerTimer.restart()
                }
            } else if (mediaStatus === MediaPlayer.EndOfMedia) {
                playerPage.saveCurrentProgress()
                if (playerPage.sleepAfterCurrent) {
                    playerPage.sleepAfterCurrent = false
                    playerPage.controlsVisible = true
                    playerPage.showCenterHud(qsTr("Sleep Timer"), qsTr("Ended after video"))
                } else if (playerPage.loopMode === 1) {
                    mediaPlayer.position = 0
                    mediaPlayer.play()
                } else if (playerPage.hasNext) {
                    playerPage.playNext()
                } else {
                    playerPage.controlsVisible = true
                }
            }
        }

        onErrorOccurred: function(err, errString) {
            playerPage.controlsVisible = true
            playerPage.showCenterHud(qsTr("Playback Error"), errString || qsTr("Unsupported format"))
        }
    }

    // ── Black Theater Canvas & Zoomable/Rotatable VideoOutput ────────────────
    Rectangle {
        id: theaterBg
        anchors.fill: parent
        color: "#000000"
        clip: true

        Item {
            id: videoStage
            anchors.centerIn: parent
            readonly property bool swappedAxes: playerPage.videoRotation === 90 || playerPage.videoRotation === 270
            width: swappedAxes ? theaterBg.height : theaterBg.width
            height: swappedAxes ? theaterBg.width : theaterBg.height
            rotation: playerPage.videoRotation
            scale: {
                if (playerPage.aspectMode === 3 && videoOutput.videoSink
                    && videoOutput.videoSink.videoSize.width > 0 && width > 0 && height > 0) {
                    var vw = videoOutput.videoSink.videoSize.width
                    var vh = videoOutput.videoSink.videoSize.height
                    var fitScale = Math.min(width / vw, height / vh)
                    if (fitScale > 0)
                        return (1.0 / fitScale) * playerPage.videoZoom
                }
                return playerPage.videoZoom
            }
            transform: Translate {
                x: playerPage.videoPanX
                y: playerPage.videoPanY
            }

            VideoOutput {
                id: videoOutput
                anchors.fill: parent
                fillMode: {
                    if (playerPage.aspectMode === 1) return VideoOutput.PreserveAspectCrop
                    if (playerPage.aspectMode === 2) return VideoOutput.Stretch
                    return VideoOutput.PreserveAspectFit
                }
            }
        }

        // Software brightness dimming overlay (works everywhere without requiring root)
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: Math.max(0.0, 1.0 - VideoLibrary.brightness) * 0.85
            z: 2
        }

        // Buffering spinner
        BusyIndicator {
            anchors.centerIn: parent
            running: playerPage.isBuffering
            visible: running
            z: 6
        }

        // ── External Subtitle Overlay ────────────────────────────────────────
        Rectangle {
            id: subtitleBox
            visible: SubtitleManager.currentText !== ""
            z: 5
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: playerPage.controlsVisible ? 128 : 28
            width: Math.min(parent.width - 36, subtitleText.implicitWidth + 24)
            height: subtitleText.implicitHeight + 12
            radius: 8
            color: Qt.rgba(0, 0, 0, 0.62)

            Behavior on anchors.bottomMargin {
                NumberAnimation { duration: 180; easing.type: Easing.InOutQuad }
            }

            Text {
                id: subtitleText
                anchors.centerIn: parent
                width: Math.min(theaterBg.width - 60, implicitWidth)
                text: SubtitleManager.currentText
                color: "#ffffff"
                font.family: "Lato"
                font.pixelSize: Math.round(18 * SubtitleManager.fontScale)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                style: Text.Outline
                styleColor: "#000000"
            }
        }

        // ── MX Gesture Touch Layer (Pinch + Swipe Brightness/Volume/Seek + Double-Tap + Long-Press 2x) ──
        Item {
            id: gestureLayer
            anchors.fill: parent
            z: 8

            PinchHandler {
                id: pinchHandler
                enabled: !playerPage.screenLocked
                target: null
                property real startZoom: 1.0

                onActiveChanged: {
                    if (active) {
                        startZoom = playerPage.videoZoom
                    }
                }
                onActiveScaleChanged: {
                    var nextZoom = Math.max(0.5, Math.min(3.0, startZoom * activeScale))
                    playerPage.videoZoom = nextZoom
                    playerPage.showCenterHud(Math.round(nextZoom * 100) + "%", qsTr("Zoom"))
                }
            }

            Timer {
                id: singleTapTimer
                interval: 230
                repeat: false
                onTriggered: {
                    if (playerPage.screenLocked) {
                        playerPage.lockHintVisible = !playerPage.lockHintVisible
                        if (playerPage.lockHintVisible)
                            lockHintTimer.restart()
                    } else {
                        playerPage.controlsVisible = !playerPage.controlsVisible
                        playerPage.resetAutoHide()
                    }
                }
            }

            Timer {
                id: longPressSpeedTimer
                interval: 450
                repeat: false
                onTriggered: {
                    if (!playerPage.screenLocked && playerPage.gestureMode === "" && gestureMouse.pressed) {
                        playerPage.speedBoostActive = true
                        mediaPlayer.playbackRate = 2.0
                        singleTapTimer.stop()
                    }
                }
            }

            MouseArea {
                id: gestureMouse
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton

                property real pressX: 0
                property real pressY: 0
                property real lastTapTime: 0
                property real lastTapX: 0
                property real startBrightness: 1.0
                property real startVolume: 0.85
                property double startPositionMs: 0
                property real startPanX: 0
                property real startPanY: 0
                property bool dragged: false

                onPressed: function(mouse) {
                    pressX = mouse.x
                    pressY = mouse.y
                    dragged = false
                    playerPage.gestureMode = ""
                    startBrightness = VideoLibrary.brightness
                    startVolume = playerPage.volumeLevel
                    startPositionMs = mediaPlayer.position
                    startPanX = playerPage.videoPanX
                    startPanY = playerPage.videoPanY
                    if (!playerPage.screenLocked)
                        longPressSpeedTimer.restart()
                }

                onPositionChanged: function(mouse) {
                    if (playerPage.screenLocked || playerPage.speedBoostActive)
                        return

                    var dx = mouse.x - pressX
                    var dy = mouse.y - pressY

                    if (!dragged && (Math.abs(dx) > 14 || Math.abs(dy) > 14)) {
                        dragged = true
                        longPressSpeedTimer.stop()
                        singleTapTimer.stop()

                        if (playerPage.videoZoom > 1.05) {
                            playerPage.gestureMode = "pan"
                        } else if (Math.abs(dx) > Math.abs(dy)) {
                            playerPage.gestureMode = "seek"
                            playerPage.seekPreviewMs = startPositionMs
                            playerPage.seekDeltaMs = 0
                        } else if (pressX < width * 0.5) {
                            playerPage.gestureMode = "brightness"
                        } else {
                            playerPage.gestureMode = "volume"
                        }
                    }

                    if (!dragged)
                        return

                    if (playerPage.gestureMode === "pan") {
                        var maxPanX = (width * (playerPage.videoZoom - 1.0)) * 0.5
                        var maxPanY = (height * (playerPage.videoZoom - 1.0)) * 0.5
                        playerPage.videoPanX = Math.max(-maxPanX, Math.min(maxPanX, startPanX + dx))
                        playerPage.videoPanY = Math.max(-maxPanY, Math.min(maxPanY, startPanY + dy))
                    } else if (playerPage.gestureMode === "seek") {
                        if (mediaPlayer.duration > 0) {
                            var scrubSpanMs = Math.min(mediaPlayer.duration, 120000)
                            var delta = Math.round((dx / Math.max(width, 200)) * scrubSpanMs)
                            var target = Math.max(0, Math.min(mediaPlayer.duration, startPositionMs + delta))
                            playerPage.seekPreviewMs = target
                            playerPage.seekDeltaMs = target - startPositionMs
                        }
                    } else if (playerPage.gestureMode === "brightness") {
                        var bDelta = -dy / Math.max(height * 0.65, 180)
                        VideoLibrary.brightness = Math.max(0.08, Math.min(1.0, startBrightness + bDelta))
                    } else if (playerPage.gestureMode === "volume") {
                        playerPage.isMuted = false
                        var vDelta = -dy / Math.max(height * 0.65, 180)
                        playerPage.volumeLevel = Math.max(0.0, Math.min(1.0, startVolume + vDelta))
                    }
                }

                onReleased: function(mouse) {
                    longPressSpeedTimer.stop()

                    if (playerPage.speedBoostActive) {
                        playerPage.speedBoostActive = false
                        mediaPlayer.playbackRate = playerPage.basePlaybackRate
                        return
                    }

                    if (dragged) {
                        if (playerPage.gestureMode === "seek" && mediaPlayer.duration > 0) {
                            mediaPlayer.position = playerPage.seekPreviewMs
                            SubtitleManager.updatePosition(playerPage.seekPreviewMs)
                        }
                        playerPage.gestureMode = ""
                        dragged = false
                        return
                    }

                    // Distinguish single tap vs MX double-tap (Left -10s / Center Play-Pause / Right +10s)
                    var nowMs = Date.now()
                    if (!playerPage.screenLocked && (nowMs - lastTapTime) < 260
                        && Math.abs(mouse.x - lastTapX) < width * 0.25) {
                        singleTapTimer.stop()
                        lastTapTime = 0

                        if (mouse.x < width * 0.35) {
                            playerPage.seekRelative(-10000)
                            playerPage.skipAccumSeconds += 10
                            playerPage.skipLeftFlash = true
                            playerPage.skipRightFlash = false
                            skipFlashTimer.restart()
                        } else if (mouse.x > width * 0.65) {
                            playerPage.seekRelative(10000)
                            playerPage.skipAccumSeconds += 10
                            playerPage.skipRightFlash = true
                            playerPage.skipLeftFlash = false
                            skipFlashTimer.restart()
                        } else {
                            playerPage.togglePlayPause()
                            playerPage.showCenterHud(
                                playerPage.isPlaying ? "▶" : "❚❚",
                                playerPage.isPlaying ? qsTr("Playing") : qsTr("Paused")
                            )
                        }
                    } else {
                        lastTapTime = nowMs
                        lastTapX = mouse.x
                        singleTapTimer.restart()
                    }
                }

                onCanceled: {
                    longPressSpeedTimer.stop()
                    if (playerPage.speedBoostActive) {
                        playerPage.speedBoostActive = false
                        mediaPlayer.playbackRate = playerPage.basePlaybackRate
                    }
                    playerPage.gestureMode = ""
                    dragged = false
                }
            }
        }

        // ── Double-Tap Skip Visual Ripples (Left / Right) ────────────────────
        Rectangle {
            visible: playerPage.skipLeftFlash
            z: 9
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 28
            width: 84
            height: 84
            radius: 42
            color: Qt.rgba(0, 0, 0, 0.58)
            border.color: Qt.rgba(1, 1, 1, 0.25)
            border.width: 1

            Column {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    text: "«"
                    font.pixelSize: 22
                    font.bold: true
                    color: "#ffffff"
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "-" + playerPage.skipAccumSeconds + "s"
                    font.pixelSize: 13
                    font.bold: true
                    font.family: "Lato"
                    color: "#38bdf8"
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        Rectangle {
            visible: playerPage.skipRightFlash
            z: 9
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: 28
            width: 84
            height: 84
            radius: 42
            color: Qt.rgba(0, 0, 0, 0.58)
            border.color: Qt.rgba(1, 1, 1, 0.25)
            border.width: 1

            Column {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    text: "»"
                    font.pixelSize: 22
                    font.bold: true
                    color: "#ffffff"
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "+" + playerPage.skipAccumSeconds + "s"
                    font.pixelSize: 13
                    font.bold: true
                    font.family: "Lato"
                    color: "#38bdf8"
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        // ── Long-Press 2.0x Speed Boost Pill ─────────────────────────────────
        Rectangle {
            visible: playerPage.speedBoostActive
            z: 12
            anchors.top: parent.top
            anchors.topMargin: 24
            anchors.horizontalCenter: parent.horizontalCenter
            radius: 18
            color: Qt.rgba(0, 0, 0, 0.75)
            border.color: "#38bdf8"
            border.width: 1
            width: boostLbl.implicitWidth + 28
            height: 36

            Text {
                id: boostLbl
                anchors.centerIn: parent
                text: qsTr("2.0x Speed »»")
                font.pixelSize: 13
                font.bold: true
                font.family: "Lato"
                color: "#ffffff"
            }
        }

        // ── MX Vertical Brightness HUD (Left Swipe) ──────────────────────────
        Rectangle {
            visible: playerPage.gestureMode === "brightness"
            z: 12
            anchors.centerIn: parent
            width: 72
            height: 184
            radius: 20
            color: Qt.rgba(0, 0, 0, 0.74)
            border.color: Qt.rgba(1, 1, 1, 0.16)
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "☀"
                    font.pixelSize: 20
                    color: "#fbbf24"
                }

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 8
                    Layout.fillHeight: true

                    Rectangle {
                        anchors.fill: parent
                        radius: 4
                        color: Qt.rgba(1, 1, 1, 0.22)
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: parent.height * Math.min(1.0, Math.max(0.0, VideoLibrary.brightness))
                        radius: 4
                        color: "#fbbf24"
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Math.round(VideoLibrary.brightness * 100) + "%"
                    font.pixelSize: 12
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }
            }
        }

        // ── MX Vertical Volume HUD (Right Swipe) ─────────────────────────────
        Rectangle {
            visible: playerPage.gestureMode === "volume"
            z: 12
            anchors.centerIn: parent
            width: 72
            height: 184
            radius: 20
            color: Qt.rgba(0, 0, 0, 0.74)
            border.color: Qt.rgba(1, 1, 1, 0.16)
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: playerPage.volumeLevel <= 0.01 ? "🔇" : "🔊"
                    font.pixelSize: 18
                    color: "#38bdf8"
                }

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 8
                    Layout.fillHeight: true

                    Rectangle {
                        anchors.fill: parent
                        radius: 4
                        color: Qt.rgba(1, 1, 1, 0.22)
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: parent.height * Math.min(1.0, Math.max(0.0, playerPage.volumeLevel))
                        radius: 4
                        color: "#38bdf8"
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Math.round(playerPage.volumeLevel * 100) + "%"
                    font.pixelSize: 12
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }
            }
        }

        // ── MX Horizontal Scrub / Seek Center HUD ────────────────────────────
        Rectangle {
            visible: playerPage.gestureMode === "seek"
            z: 12
            anchors.centerIn: parent
            radius: 16
            color: Qt.rgba(0, 0, 0, 0.76)
            border.color: Qt.rgba(1, 1, 1, 0.18)
            border.width: 1
            width: Math.max(170, seekHudCol.implicitWidth + 34)
            height: seekHudCol.implicitHeight + 24

            Column {
                id: seekHudCol
                anchors.centerIn: parent
                spacing: 4

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: VideoLibrary.formatDuration(playerPage.seekPreviewMs)
                    font.pixelSize: 28
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                        var sign = playerPage.seekDeltaMs >= 0 ? "+" : "-"
                        return "[" + sign + VideoLibrary.formatDuration(Math.abs(playerPage.seekDeltaMs)) + "]"
                    }
                    font.pixelSize: 14
                    font.bold: true
                    font.family: "Lato"
                    color: "#38bdf8"
                }
            }
        }

        // ── Generic Center Status HUD (Zoom, Aspect, Play/Pause, etc.) ───────
        Rectangle {
            visible: playerPage.centerHudVisible && playerPage.gestureMode === ""
            z: 12
            anchors.centerIn: parent
            radius: 16
            color: Qt.rgba(0, 0, 0, 0.72)
            border.color: Qt.rgba(1, 1, 1, 0.15)
            border.width: 1
            width: Math.max(124, genericHudCol.implicitWidth + 32)
            height: genericHudCol.implicitHeight + 20

            Column {
                id: genericHudCol
                anchors.centerIn: parent
                spacing: 3

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: playerPage.centerHudText
                    font.pixelSize: 22
                    font.bold: true
                    font.family: "Lato"
                    color: "#ffffff"
                }

                Text {
                    visible: playerPage.centerHudSubText !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: playerPage.centerHudSubText
                    font.pixelSize: 12
                    font.family: "Lato"
                    color: "#cbd5e1"
                }
            }
        }

        // ── MX Resume Banner ("Resumed from MM:SS • Start Over") ─────────────
        Rectangle {
            visible: playerPage.showResumeBanner && !playerPage.screenLocked
            z: 13
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: bottomBar.top
            anchors.bottomMargin: 12
            radius: 14
            color: Qt.rgba(Atmosphere.primaryColor.r, Atmosphere.primaryColor.g, Atmosphere.primaryColor.b, 0.92)
            border.color: Qt.rgba(1, 1, 1, 0.2)
            border.width: 1
            width: Math.min(parent.width - 32, resumeRow.implicitWidth + 24)
            height: 44

            RowLayout {
                id: resumeRow
                anchors.centerIn: parent
                spacing: 12

                CutieLabel {
                    text: playerPage.resumeBannerText
                    font.pixelSize: 13
                    font.bold: true
                }

                CutieButton {
                    text: qsTr("Start Over")
                    implicitHeight: 30
                    color: "#0ea5e9"
                    onClicked: {
                        mediaPlayer.position = 0
                        playerPage.showResumeBanner = false
                        playerPage.showCenterHud("00:00", qsTr("Restarted"))
                    }
                }
            }
        }

        // ── Screen Lock Floating Unlock Button (MX Kids / Pocket Lock) ───────
        CutieButton {
            visible: playerPage.screenLocked && playerPage.lockHintVisible
            z: 15
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 20
            text: qsTr("🔓 Unlock")
            color: Qt.rgba(Atmosphere.primaryColor.r, Atmosphere.primaryColor.g, Atmosphere.primaryColor.b, 0.88)
            onClicked: {
                playerPage.screenLocked = false
                playerPage.lockHintVisible = false
                playerPage.controlsVisible = true
                playerPage.showCenterHud(qsTr("Unlocked"), "")
                playerPage.resetAutoHide()
            }
        }

        // ── TOP MX / CUTIE TRANSLUCENT CONTROL BAR ───────────────────────────
        Rectangle {
            id: topBar
            z: 10
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: topBarContent.implicitHeight + 20
            visible: opacity > 0.01
            opacity: (playerPage.controlsVisible && !playerPage.screenLocked) ? 1.0 : 0.0
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.84) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.0) }
            }

            Behavior on opacity {
                NumberAnimation { duration: 180 }
            }

            RowLayout {
                id: topBarContent
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    leftMargin: 10
                    rightMargin: 10
                    topMargin: 10
                }
                spacing: 6

                CutieButton {
                    text: "‹"
                    font.pixelSize: 22
                    implicitWidth: 38
                    implicitHeight: 38
                    color: Qt.rgba(1, 1, 1, 0.12)
                    onClicked: playerPage.exitPlayer()
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        text: playerPage.currentTitle
                        color: "#ffffff"
                        font.family: "Lato"
                        font.pixelSize: 15
                        font.bold: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Row {
                        spacing: 6

                        Text {
                            text: playerPage.currentUrl.toString().startsWith("file:") ? "HW" : "STREAM"
                            color: "#38bdf8"
                            font.family: "Lato"
                            font.pixelSize: 10
                            font.bold: true
                        }

                        Text {
                            visible: playerPage.currentResolution !== ""
                            text: playerPage.currentResolution
                            color: "#cbd5e1"
                            font.family: "Lato"
                            font.pixelSize: 10
                        }

                        Text {
                            visible: playerPage.sleepMinutesRemaining > 0 || playerPage.sleepAfterCurrent
                            text: playerPage.sleepAfterCurrent
                                ? qsTr("• Sleep: End")
                                : qsTr("• Sleep: %1m").arg(playerPage.sleepMinutesRemaining)
                            color: "#fbbf24"
                            font.family: "Lato"
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }
                }

                // Speed Pill
                CutieButton {
                    text: playerPage.basePlaybackRate.toFixed(2).replace(/\.00$/, "") + "x"
                    implicitHeight: 34
                    color: playerPage.basePlaybackRate !== 1.0 ? "#0ea5e9" : Qt.rgba(1, 1, 1, 0.14)
                    onClicked: {
                        autoHideTimer.stop()
                        speedSheet.open()
                    }
                }

                // Audio Tracks
                CutieButton {
                    text: "♫"
                    implicitWidth: 36
                    implicitHeight: 34
                    color: Qt.rgba(1, 1, 1, 0.14)
                    onClicked: {
                        autoHideTimer.stop()
                        audioSheet.open()
                    }
                }

                // Subtitles (CC)
                CutieButton {
                    text: "CC"
                    implicitHeight: 34
                    color: (SubtitleManager.hasExternalSubtitles && SubtitleManager.enabled)
                           || mediaPlayer.activeSubtitleTrack >= 0
                        ? "#0ea5e9"
                        : Qt.rgba(1, 1, 1, 0.14)
                    onClicked: {
                        autoHideTimer.stop()
                        subtitleSheet.open()
                    }
                }

                // Frame Snapshot
                CutieButton {
                    text: "📷"
                    implicitWidth: 36
                    implicitHeight: 34
                    color: Qt.rgba(1, 1, 1, 0.14)
                    onClicked: {
                        var saved = VideoLibrary.takeSnapshot(videoOutput.videoSink, playerPage.currentTitle)
                        if (saved !== "")
                            playerPage.showToast(qsTr("Saved snapshot: %1").arg(saved))
                        else
                            playerPage.showToast(qsTr("Could not capture frame"))
                        playerPage.resetAutoHide()
                    }
                }

                // More Options (Loop, A-B Repeat, Rotation, Sleep Timer, Info)
                CutieButton {
                    text: "⋮"
                    implicitWidth: 34
                    implicitHeight: 34
                    color: Qt.rgba(1, 1, 1, 0.14)
                    onClicked: {
                        autoHideTimer.stop()
                        moreSheet.open()
                    }
                }
            }
        }

        // ── BOTTOM MX / CUTIE TRANSLUCENT CONTROL BAR ────────────────────────
        Rectangle {
            id: bottomBar
            z: 10
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: bottomCol.implicitHeight + 24
            visible: opacity > 0.01
            opacity: (playerPage.controlsVisible && !playerPage.screenLocked) ? 1.0 : 0.0
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.88) }
            }

            Behavior on opacity {
                NumberAnimation { duration: 180 }
            }

            ColumnLayout {
                id: bottomCol
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    leftMargin: 12
                    rightMargin: 12
                    bottomMargin: 12
                }
                spacing: 8

                // A-B Repeat Active Indicator Bar
                RowLayout {
                    visible: playerPage.abRepeatA >= 0
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: playerPage.abRepeatB > playerPage.abRepeatA
                            ? qsTr("A–B Loop: %1 → %2")
                                .arg(VideoLibrary.formatDuration(playerPage.abRepeatA))
                                .arg(VideoLibrary.formatDuration(playerPage.abRepeatB))
                            : qsTr("A Point set at %1 (set B in menu)")
                                .arg(VideoLibrary.formatDuration(playerPage.abRepeatA))
                        color: "#38bdf8"
                        font.family: "Lato"
                        font.pixelSize: 11
                        font.bold: true
                        Layout.fillWidth: true
                    }

                    CutieButton {
                        text: qsTr("Clear A-B")
                        implicitHeight: 26
                        color: Qt.rgba(1, 1, 1, 0.16)
                        onClicked: {
                            playerPage.abRepeatA = -1
                            playerPage.abRepeatB = -1
                        }
                    }
                }

                // Timeline Scrubber Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: VideoLibrary.formatDuration(
                            seekSlider.pressed ? Math.round(seekSlider.value) : mediaPlayer.position
                        )
                        color: "#ffffff"
                        font.family: "Lato"
                        font.pixelSize: 12
                        font.bold: true
                        Layout.preferredWidth: 52
                    }

                    CutieSlider {
                        id: seekSlider
                        Layout.fillWidth: true
                        from: 0
                        to: Math.max(1, mediaPlayer.duration)
                        enabled: mediaPlayer.duration > 0 && mediaPlayer.seekable
                        value: pressed ? value : mediaPlayer.position

                        onMoved: {
                            mediaPlayer.position = Math.round(value)
                            SubtitleManager.updatePosition(Math.round(value))
                        }

                        onPressedChanged: {
                            if (pressed)
                                autoHideTimer.stop()
                            else
                                playerPage.resetAutoHide()
                        }
                    }

                    Text {
                        text: {
                            if (mediaPlayer.duration <= 0)
                                return "--:--"
                            if (playerPage.showRemainingTime) {
                                var rem = Math.max(0, mediaPlayer.duration - mediaPlayer.position)
                                return "-" + VideoLibrary.formatDuration(rem)
                            }
                            return VideoLibrary.formatDuration(mediaPlayer.duration)
                        }
                        color: "#e2e8f0"
                        font.family: "Lato"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignRight
                        Layout.preferredWidth: 58

                        MouseArea {
                            anchors.fill: parent
                            onClicked: playerPage.showRemainingTime = !playerPage.showRemainingTime
                        }
                    }
                }

                // Transport & MX Quick Action Buttons Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    // Kids / Pocket Lock
                    CutieButton {
                        text: "🔒"
                        implicitWidth: 38
                        implicitHeight: 38
                        color: Qt.rgba(1, 1, 1, 0.14)
                        onClicked: {
                            playerPage.screenLocked = true
                            playerPage.controlsVisible = false
                            playerPage.lockHintVisible = true
                            lockHintTimer.restart()
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Previous Video
                    CutieButton {
                        text: "⏮"
                        implicitWidth: 38
                        implicitHeight: 38
                        enabled: playerPage.hasPrevious || mediaPlayer.position > 4000
                        opacity: enabled ? 1.0 : 0.4
                        color: Qt.rgba(1, 1, 1, 0.12)
                        onClicked: {
                            playerPage.playPrevious()
                            playerPage.resetAutoHide()
                        }
                    }

                    // -10s
                    CutieButton {
                        text: "-10"
                        implicitWidth: 42
                        implicitHeight: 38
                        color: Qt.rgba(1, 1, 1, 0.12)
                        onClicked: {
                            playerPage.seekRelative(-10000)
                            playerPage.showCenterHud("« 10s", VideoLibrary.formatDuration(mediaPlayer.position))
                            playerPage.resetAutoHide()
                        }
                    }

                    // Primary Play / Pause Button
                    CutieButton {
                        text: playerPage.isPlaying ? "❚❚" : "▶"
                        font.pixelSize: 18
                        implicitWidth: 54
                        implicitHeight: 44
                        color: "#0ea5e9"
                        onClicked: playerPage.togglePlayPause()
                    }

                    // +10s
                    CutieButton {
                        text: "+10"
                        implicitWidth: 42
                        implicitHeight: 38
                        color: Qt.rgba(1, 1, 1, 0.12)
                        onClicked: {
                            playerPage.seekRelative(10000)
                            playerPage.showCenterHud("10s »", VideoLibrary.formatDuration(mediaPlayer.position))
                            playerPage.resetAutoHide()
                        }
                    }

                    // Next Video
                    CutieButton {
                        text: "⏭"
                        implicitWidth: 38
                        implicitHeight: 38
                        enabled: playerPage.hasNext
                        opacity: enabled ? 1.0 : 0.4
                        color: Qt.rgba(1, 1, 1, 0.12)
                        onClicked: {
                            playerPage.playNext()
                            playerPage.resetAutoHide()
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Aspect Ratio Cycle (Fit / Crop / Stretch / 100%)
                    CutieButton {
                        text: playerPage.aspectModeNames[playerPage.aspectMode]
                        implicitHeight: 38
                        color: Qt.rgba(1, 1, 1, 0.14)
                        onClicked: playerPage.cycleAspectMode()
                    }

                    // Fullscreen Toggle
                    CutieButton {
                        text: (mainWindow && mainWindow.visibility === Window.FullScreen) ? "⤡" : "⛶"
                        implicitWidth: 38
                        implicitHeight: 38
                        color: Qt.rgba(1, 1, 1, 0.14)
                        onClicked: {
                            playerPage.toggleFullscreen()
                            playerPage.resetAutoHide()
                        }
                    }
                }
            }
        }
    }

    // ── External Subtitle File Picker ────────────────────────────────────────
    FileDialog {
        id: subtitlePicker
        title: qsTr("Open Subtitle File")
        nameFilters: [
            qsTr("Subtitles (*.srt *.vtt *.ass *.ssa)"),
            qsTr("All Files (*)")
        ]
        onAccepted: {
            if (SubtitleManager.loadSubtitleFile(selectedFile)) {
                mediaPlayer.activeSubtitleTrack = -1
                SubtitleManager.updatePosition(mediaPlayer.position)
                playerPage.showToast(qsTr("Loaded %1").arg(SubtitleManager.loadedFileName))
            } else {
                playerPage.showToast(qsTr("Could not parse subtitle file"))
            }
        }
    }

    // ── Playback Speed Sheet ─────────────────────────────────────────────────
    Popup {
        id: speedSheet
        anchors.centerIn: Overlay.overlay
        width: Math.min(playerPage.width - 32, 360)
        modal: true
        focus: true
        padding: 18
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: playerPage.resetAutoHide()

        background: Rectangle {
            radius: 18
            color: Atmosphere.primaryColor
            border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                CutieLabel {
                    text: qsTr("Playback Speed")
                    font.pixelSize: 18
                    font.bold: true
                    Layout.fillWidth: true
                }
                CutieLabel {
                    text: playerPage.basePlaybackRate.toFixed(2) + "x"
                    font.pixelSize: 16
                    font.bold: true
                    color: "#38bdf8"
                }
            }

            // Fine +/- 0.05x controls (classic MX Player)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CutieButton {
                    Layout.fillWidth: true
                    text: "-0.05x"
                    color: Atmosphere.secondaryColor
                    onClicked: {
                        playerPage.basePlaybackRate = Math.max(0.25, Math.round((playerPage.basePlaybackRate - 0.05) * 100) / 100)
                        mediaPlayer.playbackRate = playerPage.basePlaybackRate
                    }
                }

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Normal")
                    color: Atmosphere.secondaryColor
                    onClicked: {
                        playerPage.basePlaybackRate = 1.0
                        mediaPlayer.playbackRate = 1.0
                    }
                }

                CutieButton {
                    Layout.fillWidth: true
                    text: "+0.05x"
                    color: Atmosphere.secondaryColor
                    onClicked: {
                        playerPage.basePlaybackRate = Math.min(3.0, Math.round((playerPage.basePlaybackRate + 0.05) * 100) / 100)
                        mediaPlayer.playbackRate = playerPage.basePlaybackRate
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 8
                rowSpacing: 8

                Repeater {
                    model: [ 0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0 ]

                    CutieButton {
                        Layout.fillWidth: true
                        text: modelData + "x"
                        color: Math.abs(playerPage.basePlaybackRate - modelData) < 0.01
                            ? "#0ea5e9"
                            : Atmosphere.secondaryColor
                        onClicked: {
                            playerPage.basePlaybackRate = modelData
                            mediaPlayer.playbackRate = modelData
                            speedSheet.close()
                        }
                    }
                }
            }
        }
    }

    // ── Audio Track & Volume Sheet ───────────────────────────────────────────
    Popup {
        id: audioSheet
        anchors.centerIn: Overlay.overlay
        width: Math.min(playerPage.width - 32, 380)
        modal: true
        focus: true
        padding: 18
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: playerPage.resetAutoHide()

        background: Rectangle {
            radius: 18
            color: Atmosphere.primaryColor
            border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 12

            CutieLabel {
                text: qsTr("Audio & Tracks")
                font.pixelSize: 18
                font.bold: true
            }

            RowLayout {
                Layout.fillWidth: true
                CutieLabel {
                    text: qsTr("Audio Output")
                    Layout.fillWidth: true
                }
                CutieToggle {
                    checked: !playerPage.isMuted
                    onToggled: playerPage.isMuted = !checked
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CutieLabel {
                    text: Math.round(playerPage.volumeLevel * 100) + "%"
                    Layout.preferredWidth: 42
                }

                CutieSlider {
                    Layout.fillWidth: true
                    from: 0.0
                    to: 1.0
                    value: playerPage.volumeLevel
                    onMoved: {
                        playerPage.isMuted = false
                        playerPage.volumeLevel = value
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Atmosphere.textColor
                opacity: 0.14
            }

            CutieLabel {
                text: qsTr("Audio Tracks (%1)").arg(mediaPlayer.audioTracks ? mediaPlayer.audioTracks.length : 0)
                font.pixelSize: 13
                font.bold: true
                opacity: 0.8
            }

            CutieLabel {
                visible: !mediaPlayer.audioTracks || mediaPlayer.audioTracks.length === 0
                text: qsTr("Default audio track")
                font.pixelSize: 12
                opacity: 0.65
            }

            Repeater {
                model: mediaPlayer.audioTracks ? mediaPlayer.audioTracks.length : 0

                CutieButton {
                    Layout.fillWidth: true
                    text: {
                        var md = mediaPlayer.audioTracks[index]
                        var title = md ? md.stringValue(MediaMetaData.Title) : ""
                        var lang = md ? md.stringValue(MediaMetaData.Language) : ""
                        var label = qsTr("Track %1").arg(index + 1)
                        if (title) label += " • " + title
                        if (lang) label += " (" + lang + ")"
                        return (mediaPlayer.activeAudioTrack === index ? "✓ " : "") + label
                    }
                    color: mediaPlayer.activeAudioTrack === index ? "#0ea5e9" : Atmosphere.secondaryColor
                    onClicked: {
                        mediaPlayer.activeAudioTrack = index
                        audioSheet.close()
                    }
                }
            }
        }
    }

    // ── Subtitles (CC) Sheet ─────────────────────────────────────────────────
    Popup {
        id: subtitleSheet
        anchors.centerIn: Overlay.overlay
        width: Math.min(playerPage.width - 32, 400)
        modal: true
        focus: true
        padding: 18
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: playerPage.resetAutoHide()

        background: Rectangle {
            radius: 18
            color: Atmosphere.primaryColor
            border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                CutieLabel {
                    text: qsTr("Subtitles")
                    font.pixelSize: 18
                    font.bold: true
                    Layout.fillWidth: true
                }
                CutieToggle {
                    checked: SubtitleManager.enabled
                    onToggled: SubtitleManager.enabled = checked
                }
            }

            CutieLabel {
                visible: SubtitleManager.hasExternalSubtitles
                text: qsTr("Active: %1").arg(SubtitleManager.loadedFileName)
                font.pixelSize: 12
                color: "#38bdf8"
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Open .srt / .vtt / .ass")
                    onClicked: subtitlePicker.open()
                }

                CutieButton {
                    visible: SubtitleManager.hasExternalSubtitles
                    text: qsTr("Clear")
                    color: Atmosphere.secondaryColor
                    onClicked: SubtitleManager.clear()
                }
            }

            // Auto-detected sidecar files
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: SubtitleManager.availableSidecars.length > 0

                CutieLabel {
                    text: qsTr("Detected Subtitle Files")
                    font.pixelSize: 12
                    font.bold: true
                    opacity: 0.75
                }

                Repeater {
                    model: SubtitleManager.availableSidecars

                    CutieButton {
                        Layout.fillWidth: true
                        text: (SubtitleManager.loadedFilePath === modelData.filePath ? "✓ " : "") + modelData.fileName
                        color: SubtitleManager.loadedFilePath === modelData.filePath
                            ? "#0ea5e9"
                            : Atmosphere.secondaryColor
                        onClicked: {
                            SubtitleManager.loadSubtitleFile(modelData.fileUrl)
                            mediaPlayer.activeSubtitleTrack = -1
                            SubtitleManager.updatePosition(mediaPlayer.position)
                        }
                    }
                }
            }

            // Embedded subtitle tracks
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: mediaPlayer.subtitleTracks && mediaPlayer.subtitleTracks.length > 0

                CutieLabel {
                    text: qsTr("Embedded Tracks")
                    font.pixelSize: 12
                    font.bold: true
                    opacity: 0.75
                }

                Repeater {
                    model: mediaPlayer.subtitleTracks ? mediaPlayer.subtitleTracks.length : 0

                    CutieButton {
                        Layout.fillWidth: true
                        text: {
                            var md = mediaPlayer.subtitleTracks[index]
                            var lang = md ? md.stringValue(MediaMetaData.Language) : ""
                            var title = md ? md.stringValue(MediaMetaData.Title) : ""
                            var label = qsTr("Embedded %1").arg(index + 1)
                            if (title) label += " • " + title
                            if (lang) label += " (" + lang + ")"
                            return (mediaPlayer.activeSubtitleTrack === index ? "✓ " : "") + label
                        }
                        color: mediaPlayer.activeSubtitleTrack === index ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: {
                            SubtitleManager.clear()
                            mediaPlayer.activeSubtitleTrack = index
                        }
                    }
                }
            }

            // Subtitle Sync Delay (MX Player signature feature)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: SubtitleManager.hasExternalSubtitles

                RowLayout {
                    Layout.fillWidth: true
                    CutieLabel {
                        text: qsTr("Sync Offset")
                        font.pixelSize: 12
                        font.bold: true
                        Layout.fillWidth: true
                    }
                    CutieLabel {
                        text: (SubtitleManager.delayMs >= 0 ? "+" : "")
                              + (SubtitleManager.delayMs / 1000.0).toFixed(1) + "s"
                        font.pixelSize: 12
                        font.bold: true
                        color: "#38bdf8"
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    CutieButton {
                        Layout.fillWidth: true
                        text: "-0.5s"
                        color: Atmosphere.secondaryColor
                        onClicked: SubtitleManager.adjustDelay(-500)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "-0.1s"
                        color: Atmosphere.secondaryColor
                        onClicked: SubtitleManager.adjustDelay(-100)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "0s"
                        color: Atmosphere.secondaryColor
                        onClicked: SubtitleManager.delayMs = 0
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "+0.1s"
                        color: Atmosphere.secondaryColor
                        onClicked: SubtitleManager.adjustDelay(100)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "+0.5s"
                        color: Atmosphere.secondaryColor
                        onClicked: SubtitleManager.adjustDelay(500)
                    }
                }
            }

            // Subtitle Font Size
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CutieLabel {
                    text: qsTr("Size")
                    font.pixelSize: 12
                    font.bold: true
                }

                CutieSlider {
                    Layout.fillWidth: true
                    from: 0.7
                    to: 2.0
                    value: SubtitleManager.fontScale
                    onMoved: SubtitleManager.fontScale = value
                }

                CutieLabel {
                    text: Math.round(SubtitleManager.fontScale * 100) + "%"
                    font.pixelSize: 12
                    Layout.preferredWidth: 40
                }
            }
        }
    }

    // ── More Options Sheet (Loop, A-B Repeat, Rotation, Sleep Timer, Info) ───
    Popup {
        id: moreSheet
        anchors.centerIn: Overlay.overlay
        width: Math.min(playerPage.width - 32, 400)
        modal: true
        focus: true
        padding: 18
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: playerPage.resetAutoHide()

        background: Rectangle {
            radius: 18
            color: Atmosphere.primaryColor
            border.color: Qt.rgba(Atmosphere.textColor.r, Atmosphere.textColor.g, Atmosphere.textColor.b, 0.2)
            border.width: 1
        }

        contentItem: ColumnLayout {
            spacing: 12

            CutieLabel {
                text: qsTr("Player Tools")
                font.pixelSize: 18
                font.bold: true
            }

            // Loop & Rotation Row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Loop: %1").arg(playerPage.loopModeNames[playerPage.loopMode])
                    color: playerPage.loopMode > 0 ? "#0ea5e9" : Atmosphere.secondaryColor
                    onClicked: {
                        playerPage.loopMode = (playerPage.loopMode + 1) % 3
                    }
                }

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Rotate %1°").arg(playerPage.videoRotation)
                    color: Atmosphere.secondaryColor
                    onClicked: playerPage.cycleRotation()
                }
            }

            // A-B Repeat Controls
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                CutieLabel {
                    text: qsTr("A–B Repeat")
                    font.pixelSize: 12
                    font.bold: true
                    opacity: 0.78
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    CutieButton {
                        Layout.fillWidth: true
                        text: playerPage.abRepeatA >= 0
                            ? "A: " + VideoLibrary.formatDuration(playerPage.abRepeatA)
                            : qsTr("Set A")
                        color: playerPage.abRepeatA >= 0 ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: {
                            playerPage.abRepeatA = mediaPlayer.position
                            if (playerPage.abRepeatB <= playerPage.abRepeatA)
                                playerPage.abRepeatB = -1
                        }
                    }

                    CutieButton {
                        Layout.fillWidth: true
                        text: playerPage.abRepeatB >= 0
                            ? "B: " + VideoLibrary.formatDuration(playerPage.abRepeatB)
                            : qsTr("Set B")
                        enabled: playerPage.abRepeatA >= 0
                        color: playerPage.abRepeatB >= 0 ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: {
                            if (mediaPlayer.position > playerPage.abRepeatA + 500) {
                                playerPage.abRepeatB = mediaPlayer.position
                                mediaPlayer.position = playerPage.abRepeatA
                            } else {
                                playerPage.showToast(qsTr("Point B must be after Point A"))
                            }
                        }
                    }

                    CutieButton {
                        text: qsTr("Clear")
                        color: Atmosphere.secondaryColor
                        onClicked: {
                            playerPage.abRepeatA = -1
                            playerPage.abRepeatB = -1
                        }
                    }
                }
            }

            // Sleep Timer
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                CutieLabel {
                    text: qsTr("Sleep Timer")
                    font.pixelSize: 12
                    font.bold: true
                    opacity: 0.78
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    CutieButton {
                        Layout.fillWidth: true
                        text: qsTr("Off")
                        color: (playerPage.sleepMinutesRemaining === 0 && !playerPage.sleepAfterCurrent)
                            ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: playerPage.setSleepTimer(0, false)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "15m"
                        color: playerPage.sleepMinutesRemaining === 15 ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: playerPage.setSleepTimer(15, false)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "30m"
                        color: playerPage.sleepMinutesRemaining === 30 ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: playerPage.setSleepTimer(30, false)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: "60m"
                        color: playerPage.sleepMinutesRemaining === 60 ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: playerPage.setSleepTimer(60, false)
                    }
                    CutieButton {
                        Layout.fillWidth: true
                        text: qsTr("End")
                        color: playerPage.sleepAfterCurrent ? "#0ea5e9" : Atmosphere.secondaryColor
                        onClicked: playerPage.setSleepTimer(0, true)
                    }
                }
            }

            // Reset Zoom & Video Info
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Reset Zoom")
                    color: Atmosphere.secondaryColor
                    onClicked: {
                        playerPage.videoZoom = 1.0
                        playerPage.videoPanX = 0.0
                        playerPage.videoPanY = 0.0
                        playerPage.aspectMode = 0
                        moreSheet.close()
                    }
                }

                CutieButton {
                    Layout.fillWidth: true
                    text: qsTr("Properties")
                    onClicked: {
                        moreSheet.close()
                        var info = VideoLibrary.videoInfoForUrl(playerPage.currentUrl)
                        if (playerPage.currentResolution !== "")
                            info.resolution = playerPage.currentResolution
                        if (mediaPlayer.duration > 0)
                            info.durationText = VideoLibrary.formatDuration(mediaPlayer.duration)
                        playerInfoSheet.info = info
                        playerInfoSheet.open()
                    }
                }
            }
        }
    }

    MediaInfoSheet {
        id: playerInfoSheet
        onCopiedPath: playerPage.showToast(qsTr("Path copied to clipboard"))
    }
}
