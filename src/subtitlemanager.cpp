#include "subtitlemanager.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSettings>
#include <QStringConverter>
#include <algorithm>

SubtitleManager::SubtitleManager(QObject *parent)
	: QObject(parent)
{
	QSettings settings(QStringLiteral("Cutie"), QStringLiteral("cutie-video"));
	m_fontScale = qBound<qreal>(0.7, settings.value(QStringLiteral("subtitles/fontScale"), 1.0).toReal(), 2.0);
}

void SubtitleManager::setEnabled(bool enabled)
{
	if (m_enabled == enabled)
		return;
	m_enabled = enabled;
	emit enabledChanged();
	emit currentTextChanged();
}

void SubtitleManager::setDelayMs(int delayMs)
{
	const int clamped = qBound(-15000, delayMs, 15000);
	if (m_delayMs == clamped)
		return;
	m_delayMs = clamped;
	emit delayMsChanged();
	refreshCurrentText();
}

void SubtitleManager::setFontScale(qreal scale)
{
	const qreal clamped = qBound<qreal>(0.7, scale, 2.0);
	if (qFuzzyCompare(m_fontScale, clamped))
		return;
	m_fontScale = clamped;
	QSettings settings(QStringLiteral("Cutie"), QStringLiteral("cutie-video"));
	settings.setValue(QStringLiteral("subtitles/fontScale"), m_fontScale);
	emit fontScaleChanged();
}

void SubtitleManager::adjustDelay(int deltaMs)
{
	setDelayMs(m_delayMs + deltaMs);
}

void SubtitleManager::clear()
{
	const bool hadSubtitles = !m_cues.isEmpty() || !m_loadedFilePath.isEmpty();
	m_cues.clear();
	m_loadedFilePath.clear();
	m_loadedFileName.clear();
	m_delayMs = 0;

	if (!m_currentText.isEmpty()) {
		m_currentText.clear();
		emit currentTextChanged();
	}
	if (hadSubtitles)
		emit subtitlesChanged();
	emit delayMsChanged();
}

void SubtitleManager::autoLoadForVideo(const QUrl &videoUrl)
{
	clear();
	m_availableSidecars.clear();

	if (!videoUrl.isLocalFile()) {
		emit sidecarsChanged();
		return;
	}

	const QFileInfo videoFi(videoUrl.toLocalFile());
	const QString baseName = videoFi.completeBaseName();
	const QDir dir = videoFi.dir();

	static const QStringList subFilters = {
		QStringLiteral("*.srt"),
		QStringLiteral("*.vtt"),
		QStringLiteral("*.ass"),
		QStringLiteral("*.ssa")
	};

	QStringList searchDirs;
	searchDirs.append(dir.absolutePath());
	const QString subsSub = dir.filePath(QStringLiteral("Subs"));
	const QString subtitlesSub = dir.filePath(QStringLiteral("Subtitles"));
	if (QDir(subsSub).exists())
		searchDirs.append(subsSub);
	if (QDir(subtitlesSub).exists())
		searchDirs.append(subtitlesSub);

	QString bestAutoPath;
	int bestScore = -1;

	for (const QString &scanDirPath : searchDirs) {
		QDir scanDir(scanDirPath);
		const QFileInfoList files = scanDir.entryInfoList(subFilters, QDir::Files | QDir::Readable, QDir::Name);
		for (const QFileInfo &subFi : files) {
			const QString subBase = subFi.completeBaseName();
			int score = 0;
			if (subBase.compare(baseName, Qt::CaseInsensitive) == 0) {
				score = 3;
			} else if (subBase.startsWith(baseName + QLatin1Char('.'), Qt::CaseInsensitive)
				   || subBase.startsWith(baseName + QLatin1Char('_'), Qt::CaseInsensitive)
				   || subBase.startsWith(baseName + QLatin1Char(' '), Qt::CaseInsensitive)) {
				score = 2;
			} else if (scanDirPath != dir.absolutePath()) {
				score = 1;
			}

			QVariantMap item;
			item.insert(QStringLiteral("fileName"), subFi.fileName());
			item.insert(QStringLiteral("filePath"), subFi.absoluteFilePath());
			item.insert(QStringLiteral("fileUrl"), QUrl::fromLocalFile(subFi.absoluteFilePath()).toString());
			item.insert(QStringLiteral("matched"), score >= 2);
			m_availableSidecars.append(item);

			if (score >= 2 && score > bestScore) {
				bestScore = score;
				bestAutoPath = subFi.absoluteFilePath();
			}
		}
	}

	emit sidecarsChanged();

	if (!bestAutoPath.isEmpty())
		loadSubtitleFile(QUrl::fromLocalFile(bestAutoPath));
}

