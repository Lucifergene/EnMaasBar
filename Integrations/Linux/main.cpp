#include "StatusPoller.h"
#include "SummaryWindow.h"
#include "TrayController.h"

#include <QApplication>
#include <QCommandLineParser>
#include <QDate>
#include <QDebug>
#include <QStandardPaths>

#include <chrono>

namespace {

QString stateKey(SummaryState state)
{
    switch (state) {
    case SummaryState::Loading:
        return QStringLiteral("loading");
    case SummaryState::Ok:
        return QStringLiteral("ready");
    case SummaryState::Stale:
        return QStringLiteral("stale");
    case SummaryState::Error:
        return QStringLiteral("error");
    case SummaryState::NeedsSetup:
        return QStringLiteral("needs_setup");
    }
    return QStringLiteral("unknown");
}

int exitCodeForState(SummaryState state)
{
    switch (state) {
    case SummaryState::Ok:
    case SummaryState::Stale:
        return 0;
    case SummaryState::NeedsSetup:
        return 2;
    case SummaryState::Error:
    case SummaryState::Loading:
        return 1;
    }
    return 1;
}

int pollIntervalSeconds(const QCommandLineParser &parser)
{
    bool ok = false;
    const QString configured = parser.value(QStringLiteral("poll-interval"));
    if (!configured.isEmpty()) {
        const int seconds = configured.toInt(&ok);
        return ok ? seconds : -1;
    }

    const QString environmentValue =
        qEnvironmentVariable("ENMAAS_POLL_INTERVAL_SECONDS");
    if (!environmentValue.isEmpty()) {
        const int seconds = environmentValue.toInt(&ok);
        return ok ? seconds : -1;
    }
    return 300;
}

} // namespace

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    QApplication::setApplicationName(QStringLiteral("EnMaaS Companion"));
    QApplication::setApplicationDisplayName(QStringLiteral("EnMaaS Companion"));
    QApplication::setApplicationVersion(QStringLiteral("0.1.0"));
    QApplication::setOrganizationName(QStringLiteral("EnMaaS"));

    QCommandLineParser parser;
    parser.setApplicationDescription(
        QStringLiteral("Linux Qt companion for personal EnMaaS usage"));
    QCommandLineOption onceOption(
        QStringList{QStringLiteral("o"), QStringLiteral("once")},
        QStringLiteral("refresh once, log the state, and exit"));
    QCommandLineOption pollIntervalOption(
        QStringList{QStringLiteral("i"), QStringLiteral("poll-interval")},
        QStringLiteral("poll interval in seconds (default: 300)"),
        QStringLiteral("seconds"));
    parser.addOption(onceOption);
    parser.addOption(pollIntervalOption);
    parser.addHelpOption();
    parser.addVersionOption();
    parser.process(app);

    const int intervalSeconds = pollIntervalSeconds(parser);
    if (intervalSeconds <= 0) {
        qCritical() << "Poll interval must be a positive number of seconds";
        return 1;
    }

    QString cliPath = qEnvironmentVariable("ENMAAS_CLI");
    if (cliPath.isEmpty()) {
        cliPath = QStandardPaths::findExecutable(QStringLiteral("enmaas"));
    }

    StatusPoller poller(cliPath, QDate::currentDate());
    poller.setPollInterval(std::chrono::seconds(intervalSeconds));
    SummaryWindow window;
    TrayController tray(poller, window);

    QObject::connect(
        &poller,
        &StatusPoller::snapshotUpdated,
        &window,
        &SummaryWindow::updateSnapshot);
    QObject::connect(
        &window,
        &SummaryWindow::refreshRequested,
        &poller,
        &StatusPoller::refresh);
    QObject::connect(
        &poller,
        &StatusPoller::snapshotUpdated,
        [](const StatusSnapshot &snapshot) {
            const auto &primary = snapshot.records.isEmpty()
                ? StatusRecord{}
                : snapshot.records.at(0);
            qInfo().noquote() << QStringLiteral("state=%1 spend=%2 data_through=%3")
                                               .arg(stateKey(snapshot.state),
                                                    StatusParser::spendText(primary),
                                                    primary.dataThrough);
            if (snapshot.state == SummaryState::NeedsSetup) {
                qInfo().noquote() << "run enmaas login --confirm-origin <https-origin>";
            }
            for (const auto &record : snapshot.records) {
                qInfo().noquote()
                    << QStringLiteral("platform_state=%1:%2")
                           .arg(record.platform, record.state);
            }
        });

    if (parser.isSet(onceOption)) {
        QObject::connect(
            &poller,
            &StatusPoller::snapshotUpdated,
            &app,
            [&app](const StatusSnapshot &snapshot) {
                app.exit(exitCodeForState(snapshot.state));
            },
            Qt::QueuedConnection);
    }

    poller.start();
    return app.exec();
}
