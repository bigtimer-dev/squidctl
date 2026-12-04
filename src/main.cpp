// squidctl — Control panel for squid5090 presets, checkpoints, and engine variables.

#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("squidctl");
    app.setApplicationVersion("0.1.0");

    QString remoteHost = qEnvironmentVariable("SQUIDCTL_REMOTE").trimmed();
    QString desktopFile = "squidctl";
    const QStringList args = app.arguments();
    for (int i = 1; i < args.size(); ++i) {
        const QString &arg = args[i];
        if (arg == "--remote" && i + 1 < args.size()) {
            remoteHost = args[++i].trimmed();
        } else if (arg.startsWith("--remote=")) {
            remoteHost = arg.mid(9).trimmed();
        } else if (arg == "--desktop-id" && i + 1 < args.size()) {
            desktopFile = args[++i].trimmed();
        } else if (arg.startsWith("--desktop-id=")) {
            desktopFile = arg.mid(13).trimmed();
        }
    }

    // Matches the window to the installed .desktop file so Wayland app_id and icon match.
    app.setDesktopFileName(desktopFile);
    app.setWindowIcon(QIcon::fromTheme("squidctl"));

    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend({}, {}, {}, {}, true, remoteHost);

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    return app.exec();
}
