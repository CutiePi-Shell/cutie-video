#pragma once

#include <QObject>
#include <QString>
#include <QUrl>
#include <QVariantList>
#include <QVector>

struct SubtitleCue {
	qint64 startMs = 0;
	qint64 endMs = 0;
	QString text;
};

class SubtitleManager : public QObject {
	Q_OBJECT

	Q_PROPERTY(QString currentText READ currentText NOTIFY currentTextChanged)
	Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
	Q_PROPERTY(bool hasExternalSubtitles READ hasExternalSubtitles NOTIFY subtitlesChanged)
	Q_PROPERTY(QString loadedFileName READ loadedFileName NOTIFY subtitlesChanged)
	Q_PROPERTY(QString loadedFilePath READ loadedFilePath NOTIFY subtitlesChanged)
	Q_PROPERTY(int delayMs READ delayMs WRITE setDelayMs NOTIFY delayMsChanged)
	Q_PROPERTY(qreal fontScale READ fontScale WRITE setFontScale NOTIFY fontScaleChanged)
	Q_PROPERTY(QVariantList availableSidecars READ availableSidecars NOTIFY sidecarsChanged)

public:
	explicit SubtitleManager(QObject *parent = nullptr);

	QString currentText() const { return m_enabled ? m_currentText : QString(); }
	bool enabled() const { return m_enabled; }
	void setEnabled(bool enabled);

	bool hasExternalSubtitles() const { return !m_cues.isEmpty(); }
	QString loadedFileName() const { return m_loadedFileName; }
	QString loadedFilePath() const { return m_loadedFilePath; }

	int delayMs() const { return m_delayMs; }
	void setDelayMs(int delayMs);

	qreal fontScale() const { return m_fontScale; }
	void setFontScale(qreal scale);

	QVariantList availableSidecars() const { return m_availableSidecars; }

	Q_INVOKABLE void autoLoadForVideo(const QUrl &videoUrl);
	Q_INVOKABLE bool loadSubtitleFile(const QUrl &subtitleUrl);
	Q_INVOKABLE void clear();
	Q_INVOKABLE void updatePosition(qint64 positionMs);
	Q_INVOKABLE void adjustDelay(int deltaMs);

signals:
	void currentTextChanged();
	void enabledChanged();
	void subtitlesChanged();
	void delayMsChanged();
	void fontScaleChanged();
	void sidecarsChanged();

private:
	bool parseSrtOrVtt(const QString &content);
	bool parseAssOrSsa(const QString &content);
	static qint64 parseTimestampMs(const QString &ts);
	static QString stripMarkup(const QString &raw);
	void refreshCurrentText();

	QVector<SubtitleCue> m_cues;
	QVariantList m_availableSidecars;
	QString m_loadedFilePath;
	QString m_loadedFileName;
	QString m_currentText;
	qint64 m_lastPositionMs = 0;
	int m_delayMs = 0;
	qreal m_fontScale = 1.0;
	bool m_enabled = true;
};
