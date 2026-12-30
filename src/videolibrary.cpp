#include "videolibrary.h"

#include <QClipboard>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMutexLocker>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <algorithm>

VideoThumbProvider::VideoThumbProvider(VideoLibrary *library)
	: QQuickImageProvider(QQuickImageProvider::Image)
	, m_library(library)
{
}

QImage VideoThumbProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
	const int qIdx = id.indexOf(QLatin1Char('?'));
	const QString cleanKey = (qIdx >= 0) ? id.left(qIdx) : id;

	QImage img;
	if (m_library && !cleanKey.isEmpty())
		img = m_library->loadCachedThumbnail(cleanKey);

	if (img.isNull()) {
		img = QImage(16, 9, QImage::Format_ARGB32_Premultiplied);
		img.fill(Qt::transparent);
	}

	if (size)
		*size = img.size();

	if (requestedSize.width() > 0 && requestedSize.height() > 0 && !img.isNull()) {
		return img.scaled(requestedSize, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
	}
	return img;
}

VideoLibrary::VideoLibrary(QObject *parent)
	: QObject(parent)
{
	const QString baseCache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
	m_thumbCacheDir = baseCache + QStringLiteral("/thumbs");
	QDir().mkpath(m_thumbCacheDir);

	loadSettings();
	detectBacklightSysfs();

	m_refreshTimer.setSingleShot(true);
	m_refreshTimer.setInterval(300);
	connect(&m_refreshTimer, &QTimer::timeout, this, &VideoLibrary::refresh);
	connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this]() {
		m_refreshTimer.start();
	});

	m_probeWatchdog.setSingleShot(true);
	m_probeWatchdog.setInterval(3500);
	connect(&m_probeWatchdog, &QTimer::timeout, this, &VideoLibrary::onProbeTimeout);

	m_probeScheduleTimer.setSingleShot(true);
	m_probeScheduleTimer.setInterval(120);
	connect(&m_probeScheduleTimer, &QTimer::timeout, this, &VideoLibrary::processNextThumbnail);

	refresh();
}

VideoLibrary::~VideoLibrary()
{
	stopProbe();
	saveHistorySettings();
}

void VideoLibrary::loadSettings()
{
	QSettings settings(QStringLiteral("Cutie"), QStringLiteral("cutie-video"));

	m_sortMode = settings.value(QStringLiteral("ui/sortMode"), QStringLiteral("date")).toString();
	m_sortAscending = settings.value(QStringLiteral("ui/sortAscending"), false).toBool();
	m_brightness = qBound<qreal>(0.1, settings.value(QStringLiteral("player/brightness"), 1.0).toReal(), 1.0);
	m_recentStreams = settings.value(QStringLiteral("network/recentStreams")).toStringList();
	m_customFolders = settings.value(QStringLiteral("library/customFolders")).toStringList();

	const int count = settings.beginReadArray(QStringLiteral("history"));
	for (int i = 0; i < count; ++i) {
		settings.setArrayIndex(i);
		HistoryRecord rec;
		rec.sourceKey = settings.value(QStringLiteral("key")).toString();
		rec.sourceUrl = settings.value(QStringLiteral("url")).toString();
		rec.title = settings.value(QStringLiteral("title")).toString();
		rec.filePath = settings.value(QStringLiteral("filePath")).toString();
		rec.positionMs = settings.value(QStringLiteral("positionMs"), 0).toLongLong();
		rec.durationMs = settings.value(QStringLiteral("durationMs"), 0).toLongLong();
		rec.resolution = settings.value(QStringLiteral("resolution")).toString();
		rec.played = settings.value(QStringLiteral("played"), false).toBool();
		rec.lastPlayedEpochMs = settings.value(QStringLiteral("lastPlayedEpochMs"), 0).toLongLong();
		if (!rec.sourceKey.isEmpty())
			m_history.insert(rec.sourceKey, rec);
	}
	settings.endArray();
}

void VideoLibrary::saveHistorySettings() const
{
	QSettings settings(QStringLiteral("Cutie"), QStringLiteral("cutie-video"));
	settings.setValue(QStringLiteral("ui/sortMode"), m_sortMode);
	settings.setValue(QStringLiteral("ui/sortAscending"), m_sortAscending);
	settings.setValue(QStringLiteral("player/brightness"), m_brightness);
	settings.setValue(QStringLiteral("network/recentStreams"), m_recentStreams);
	settings.setValue(QStringLiteral("library/customFolders"), m_customFolders);

	settings.beginWriteArray(QStringLiteral("history"), m_history.size());
	int idx = 0;
	for (auto it = m_history.constBegin(); it != m_history.constEnd(); ++it, ++idx) {
		settings.setArrayIndex(idx);
		settings.setValue(QStringLiteral("key"), it.value().sourceKey);
		settings.setValue(QStringLiteral("url"), it.value().sourceUrl);
		settings.setValue(QStringLiteral("title"), it.value().title);
		settings.setValue(QStringLiteral("filePath"), it.value().filePath);
		settings.setValue(QStringLiteral("positionMs"), it.value().positionMs);
		settings.setValue(QStringLiteral("durationMs"), it.value().durationMs);
		settings.setValue(QStringLiteral("resolution"), it.value().resolution);
		settings.setValue(QStringLiteral("played"), it.value().played);
		settings.setValue(QStringLiteral("lastPlayedEpochMs"), it.value().lastPlayedEpochMs);
	}
	settings.endArray();
}

