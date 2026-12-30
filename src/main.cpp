#include <QGuiApplication>
#include <QLocale>
#include <QQmlApplicationEngine>
#include <QQmlEngine>
#include <QTranslator>

#include "subtitlemanager.h"
#include "videolibrary.h"

int main(int argc, char *argv[])
{
	QGuiApplication app(argc, argv);
	app.setApplicationName(QStringLiteral("cutie-video"));
	app.setOrganizationName(QStringLiteral("Cutie"));

	QTranslator translator;
	(void)translator.load(QStringLiteral(":/i18n/cutie-video_") + QLocale::system().name());
	app.installTranslator(&translator);

	auto *videoLibrary = new VideoLibrary(&app);
	auto *subtitleManager = new SubtitleManager(&app);

	const QStringList args = app.arguments();
	if (args.size() > 1 && !args.at(1).startsWith(QLatin1Char('-'))) {
		videoLibrary->setInitialSourceFromArg(args.at(1));
	}

	qmlRegisterSingletonInstance("Cutie.Video", 1, 0, "VideoLibrary", videoLibrary);
	qmlRegisterSingletonInstance("Cutie.Video", 1, 0, "SubtitleManager", subtitleManager);

	QQmlApplicationEngine engine;
	engine.addImageProvider(QStringLiteral("videothumb"), new VideoThumbProvider(videoLibrary));

	const QUrl url(QStringLiteral("qrc:/main.qml"));
	QObject::connect(
		&engine, &QQmlApplicationEngine::objectCreated, &app,
		[url](QObject *obj, const QUrl &objUrl) {
			if (!obj && url == objUrl)
				QCoreApplication::exit(-1);
		},
		Qt::QueuedConnection);
	engine.load(url);

	return app.exec();
}
