#pragma once

#include <QAudioOutput>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QHash>
#include <QImage>
#include <QMediaPlayer>
#include <QMutex>
#include <QObject>
#include <QQuickImageProvider>
#include <QQueue>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>
#include <QVideoFrame>
#include <QVideoSink>

struct VideoEntry {
	QString key;
	QString filePath;
	QUrl fileUrl;
	QString fileName;
	QString title;
	QString extension;
	QString folderPath;
	QString folderName;
	QDateTime lastModified;
	qint64 fileSize = 0;
	qint64 durationMs = 0;
	QString resolution;
	qint64 savedPositionMs = 0;
	bool played = false;
	qint64 lastPlayedEpochMs = 0;
	bool hasThumb = false;
	int thumbRevision = 0;
};

struct HistoryRecord {
	QString sourceKey;
	QString sourceUrl;
	QString title;
	QString filePath;
	qint64 positionMs = 0;
	qint64 durationMs = 0;
	QString resolution;
	bool played = false;
	qint64 lastPlayedEpochMs = 0;
};

class VideoLibrary;

class VideoThumbProvider : public QQuickImageProvider {
public:
	explicit VideoThumbProvider(VideoLibrary *library);
	QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
	VideoLibrary *m_library = nullptr;
};

class VideoLibrary : public QObject {
	Q_OBJECT

	Q_PROPERTY(QVariantList folders READ folders NOTIFY libraryChanged)
	Q_PROPERTY(QVariantList videos READ videos NOTIFY libraryChanged)
	Q_PROPERTY(QVariantList recentVideos READ recentVideos NOTIFY historyChanged)
	Q_PROPERTY(QVariantMap lastPlayed READ lastPlayed NOTIFY historyChanged)
	Q_PROPERTY(bool hasLastPlayed READ hasLastPlayed NOTIFY historyChanged)
	Q_PROPERTY(QStringList recentStreams READ recentStreams NOTIFY recentStreamsChanged)
	Q_PROPERTY(QStringList customFolders READ customFolders NOTIFY customFoldersChanged)
	Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
	Q_PROPERTY(QString sortMode READ sortMode WRITE setSortMode NOTIFY sortModeChanged)
	Q_PROPERTY(bool sortAscending READ sortAscending WRITE setSortAscending NOTIFY sortModeChanged)
	Q_PROPERTY(int totalCount READ totalCount NOTIFY libraryChanged)
	Q_PROPERTY(int newCount READ newCount NOTIFY libraryChanged)
	Q_PROPERTY(bool playbackActive READ playbackActive WRITE setPlaybackActive NOTIFY playbackActiveChanged)
	Q_PROPERTY(QString initialSource READ initialSource NOTIFY initialSourceChanged)
	Q_PROPERTY(qreal brightness READ brightness WRITE setBrightness NOTIFY brightnessChanged)

public:
	explicit VideoLibrary(QObject *parent = nullptr);
	~VideoLibrary() override;

	QVariantList folders() const { return m_foldersCache; }
	QVariantList videos() const { return m_videosCache; }
	QVariantList recentVideos() const;
	QVariantMap lastPlayed() const;
	bool hasLastPlayed() const;
	QStringList recentStreams() const { return m_recentStreams; }
	QStringList customFolders() const { return m_customFolders; }

	QString searchQuery() const { return m_searchQuery; }
	void setSearchQuery(const QString &query);

	QString sortMode() const { return m_sortMode; }
	void setSortMode(const QString &mode);

	bool sortAscending() const { return m_sortAscending; }
	void setSortAscending(bool ascending);

	int totalCount() const { return m_entries.size(); }
	int newCount() const;

	bool playbackActive() const { return m_playbackActive; }
	void setPlaybackActive(bool active);

	QString initialSource() const { return m_initialSource; }
	void setInitialSourceFromArg(const QString &arg);

	qreal brightness() const { return m_brightness; }
	void setBrightness(qreal value);

	QImage loadCachedThumbnail(const QString &key) const;