QString VideoLibrary::keyForFilePath(const QString &filePath)
{
	const QFileInfo fi(filePath);
	const QString canonical = fi.canonicalFilePath();
	const QString normalized = canonical.isEmpty() ? fi.absoluteFilePath() : canonical;
	const QByteArray digest = QCryptographicHash::hash(normalized.toUtf8(), QCryptographicHash::Sha1).toHex();
	return QString::fromLatin1(digest);
}

QString VideoLibrary::keyForSource(const QUrl &url)
{
	if (url.isLocalFile())
		return keyForFilePath(url.toLocalFile());
	const QByteArray digest = QCryptographicHash::hash(url.toString().toUtf8(), QCryptographicHash::Sha1).toHex();
	return QString::fromLatin1(digest);
}

QString VideoLibrary::thumbFilePathForKey(const QString &key) const
{
	return m_thumbCacheDir + QLatin1Char('/') + key + QStringLiteral(".jpg");
}

QString VideoLibrary::xdgThumbnailForUrl(const QUrl &fileUrl)
{
	const QByteArray uriBytes = fileUrl.toString(QUrl::FullyEncoded).toUtf8();
	const QString md5Hex = QString::fromLatin1(
		QCryptographicHash::hash(uriBytes, QCryptographicHash::Md5).toHex());
	const QString genericCache = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation);
	if (genericCache.isEmpty())
		return {};

	const QString largeThumb = genericCache + QStringLiteral("/thumbnails/large/") + md5Hex + QStringLiteral(".png");
	if (QFileInfo::exists(largeThumb))
		return largeThumb;

	const QString normalThumb = genericCache + QStringLiteral("/thumbnails/normal/") + md5Hex + QStringLiteral(".png");
	if (QFileInfo::exists(normalThumb))
		return normalThumb;

	return {};
}

QImage VideoLibrary::loadCachedThumbnail(const QString &key) const
{
	QString path;
	{
		QMutexLocker locker(&m_thumbMutex);
		path = m_keyToThumbPath.value(key);
	}
	if (path.isEmpty())
		path = thumbFilePathForKey(key);

	if (QFileInfo::exists(path))
		return QImage(path);
	return {};
}

void VideoLibrary::refresh()
{
	QVector<VideoEntry> scanned;
	QSet<QString> seenPaths;

	QStringList roots;
	const QString moviesDir = QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
	const QString downloadsDir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
	const QString homeDir = QStandardPaths::writableLocation(QStandardPaths::HomeLocation);

	if (!moviesDir.isEmpty())
		roots.append(moviesDir);
	if (!downloadsDir.isEmpty() && !roots.contains(downloadsDir))
		roots.append(downloadsDir);
	if (!homeDir.isEmpty()) {
		const QString dcim = homeDir + QStringLiteral("/DCIM");
		const QString camera = homeDir + QStringLiteral("/Camera");
		if (QDir(dcim).exists() && !roots.contains(dcim))
			roots.append(dcim);
		if (QDir(camera).exists() && !roots.contains(camera))
			roots.append(camera);
	}
	for (const QString &custom : m_customFolders) {
		if (!custom.isEmpty() && QDir(custom).exists() && !roots.contains(custom))
			roots.append(custom);
	}

	const QStringList watched = m_watcher.directories();
	if (!watched.isEmpty())
		m_watcher.removePaths(watched);

	for (const QString &root : roots) {
		if (QDir(root).exists()) {
			m_watcher.addPath(root);
			scanDirectory(root, scanned, seenPaths);
		}
	}

	{
		QMutexLocker locker(&m_thumbMutex);
		m_keyToThumbPath.clear();
		for (const VideoEntry &e : scanned) {
			if (e.hasThumb) {
				const QString localThumb = thumbFilePathForKey(e.key);
				if (QFileInfo::exists(localThumb))
					m_keyToThumbPath.insert(e.key, localThumb);
				else
					m_keyToThumbPath.insert(e.key, xdgThumbnailForUrl(e.fileUrl));
			}
		}
	}

	m_entries = std::move(scanned);
	rebuildCaches();
	enqueueMissingThumbnails();
}

void VideoLibrary::scanDirectory(const QString &rootPath, QVector<VideoEntry> &outEntries, QSet<QString> &seenPaths)
{
	static const QSet<QString> videoExts = {
		QStringLiteral("mp4"),  QStringLiteral("mkv"),  QStringLiteral("webm"),
		QStringLiteral("avi"),  QStringLiteral("mov"),  QStringLiteral("m4v"),
		QStringLiteral("3gp"),  QStringLiteral("flv"),  QStringLiteral("ts"),
		QStringLiteral("mts"),  QStringLiteral("m2ts"), QStringLiteral("mpg"),
		QStringLiteral("mpeg"), QStringLiteral("ogv"),  QStringLiteral("wmv")
	};

	QDirIterator it(rootPath, QDir::Files | QDir::Readable | QDir::NoDotAndDotDot,
			QDirIterator::Subdirectories);

	while (it.hasNext()) {
		it.next();
		const QFileInfo fi = it.fileInfo();
		const QString ext = fi.suffix().toLower();
		if (!videoExts.contains(ext))
			continue;

		const QString absPath = fi.absoluteFilePath();
		const QString relPath = QDir(rootPath).relativeFilePath(absPath);
		const QStringList parts = relPath.split(QLatin1Char('/'), Qt::SkipEmptyParts);
		bool hidden = false;
		for (const QString &part : parts) {
			if (part.startsWith(QLatin1Char('.'))) {
				hidden = true;
				break;
			}
		}
		if (hidden)
			continue;

		const QString canonical = fi.canonicalFilePath();
		const QString dedupKey = canonical.isEmpty() ? absPath : canonical;
		if (seenPaths.contains(dedupKey))
			continue;
		seenPaths.insert(dedupKey);

		VideoEntry entry;
		entry.key = keyForFilePath(absPath);
		entry.filePath = absPath;
		entry.fileUrl = QUrl::fromLocalFile(absPath);
		entry.fileName = fi.fileName();
		entry.title = fi.completeBaseName().isEmpty() ? fi.fileName() : fi.completeBaseName();
		entry.extension = ext.toUpper();
		entry.folderPath = fi.absolutePath();
		const QString dirName = QFileInfo(entry.folderPath).fileName();
		entry.folderName = dirName.isEmpty() ? entry.folderPath : dirName;
		entry.lastModified = fi.lastModified();
		entry.fileSize = fi.size();

		if (m_history.contains(entry.key)) {
			const HistoryRecord &rec = m_history.value(entry.key);
			entry.durationMs = rec.durationMs;
			entry.resolution = rec.resolution;
			entry.savedPositionMs = rec.positionMs;
			entry.played = rec.played;
			entry.lastPlayedEpochMs = rec.lastPlayedEpochMs;
		}

		const QString cachedThumb = thumbFilePathForKey(entry.key);
		if (QFileInfo::exists(cachedThumb) || !xdgThumbnailForUrl(entry.fileUrl).isEmpty()) {
			entry.hasThumb = true;
			entry.thumbRevision = 1;
		}

		outEntries.append(entry);
	}
}