bool SubtitleManager::loadSubtitleFile(const QUrl &subtitleUrl)
{
	const QString localPath = subtitleUrl.isLocalFile() ? subtitleUrl.toLocalFile() : subtitleUrl.toString();
	QFile file(localPath);
	if (!file.open(QIODevice::ReadOnly))
		return false;

	const QByteArray rawBytes = file.readAll();
	file.close();

	// Decode UTF-8 (with BOM handling); fall back to Latin-1 if invalid UTF-8 sequences exist
	auto toUtf8 = QStringDecoder(QStringDecoder::Utf8, QStringConverter::Flag::Stateless);
	QString content = toUtf8(rawBytes);
	if (toUtf8.hasError()) {
		auto toLatin1 = QStringDecoder(QStringDecoder::Latin1);
		content = toLatin1(rawBytes);
	}
	if (content.startsWith(QChar(0xFEFF)))
		content.remove(0, 1);

	m_cues.clear();
	const QFileInfo fi(localPath);
	const QString ext = fi.suffix().toLower();

	bool ok = false;
	if (ext == QLatin1String("ass") || ext == QLatin1String("ssa"))
		ok = parseAssOrSsa(content);
	else
		ok = parseSrtOrVtt(content);

	if (!ok || m_cues.isEmpty()) {
		m_cues.clear();
		return false;
	}

	std::sort(m_cues.begin(), m_cues.end(), [](const SubtitleCue &a, const SubtitleCue &b) {
		return a.startMs < b.startMs;
	});

	m_loadedFilePath = fi.absoluteFilePath();
	m_loadedFileName = fi.fileName();
	m_delayMs = 0;
	m_enabled = true;

	emit enabledChanged();
	emit delayMsChanged();
	emit subtitlesChanged();
	refreshCurrentText();
	return true;
}

bool SubtitleManager::parseSrtOrVtt(const QString &content)
{
	QString normalized = content;
	normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
	normalized.replace(QLatin1Char('\r'), QLatin1Char('\n'));

	const QStringList blocks = normalized.split(QRegularExpression(QStringLiteral("\\n{2,}")), Qt::SkipEmptyParts);
	static const QRegularExpression timeLineRe(
		QStringLiteral("^\\s*([0-9:. ,]+?)\\s*-->\\s*([0-9:. ,]+)"));

	for (const QString &block : blocks) {
		const QStringList lines = block.split(QLatin1Char('\n'));
		int timeLineIdx = -1;
		QRegularExpressionMatch match;

		for (int i = 0; i < lines.size(); ++i) {
			match = timeLineRe.match(lines.at(i));
			if (match.hasMatch()) {
				timeLineIdx = i;
				break;
			}
		}
		if (timeLineIdx < 0)
			continue;

		const qint64 startMs = parseTimestampMs(match.captured(1).trimmed());
		const qint64 endMs = parseTimestampMs(match.captured(2).trimmed());
		if (startMs < 0 || endMs <= startMs)
			continue;

		QStringList textLines;
		for (int i = timeLineIdx + 1; i < lines.size(); ++i) {
			const QString cleaned = stripMarkup(lines.at(i)).trimmed();
			if (!cleaned.isEmpty())
				textLines.append(cleaned);
		}
		if (textLines.isEmpty())
			continue;

		SubtitleCue cue;
		cue.startMs = startMs;
		cue.endMs = endMs;
		cue.text = textLines.join(QLatin1Char('\n'));
		m_cues.append(cue);
	}

	return !m_cues.isEmpty();
}