	Q_INVOKABLE void refresh();
	Q_INVOKABLE QVariantList videosInFolder(const QString &folderPath) const;
	Q_INVOKABLE QVariantMap videoInfoForUrl(const QUrl &sourceUrl) const;
	Q_INVOKABLE QVariantList playlistForSource(const QUrl &sourceUrl, bool sameFolderOnly = true) const;

	Q_INVOKABLE void saveProgress(const QUrl &sourceUrl, qint64 positionMs, qint64 durationMs,
				      const QString &resolution = QString());
	Q_INVOKABLE qint64 savedPosition(const QUrl &sourceUrl) const;
	Q_INVOKABLE void markPlayed(const QUrl &sourceUrl, const QString &customTitle = QString());
	Q_INVOKABLE void resetProgress(const QUrl &sourceUrl);
	Q_INVOKABLE void clearHistory();

	Q_INVOKABLE void recordStreamUrl(const QString &url);
	Q_INVOKABLE void removeStreamUrl(const QString &url);

	Q_INVOKABLE void addCustomFolder(const QUrl &folderUrl);
	Q_INVOKABLE void removeCustomFolder(const QString &folderPath);

	Q_INVOKABLE bool deleteVideo(const QString &filePath);
	Q_INVOKABLE QString takeSnapshot(QObject *videoSinkObj, const QString &videoTitle);
	Q_INVOKABLE void copyText(const QString &text) const;

	Q_INVOKABLE QString formatDuration(qint64 ms) const;
	Q_INVOKABLE QString formatSize(qint64 bytes) const;
	Q_INVOKABLE void clearInitialSource();

signals:
	void libraryChanged();
	void historyChanged();
	void recentStreamsChanged();
	void customFoldersChanged();
	void searchQueryChanged();
	void sortModeChanged();
	void playbackActiveChanged();
	void initialSourceChanged();
	void brightnessChanged();

private slots:
	void processNextThumbnail();
	void onProbeMediaStatusChanged(QMediaPlayer::MediaStatus status);
	void onProbeVideoFrameChanged(const QVideoFrame &frame);
	void onProbeTimeout();

private:
	void loadSettings();
	void saveHistorySettings() const;
	void rebuildCaches();
	void scanDirectory(const QString &rootPath, QVector<VideoEntry> &outEntries, QSet<QString> &seenPaths);
	QVariantMap entryToMap(const VideoEntry &entry) const;
	bool matchesSearch(const VideoEntry &entry) const;
	void sortEntries(QVector<const VideoEntry *> &list) const;

	static QString keyForSource(const QUrl &url);
	static QString keyForFilePath(const QString &filePath);
	QString thumbFilePathForKey(const QString &key) const;
	static QString xdgThumbnailForUrl(const QUrl &fileUrl);
	void enqueueMissingThumbnails();
	void stopProbe();
	void detectBacklightSysfs();
	void applyBacklightSysfs(qreal normalized);

	QVector<VideoEntry> m_entries;
	QVariantList m_foldersCache;
	QVariantList m_videosCache;

	QHash<QString, HistoryRecord> m_history;
	QStringList m_recentStreams;
	QStringList m_customFolders;

	QString m_searchQuery;
	QString m_sortMode = QStringLiteral("date");
	bool m_sortAscending = false;
	bool m_playbackActive = false;
	QString m_initialSource;
	qreal m_brightness = 1.0;

	QString m_thumbCacheDir;
	mutable QMutex m_thumbMutex;
	QHash<QString, QString> m_keyToThumbPath;

	QFileSystemWatcher m_watcher;
	QTimer m_refreshTimer;

	// Idle-only single-file thumbnail & duration prober
	QQueue<QString> m_probeQueue;
	QSet<QString> m_probedThisSession;
	QString m_currentProbePath;
	QString m_currentProbeKey;
	bool m_probeSeeked = false;
	QMediaPlayer *m_probePlayer = nullptr;
	QAudioOutput *m_probeAudio = nullptr;
	QVideoSink *m_probeSink = nullptr;
	QTimer m_probeWatchdog;
	QTimer m_probeScheduleTimer;

	// Optional Linux sysfs backlight path (used only when writable without root)
	QString m_backlightBrightnessPath;
	int m_backlightMax = 0;
};