bool VideoLibrary::matchesSearch(const VideoEntry &entry) const
{
	if (m_searchQuery.trimmed().isEmpty())
		return true;
	const QString q = m_searchQuery.trimmed();
	return entry.title.contains(q, Qt::CaseInsensitive)
		|| entry.fileName.contains(q, Qt::CaseInsensitive)
		|| entry.folderName.contains(q, Qt::CaseInsensitive)
		|| entry.extension.contains(q, Qt::CaseInsensitive);
}

void VideoLibrary::sortEntries(QVector<const VideoEntry *> &list) const
{
	const QString mode = m_sortMode;
	const bool asc = m_sortAscending;

	std::sort(list.begin(), list.end(), [mode, asc](const VideoEntry *a, const VideoEntry *b) {
		int cmp = 0;
		if (mode == QLatin1String("name")) {
			cmp = a->title.compare(b->title, Qt::CaseInsensitive);
		} else if (mode == QLatin1String("size")) {
			cmp = (a->fileSize < b->fileSize) ? -1 : ((a->fileSize > b->fileSize) ? 1 : 0);
		} else if (mode == QLatin1String("duration")) {
			cmp = (a->durationMs < b->durationMs) ? -1 : ((a->durationMs > b->durationMs) ? 1 : 0);
		} else {
			cmp = (a->lastModified < b->lastModified) ? -1 : ((a->lastModified > b->lastModified) ? 1 : 0);
		}

		if (cmp == 0)
			cmp = a->fileName.compare(b->fileName, Qt::CaseInsensitive);

		return asc ? (cmp < 0) : (cmp > 0);
	});
}

QVariantMap VideoLibrary::entryToMap(const VideoEntry &entry) const
{
	QVariantMap map;
	map.insert(QStringLiteral("key"), entry.key);
	map.insert(QStringLiteral("filePath"), entry.filePath);
	map.insert(QStringLiteral("fileUrl"), entry.fileUrl.toString());
	map.insert(QStringLiteral("fileName"), entry.fileName);
	map.insert(QStringLiteral("title"), entry.title);
	map.insert(QStringLiteral("extension"), entry.extension);
	map.insert(QStringLiteral("folderPath"), entry.folderPath);
	map.insert(QStringLiteral("folderName"), entry.folderName);
	map.insert(QStringLiteral("lastModified"), entry.lastModified.toString(QStringLiteral("yyyy-MM-dd HH:mm")));
	map.insert(QStringLiteral("fileSize"), formatSize(entry.fileSize));
	map.insert(QStringLiteral("fileSizeBytes"), entry.fileSize);
	map.insert(QStringLiteral("durationMs"), entry.durationMs);
	map.insert(QStringLiteral("durationText"), entry.durationMs > 0 ? formatDuration(entry.durationMs) : QString());
	map.insert(QStringLiteral("resolution"), entry.resolution);
	map.insert(QStringLiteral("savedPositionMs"), entry.savedPositionMs);
	map.insert(QStringLiteral("savedPositionText"),
		   entry.savedPositionMs > 0 ? formatDuration(entry.savedPositionMs) : QString());

	qreal progress = 0.0;
	if (entry.durationMs > 0 && entry.savedPositionMs > 0)
		progress = qBound<qreal>(0.0, static_cast<qreal>(entry.savedPositionMs) / entry.durationMs, 1.0);
	map.insert(QStringLiteral("progress"), progress);
	map.insert(QStringLiteral("isNew"), !entry.played);
	map.insert(QStringLiteral("hasThumb"), entry.hasThumb);
	map.insert(QStringLiteral("thumbUrl"),
		   entry.hasThumb
			   ? QStringLiteral("image://videothumb/%1?r=%2").arg(entry.key).arg(entry.thumbRevision)
			   : QString());
	return map;
}