bool SubtitleManager::parseAssOrSsa(const QString &content)
{
	QString normalized = content;
	normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
	normalized.replace(QLatin1Char('\r'), QLatin1Char('\n'));

	const QStringList lines = normalized.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
	for (const QString &line : lines) {
		if (!line.startsWith(QStringLiteral("Dialogue:"), Qt::CaseInsensitive))
			continue;

		const QString body = line.mid(9).trimmed();
		// ASS format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
		QStringList fields;
		int pos = 0;
		for (int f = 0; f < 9; ++f) {
			const int comma = body.indexOf(QLatin1Char(','), pos);
			if (comma < 0) {
				fields.clear();
				break;
			}
			fields.append(body.mid(pos, comma - pos).trimmed());
			pos = comma + 1;
		}
		if (fields.size() < 9)
			continue;

		const qint64 startMs = parseTimestampMs(fields.at(1));
		const qint64 endMs = parseTimestampMs(fields.at(2));
		if (startMs < 0 || endMs <= startMs)
			continue;

		QString text = body.mid(pos);
		text.replace(QStringLiteral("\\N"), QStringLiteral("\n"));
		text.replace(QStringLiteral("\\n"), QStringLiteral("\n"));
		text.replace(QStringLiteral("\\h"), QStringLiteral(" "));
		text = stripMarkup(text).trimmed();
		if (text.isEmpty())
			continue;

		SubtitleCue cue;
		cue.startMs = startMs;
		cue.endMs = endMs;
		cue.text = text;
		m_cues.append(cue);
	}

	return !m_cues.isEmpty();
}

qint64 SubtitleManager::parseTimestampMs(const QString &ts)
{
	// Supports HH:MM:SS,mmm | HH:MM:SS.mmm | MM:SS.mmm | H:MM:SS.cc (ASS)
	static const QRegularExpression re(
		QStringLiteral("^(?:(\\d+):)?(\\d{1,2}):(\\d{1,2})(?:[.,](\\d{1,3}))?$"));
	const QRegularExpressionMatch m = re.match(ts.trimmed());
	if (!m.hasMatch())
		return -1;

	const qint64 hours = m.captured(1).isEmpty() ? 0 : m.captured(1).toLongLong();
	const qint64 minutes = m.captured(2).toLongLong();
	const qint64 seconds = m.captured(3).toLongLong();
	QString frac = m.captured(4);
	qint64 millis = 0;
	if (!frac.isEmpty()) {
		if (frac.length() == 1)
			millis = frac.toLongLong() * 100;
		else if (frac.length() == 2)
			millis = frac.toLongLong() * 10;
		else
			millis = frac.left(3).toLongLong();
	}

	return ((hours * 3600) + (minutes * 60) + seconds) * 1000 + millis;
}

QString SubtitleManager::stripMarkup(const QString &raw)
{
	QString out = raw;
	// Remove ASS override tags {\...} and HTML/VTT tags <...>
	static const QRegularExpression assTags(QStringLiteral("\\{[^}]*\\}"));
	static const QRegularExpression htmlTags(QStringLiteral("<[^>]+>"));
	out.remove(assTags);
	out.remove(htmlTags);
	return out;
}

void SubtitleManager::updatePosition(qint64 positionMs)
{
	m_lastPositionMs = positionMs;
	refreshCurrentText();
}

void SubtitleManager::refreshCurrentText()
{
	if (m_cues.isEmpty()) {
		if (!m_currentText.isEmpty()) {
			m_currentText.clear();
			emit currentTextChanged();
		}
		return;
	}

	const qint64 effectivePos = m_lastPositionMs - m_delayMs;

	// Binary search for the first cue whose startMs > effectivePos
	auto upper = std::upper_bound(
		m_cues.constBegin(), m_cues.constEnd(), effectivePos,
		[](qint64 pos, const SubtitleCue &cue) { return pos < cue.startMs; });

	QStringList activeLines;
	// Walk backwards a short window to capture overlapping cues
	int idx = static_cast<int>(upper - m_cues.constBegin()) - 1;
	int checked = 0;
	while (idx >= 0 && checked < 16) {
		const SubtitleCue &cue = m_cues.at(idx);
		if (cue.startMs <= effectivePos && effectivePos <= cue.endMs)
			activeLines.prepend(cue.text);
		else if (effectivePos - cue.startMs > 30000)
			break;
		--idx;
		++checked;
	}

	const QString joined = activeLines.join(QLatin1Char('\n'));
	if (m_currentText != joined) {
		m_currentText = joined;
		emit currentTextChanged();
	}
}