void VideoLibrary::rebuildCaches()
{
	struct FolderAccum {
		QString folderPath;
		QString folderName;
		int videoCount = 0;
		int newCount = 0;
		qint64 totalBytes = 0;
		QDateTime latestModified;
		QString previewThumbUrl;
	};

	QHash<QString, FolderAccum> folderMap;
	QVector<const VideoEntry *> matchedVideos;
	matchedVideos.reserve(m_entries.size());

	for (const VideoEntry &entry : m_entries) {
		if (!matchesSearch(entry))
			continue;

		matchedVideos.append(&entry);

		FolderAccum &acc = folderMap[entry.folderPath];
		if (acc.folderPath.isEmpty()) {
			acc.folderPath = entry.folderPath;
			acc.folderName = entry.folderName;
			acc.latestModified = entry.lastModified;
		}
		acc.videoCount += 1;
		if (!entry.played)
			acc.newCount += 1;
		acc.totalBytes += entry.fileSize;
		if (entry.lastModified > acc.latestModified)
			acc.latestModified = entry.lastModified;
		if (acc.previewThumbUrl.isEmpty() && entry.hasThumb) {
			acc.previewThumbUrl = QStringLiteral("image://videothumb/%1?r=%2")
						      .arg(entry.key)
						      .arg(entry.thumbRevision);
		}
	}

	sortEntries(matchedVideos);

	QVariantList videosList;
	videosList.reserve(matchedVideos.size());
	for (const VideoEntry *entry : matchedVideos)
		videosList.append(entryToMap(*entry));

	QVector<FolderAccum> foldersVec;
	foldersVec.reserve(folderMap.size());
	for (auto it = folderMap.constBegin(); it != folderMap.constEnd(); ++it)
		foldersVec.append(it.value());

	std::sort(foldersVec.begin(), foldersVec.end(), [](const FolderAccum &a, const FolderAccum &b) {
		return a.folderName.compare(b.folderName, Qt::CaseInsensitive) < 0;
	});

	QVariantList foldersList;
	foldersList.reserve(foldersVec.size());
	for (const FolderAccum &f : foldersVec) {
		QVariantMap fmap;
		fmap.insert(QStringLiteral("folderPath"), f.folderPath);
		fmap.insert(QStringLiteral("folderName"), f.folderName);
		fmap.insert(QStringLiteral("videoCount"), f.videoCount);
		fmap.insert(QStringLiteral("newCount"), f.newCount);
		fmap.insert(QStringLiteral("totalSize"), formatSize(f.totalBytes));
		fmap.insert(QStringLiteral("totalBytes"), f.totalBytes);
		fmap.insert(QStringLiteral("latestModified"),
			    f.latestModified.toString(QStringLiteral("yyyy-MM-dd")));
		fmap.insert(QStringLiteral("previewThumbUrl"), f.previewThumbUrl);
		foldersList.append(fmap);
	}

	m_videosCache = std::move(videosList);
	m_foldersCache = std::move(foldersList);
	emit libraryChanged();
}

QVariantList VideoLibrary::videosInFolder(const QString &folderPath) const
{
	QVector<const VideoEntry *> matched;
	for (const VideoEntry &entry : m_entries) {
		if (entry.folderPath == folderPath && matchesSearch(entry))
			matched.append(&entry);
	}
	sortEntries(matched);

	QVariantList result;
	result.reserve(matched.size());
	for (const VideoEntry *entry : matched)
		result.append(entryToMap(*entry));
	return result;
}

QVariantMap VideoLibrary::videoInfoForUrl(const QUrl &sourceUrl) const
{
	if (sourceUrl.isLocalFile()) {
		const QString localPath = sourceUrl.toLocalFile();
		const QString targetKey = keyForFilePath(localPath);
		for (const VideoEntry &entry : m_entries) {
			if (entry.key == targetKey)
				return entryToMap(entry);
		}

		const QFileInfo fi(localPath);
		VideoEntry temp;
		temp.key = targetKey;
		temp.filePath = fi.absoluteFilePath();
		temp.fileUrl = QUrl::fromLocalFile(temp.filePath);
		temp.fileName = fi.fileName();
		temp.title = fi.completeBaseName().isEmpty() ? fi.fileName() : fi.completeBaseName();
		temp.extension = fi.suffix().toUpper();
		temp.folderPath = fi.absolutePath();
		temp.folderName = QFileInfo(temp.folderPath).fileName();
		temp.lastModified = fi.lastModified();
		temp.fileSize = fi.size();
		if (m_history.contains(targetKey)) {
			const HistoryRecord &rec = m_history.value(targetKey);
			temp.durationMs = rec.durationMs;
			temp.resolution = rec.resolution;
			temp.savedPositionMs = rec.positionMs;
			temp.played = rec.played;
		}
		return entryToMap(temp);
	}

	const QString key = keyForSource(sourceUrl);
	QVariantMap map;
	map.insert(QStringLiteral("key"), key);
	map.insert(QStringLiteral("filePath"), QString());
	map.insert(QStringLiteral("fileUrl"), sourceUrl.toString());
	const QString fileName = sourceUrl.fileName();
	map.insert(QStringLiteral("fileName"), fileName.isEmpty() ? sourceUrl.toString() : fileName);
	map.insert(QStringLiteral("title"), fileName.isEmpty() ? sourceUrl.host() : fileName);
	map.insert(QStringLiteral("extension"), QStringLiteral("STREAM"));
	map.insert(QStringLiteral("folderPath"), QString());
	map.insert(QStringLiteral("folderName"), tr("Network Stream"));
	map.insert(QStringLiteral("lastModified"), QString());
	map.insert(QStringLiteral("fileSize"), tr("Live / Stream"));
	if (m_history.contains(key)) {
		const HistoryRecord &rec = m_history.value(key);
		map.insert(QStringLiteral("durationMs"), rec.durationMs);
		map.insert(QStringLiteral("durationText"),
			   rec.durationMs > 0 ? formatDuration(rec.durationMs) : QString());
		map.insert(QStringLiteral("resolution"), rec.resolution);
		map.insert(QStringLiteral("savedPositionMs"), rec.positionMs);
		map.insert(QStringLiteral("savedPositionText"),
			   rec.positionMs > 0 ? formatDuration(rec.positionMs) : QString());
	}
	return map;
}

QVariantList VideoLibrary::playlistForSource(const QUrl &sourceUrl, bool sameFolderOnly) const
{
	QVariantList playlist;
	if (!sourceUrl.isLocalFile()) {
		QVariantMap single;
		single.insert(QStringLiteral("fileUrl"), sourceUrl.toString());
		single.insert(QStringLiteral("title"),
			      sourceUrl.fileName().isEmpty() ? sourceUrl.toString() : sourceUrl.fileName());
		single.insert(QStringLiteral("filePath"), QString());
		playlist.append(single);
		return playlist;
	}

	const QString localPath = sourceUrl.toLocalFile();
	const QFileInfo fi(localPath);
	const QString targetFolder = fi.absolutePath();

	QVector<const VideoEntry *> items;
	for (const VideoEntry &entry : m_entries) {
		if (!sameFolderOnly || entry.folderPath == targetFolder)
			items.append(&entry);
	}

	if (items.isEmpty()) {
		QVariantMap single;
		single.insert(QStringLiteral("fileUrl"), QUrl::fromLocalFile(fi.absoluteFilePath()).toString());
		single.insert(QStringLiteral("title"),
			      fi.completeBaseName().isEmpty() ? fi.fileName() : fi.completeBaseName());
		single.insert(QStringLiteral("filePath"), fi.absoluteFilePath());
		playlist.append(single);
		return playlist;
	}

	sortEntries(items);
	playlist.reserve(items.size());
	for (const VideoEntry *entry : items) {
		QVariantMap item;
		item.insert(QStringLiteral("fileUrl"), entry->fileUrl.toString());
		item.insert(QStringLiteral("title"), entry->title);
		item.insert(QStringLiteral("filePath"), entry->filePath);
		playlist.append(item);
	}
	return playlist;
}

QVariantList VideoLibrary::recentVideos() const
{
	QVector<HistoryRecord> records;
	records.reserve(m_history.size());
	for (auto it = m_history.constBegin(); it != m_history.constEnd(); ++it) {
		if (it.value().played && it.value().lastPlayedEpochMs > 0) {
			if (!it.value().filePath.isEmpty() && !QFileInfo::exists(it.value().filePath))
				continue;
			records.append(it.value());
		}
	}

	std::sort(records.begin(), records.end(), [](const HistoryRecord &a, const HistoryRecord &b) {
		return a.lastPlayedEpochMs > b.lastPlayedEpochMs;
	});

	QVariantList out;
	const int limit = qMin<int>(records.size(), 30);
	for (int i = 0; i < limit; ++i) {
		const HistoryRecord &rec = records.at(i);
		if (!rec.filePath.isEmpty()) {
			out.append(videoInfoForUrl(QUrl::fromLocalFile(rec.filePath)));
		} else {
			QVariantMap item = videoInfoForUrl(QUrl(rec.sourceUrl));
			if (!rec.title.isEmpty())
				item.insert(QStringLiteral("title"), rec.title);
			qreal progress = 0.0;
			if (rec.durationMs > 0 && rec.positionMs > 0)
				progress = qBound<qreal>(0.0, static_cast<qreal>(rec.positionMs) / rec.durationMs, 1.0);
			item.insert(QStringLiteral("progress"), progress);
			item.insert(QStringLiteral("isNew"), false);
			out.append(item);
		}
	}
	return out;
}

QVariantMap VideoLibrary::lastPlayed() const
{
	const QVariantList recents = recentVideos();
	if (recents.isEmpty())
		return {};
	return recents.first().toMap();
}

bool VideoLibrary::hasLastPlayed() const
{
	return !recentVideos().isEmpty();
}

int VideoLibrary::newCount() const
{
	int count = 0;
	for (const VideoEntry &e : m_entries) {
		if (!e.played)
			++count;
	}
	return count;
}

void VideoLibrary::setSearchQuery(const QString &query)
{
	if (m_searchQuery == query)
		return;
	m_searchQuery = query;
	emit searchQueryChanged();
	rebuildCaches();
}

void VideoLibrary::setSortMode(const QString &mode)
{
	const QString normalized = mode.toLower();
	if (m_sortMode == normalized)
		return;
	m_sortMode = normalized;
	saveHistorySettings();
	emit sortModeChanged();
	rebuildCaches();
}

void VideoLibrary::setSortAscending(bool ascending)
{
	if (m_sortAscending == ascending)
		return;
	m_sortAscending = ascending;
	saveHistorySettings();
	emit sortModeChanged();
	rebuildCaches();
}

void VideoLibrary::setPlaybackActive(bool active)
{
	if (m_playbackActive == active)
		return;
	m_playbackActive = active;
	emit playbackActiveChanged();

	if (m_playbackActive) {
		// Release any background thumbnail decoder immediately so hardware decoders stay free
		stopProbe();
	} else if (!m_probeQueue.isEmpty()) {
		m_probeScheduleTimer.start();
	}
}

void VideoLibrary::setInitialSourceFromArg(const QString &arg)
{
	if (arg.trimmed().isEmpty())
		return;

	QUrl url = QUrl::fromUserInput(arg.trimmed(), QDir::currentPath(), QUrl::AssumeLocalFile);
	if (url.isValid()) {
		m_initialSource = url.toString();
		emit initialSourceChanged();
	}
}

void VideoLibrary::clearInitialSource()
{
	if (m_initialSource.isEmpty())
		return;
	m_initialSource.clear();
	emit initialSourceChanged();
}

void VideoLibrary::setBrightness(qreal value)
{
	const qreal clamped = qBound<qreal>(0.08, value, 1.0);
	if (qFuzzyCompare(m_brightness, clamped))
		return;
	m_brightness = clamped;
	applyBacklightSysfs(m_brightness);
	emit brightnessChanged();
}

void VideoLibrary::saveProgress(const QUrl &sourceUrl, qint64 positionMs, qint64 durationMs,
				const QString &resolution)
{
	if (!sourceUrl.isValid() || sourceUrl.isEmpty())
		return;

	const QString key = keyForSource(sourceUrl);
	HistoryRecord &rec = m_history[key];
	rec.sourceKey = key;
	rec.sourceUrl = sourceUrl.toString();
	if (sourceUrl.isLocalFile()) {
		rec.filePath = QFileInfo(sourceUrl.toLocalFile()).absoluteFilePath();
		const QFileInfo fi(rec.filePath);
		rec.title = fi.completeBaseName().isEmpty() ? fi.fileName() : fi.completeBaseName();
	} else if (rec.title.isEmpty()) {
		rec.title = sourceUrl.fileName().isEmpty() ? sourceUrl.toString() : sourceUrl.fileName();
	}

	// If playback finished (>96% of duration), reset resume point to 0 like MX Player
	if (durationMs > 0 && positionMs >= (durationMs * 96) / 100)
		rec.positionMs = 0;
	else if (positionMs >= 0)
		rec.positionMs = positionMs;

	if (durationMs > 0)
		rec.durationMs = durationMs;
	if (!resolution.isEmpty())
		rec.resolution = resolution;
	rec.played = true;
	rec.lastPlayedEpochMs = QDateTime::currentMSecsSinceEpoch();

	bool updatedLibraryEntry = false;
	for (VideoEntry &entry : m_entries) {
		if (entry.key == key) {
			entry.savedPositionMs = rec.positionMs;
			if (rec.durationMs > 0)
				entry.durationMs = rec.durationMs;
			if (!rec.resolution.isEmpty())
				entry.resolution = rec.resolution;
			entry.played = true;
			entry.lastPlayedEpochMs = rec.lastPlayedEpochMs;
			updatedLibraryEntry = true;
			break;
		}
	}

	saveHistorySettings();
	if (updatedLibraryEntry)
		rebuildCaches();
	emit historyChanged();
}

qint64 VideoLibrary::savedPosition(const QUrl &sourceUrl) const
{
	const QString key = keyForSource(sourceUrl);
	if (!m_history.contains(key))
		return 0;
	return m_history.value(key).positionMs;
}

void VideoLibrary::markPlayed(const QUrl &sourceUrl, const QString &customTitle)
{
	if (!sourceUrl.isValid() || sourceUrl.isEmpty())
		return;

	const QString key = keyForSource(sourceUrl);
	HistoryRecord &rec = m_history[key];
	rec.sourceKey = key;
	rec.sourceUrl = sourceUrl.toString();
	if (sourceUrl.isLocalFile()) {
		rec.filePath = QFileInfo(sourceUrl.toLocalFile()).absoluteFilePath();
		const QFileInfo fi(rec.filePath);
		rec.title = fi.completeBaseName().isEmpty() ? fi.fileName() : fi.completeBaseName();
	} else if (!customTitle.isEmpty()) {
		rec.title = customTitle;
	} else if (rec.title.isEmpty()) {
		rec.title = sourceUrl.fileName().isEmpty() ? sourceUrl.toString() : sourceUrl.fileName();
	}
	rec.played = true;
	rec.lastPlayedEpochMs = QDateTime::currentMSecsSinceEpoch();

	for (VideoEntry &entry : m_entries) {
		if (entry.key == key) {
			entry.played = true;
			entry.lastPlayedEpochMs = rec.lastPlayedEpochMs;
			break;
		}
	}

	saveHistorySettings();
	rebuildCaches();
	emit historyChanged();
}

void VideoLibrary::resetProgress(const QUrl &sourceUrl)
{
	const QString key = keyForSource(sourceUrl);
	if (!m_history.contains(key))
		return;

	m_history[key].positionMs = 0;
	for (VideoEntry &entry : m_entries) {
		if (entry.key == key) {
			entry.savedPositionMs = 0;
			break;
		}
	}
	saveHistorySettings();
	rebuildCaches();
	emit historyChanged();
}

void VideoLibrary::clearHistory()
{
	for (auto it = m_history.begin(); it != m_history.end(); ++it) {
		it.value().positionMs = 0;
		it.value().lastPlayedEpochMs = 0;
	}
	for (VideoEntry &entry : m_entries) {
		entry.savedPositionMs = 0;
		entry.lastPlayedEpochMs = 0;
	}
	saveHistorySettings();
	rebuildCaches();
	emit historyChanged();
}

void VideoLibrary::recordStreamUrl(const QString &url)
{
	const QString trimmed = url.trimmed();
	if (trimmed.isEmpty())
		return;

	m_recentStreams.removeAll(trimmed);
	m_recentStreams.prepend(trimmed);
	while (m_recentStreams.size() > 15)
		m_recentStreams.removeLast();

	saveHistorySettings();
	emit recentStreamsChanged();
}

void VideoLibrary::removeStreamUrl(const QString &url)
{
	if (m_recentStreams.removeAll(url) > 0) {
		saveHistorySettings();
		emit recentStreamsChanged();
	}
}

void VideoLibrary::addCustomFolder(const QUrl &folderUrl)
{
	const QString path = folderUrl.isLocalFile() ? folderUrl.toLocalFile() : folderUrl.toString();
	const QString clean = QFileInfo(path).absoluteFilePath();
	if (clean.isEmpty() || !QDir(clean).exists() || m_customFolders.contains(clean))
		return;

	m_customFolders.append(clean);
	saveHistorySettings();
	emit customFoldersChanged();
	refresh();
}

void VideoLibrary::removeCustomFolder(const QString &folderPath)
{
	if (m_customFolders.removeAll(folderPath) > 0) {
		saveHistorySettings();
		emit customFoldersChanged();
		refresh();
	}
}

bool VideoLibrary::deleteVideo(const QString &filePath)
{
	if (filePath.isEmpty() || !QFile::exists(filePath))
		return false;

	const QString key = keyForFilePath(filePath);
	if (!QFile::remove(filePath))
		return false;

	m_history.remove(key);
	QFile::remove(thumbFilePathForKey(key));
	saveHistorySettings();
	refresh();
	emit historyChanged();
	return true;
}

QString VideoLibrary::takeSnapshot(QObject *videoSinkObj, const QString &videoTitle)
{
	auto *sink = qobject_cast<QVideoSink *>(videoSinkObj);
	if (!sink)
		return {};

	const QVideoFrame frame = sink->videoFrame();
	if (!frame.isValid())
		return {};

	const QImage img = frame.toImage();
	if (img.isNull())
		return {};

	QString picturesDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
	if (picturesDir.isEmpty())
		picturesDir = QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
	const QString outDir = picturesDir + QStringLiteral("/CutieVideo");
	QDir().mkpath(outDir);

	QString safeTitle = videoTitle;
	safeTitle.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_\\-]+")), QStringLiteral("_"));
	if (safeTitle.isEmpty())
		safeTitle = QStringLiteral("video");

	const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss"));
	const QString outFile = outDir + QStringLiteral("/%1_%2.png").arg(safeTitle.left(32), stamp);
	if (!img.save(outFile, "PNG"))
		return {};

	return QFileInfo(outFile).fileName();
}

void VideoLibrary::copyText(const QString &text) const
{
	if (QClipboard *cb = QGuiApplication::clipboard())
		cb->setText(text);
}

QString VideoLibrary::formatDuration(qint64 ms) const
{
	if (ms <= 0)
		return QStringLiteral("00:00");

	const qint64 totalSeconds = ms / 1000;
	const qint64 hours = totalSeconds / 3600;
	const qint64 minutes = (totalSeconds % 3600) / 60;
	const qint64 seconds = totalSeconds % 60;

	if (hours > 0) {
		return QStringLiteral("%1:%2:%3")
			.arg(hours)
			.arg(minutes, 2, 10, QLatin1Char('0'))
			.arg(seconds, 2, 10, QLatin1Char('0'));
	}
	return QStringLiteral("%1:%2")
		.arg(minutes, 2, 10, QLatin1Char('0'))
		.arg(seconds, 2, 10, QLatin1Char('0'));
}

QString VideoLibrary::formatSize(qint64 bytes) const
{
	if (bytes < 1024)
		return QStringLiteral("%1 B").arg(bytes);
	if (bytes < 1024 * 1024)
		return QStringLiteral("%1 KB").arg(QString::number(bytes / 1024.0, 'f', 1));
	if (bytes < 1024LL * 1024LL * 1024LL)
		return QStringLiteral("%1 MB").arg(QString::number(bytes / (1024.0 * 1024.0), 'f', 1));
	return QStringLiteral("%1 GB").arg(QString::number(bytes / (1024.0 * 1024.0 * 1024.0), 'f', 2));
}

void VideoLibrary::enqueueMissingThumbnails()
{
	m_probeQueue.clear();
	for (const VideoEntry &entry : m_entries) {
		if ((!entry.hasThumb || entry.durationMs <= 0) && !m_probedThisSession.contains(entry.key)) {
			m_probeQueue.enqueue(entry.filePath);
		}
	}

	if (!m_playbackActive && !m_probeQueue.isEmpty() && m_currentProbePath.isEmpty())
		m_probeScheduleTimer.start();
}

void VideoLibrary::stopProbe()
{
	m_probeScheduleTimer.stop();
	m_probeWatchdog.stop();
	m_currentProbePath.clear();
	m_currentProbeKey.clear();
	m_probeSeeked = false;

	if (m_probePlayer) {
		m_probePlayer->stop();
		m_probePlayer->setSource(QUrl());
		m_probePlayer->deleteLater();
		m_probePlayer = nullptr;
	}
	if (m_probeSink) {
		m_probeSink->deleteLater();
		m_probeSink = nullptr;
	}
	if (m_probeAudio) {
		m_probeAudio->deleteLater();
		m_probeAudio = nullptr;
	}
}

void VideoLibrary::processNextThumbnail()
{
	if (m_playbackActive || !m_currentProbePath.isEmpty())
		return;

	while (!m_probeQueue.isEmpty()) {
		const QString nextPath = m_probeQueue.dequeue();
		if (!QFileInfo::exists(nextPath))
			continue;

		const QString key = keyForFilePath(nextPath);
		if (m_probedThisSession.contains(key))
			continue;

		m_probedThisSession.insert(key);
		m_currentProbePath = nextPath;
		m_currentProbeKey = key;
		m_probeSeeked = false;

		if (!m_probePlayer) {
			m_probePlayer = new QMediaPlayer(this);
			m_probeAudio = new QAudioOutput(this);
			m_probeAudio->setMuted(true);
			m_probeAudio->setVolume(0.0f);
			m_probeSink = new QVideoSink(this);
			m_probePlayer->setAudioOutput(m_probeAudio);
			m_probePlayer->setVideoOutput(m_probeSink);

			connect(m_probePlayer, &QMediaPlayer::mediaStatusChanged,
				this, &VideoLibrary::onProbeMediaStatusChanged);
			connect(m_probeSink, &QVideoSink::videoFrameChanged,
				this, &VideoLibrary::onProbeVideoFrameChanged);
		}

		m_probeWatchdog.start();
		m_probePlayer->setSource(QUrl::fromLocalFile(nextPath));
		m_probePlayer->play();
		return;
	}

	stopProbe();
}

void VideoLibrary::onProbeMediaStatusChanged(QMediaPlayer::MediaStatus status)
{
	if (m_currentProbePath.isEmpty() || !m_probePlayer)
		return;

	if (status == QMediaPlayer::InvalidMedia) {
		onProbeTimeout();
		return;
	}

	if ((status == QMediaPlayer::LoadedMedia || status == QMediaPlayer::BufferedMedia) && !m_probeSeeked) {
		const qint64 dur = m_probePlayer->duration();
		if (dur > 2000 && m_probePlayer->isSeekable()) {
			m_probeSeeked = true;
			m_probePlayer->setPosition(qMin<qint64>(dur / 6, 5000));
		}
	}
}

void VideoLibrary::onProbeVideoFrameChanged(const QVideoFrame &frame)
{
	if (m_currentProbePath.isEmpty() || !frame.isValid() || !m_probePlayer)
		return;

	// If seekable, wait until we either seeked or video is very short
	if (!m_probeSeeked && m_probePlayer->duration() > 2500 && m_probePlayer->position() < 200)
		return;

	const QImage raw = frame.toImage();
	if (raw.isNull())
		return;

	const qint64 dur = m_probePlayer->duration();
	const QString res = QStringLiteral("%1×%2").arg(raw.width()).arg(raw.height());
	const QImage scaled = raw.scaled(320, 180, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
	const QString outThumb = thumbFilePathForKey(m_currentProbeKey);
	const bool saved = scaled.save(outThumb, "JPG", 82);

	if (saved) {
		QMutexLocker locker(&m_thumbMutex);
		m_keyToThumbPath.insert(m_currentProbeKey, outThumb);
	}

	HistoryRecord &rec = m_history[m_currentProbeKey];
	if (rec.sourceKey.isEmpty()) {
		rec.sourceKey = m_currentProbeKey;
		rec.filePath = m_currentProbePath;
		rec.sourceUrl = QUrl::fromLocalFile(m_currentProbePath).toString();
	}
	if (dur > 0)
		rec.durationMs = dur;
	if (!res.isEmpty())
		rec.resolution = res;

	for (VideoEntry &entry : m_entries) {
		if (entry.key == m_currentProbeKey) {
			if (dur > 0)
				entry.durationMs = dur;
			entry.resolution = res;
			if (saved) {
				entry.hasThumb = true;
				entry.thumbRevision += 1;
			}
			break;
		}
	}

	m_probeWatchdog.stop();
	m_probePlayer->pause();
	m_currentProbePath.clear();
	m_currentProbeKey.clear();
	m_probeSeeked = false;

	rebuildCaches();

	if (!m_playbackActive && !m_probeQueue.isEmpty())
		m_probeScheduleTimer.start();
	else
		stopProbe();
}

void VideoLibrary::onProbeTimeout()
{
	if (m_probePlayer)
		m_probePlayer->stop();
	m_currentProbePath.clear();
	m_currentProbeKey.clear();
	m_probeSeeked = false;

	if (!m_playbackActive && !m_probeQueue.isEmpty())
		m_probeScheduleTimer.start();
	else
		stopProbe();
}

void VideoLibrary::detectBacklightSysfs()
{
#ifdef Q_OS_LINUX
	QDir backlightDir(QStringLiteral("/sys/class/backlight"));
	const QStringList entries = backlightDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
	for (const QString &dev : entries) {
		const QString base = backlightDir.filePath(dev);
		QFile maxFile(base + QStringLiteral("/max_brightness"));
		QFile curFile(base + QStringLiteral("/brightness"));
		if (maxFile.open(QIODevice::ReadOnly)) {
			const int maxVal = QString::fromLatin1(maxFile.readAll()).trimmed().toInt();
			if (maxVal > 0 && QFileInfo(curFile.fileName()).isWritable()) {
				m_backlightMax = maxVal;
				m_backlightBrightnessPath = curFile.fileName();
				break;
			}
		}
	}
#endif
}

void VideoLibrary::applyBacklightSysfs(qreal normalized)
{
#ifdef Q_OS_LINUX
	if (m_backlightBrightnessPath.isEmpty() || m_backlightMax <= 0)
		return;
	QFile f(m_backlightBrightnessPath);
	if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
		const int raw = qBound(1, qRound(normalized * m_backlightMax), m_backlightMax);
		f.write(QByteArray::number(raw));
	}
#else
	Q_UNUSED(normalized)
#endif
}
