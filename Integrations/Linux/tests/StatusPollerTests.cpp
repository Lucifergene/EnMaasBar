#include <QDate>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include "StatusPoller.h"

namespace {

QString readAll(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(file.readAll());
}

QString makeScript(const QString &path, const QString &mode)
{
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        return {};
    }

    const QString script = QStringLiteral(R"EOF(#!/bin/sh
cat >/dev/null
if [ "$STATUS_TEST_MODE" = invalid ]; then
    if [ ! -f "$STATUS_TEST_COUNT" ]; then
        printf '0\n' > "$STATUS_TEST_COUNT"
    fi
    count=$(cat "$STATUS_TEST_COUNT")
    printf '%s\n' "$((count + 1))" > "$STATUS_TEST_COUNT"
    if [ "$count" -eq 0 ]; then
        printf '{bad'
        exit 0
    fi
fi
printf '%s\n' "$*" >> "$STATUS_TEST_EVENTS"
sleep 0.02
printf '%s\n' "end $*" >> "$STATUS_TEST_EVENTS"
case "$*" in
*--platform\ enmaas)
    if [ "$STATUS_TEST_MODE" = credentials ]; then
        exit 2
    fi
    cat <<'JSON'
{"costBasis":"estimate","dataThrough":"2026-12-30","period":{"end":"2026-12-31","start":"2026-12-01"},"refreshedAt":"2026-12-31T12:00:00Z","requests":7,"spendUSD":"12.34","state":"ready","totalTokens":890,"version":1}
JSON
    ;;
*--platform\ cursor)
    cat <<'JSON'
{"costBasis":"reported_cost","dataThrough":"2026-12-31","period":{"end":"2026-12-31","start":"2026-12-28"},"platform":"cursor","refreshedAt":"2026-12-31T12:00:00Z","requests":2,"spendUSD":"1.25","state":"ready","totalTokens":30,"version":1}
JSON
    ;;
*--platform\ openai)
    cat <<'JSON'
{"costBasis":"reported_usage_charges","dataThrough":"2026-12-30","period":{"end":"2026-12-30","start":"2026-12-28"},"platform":"openai","refreshedAt":"2026-12-31T12:00:00Z","requests":12,"spendUSD":null,"state":"ready","totalTokens":150,"version":1}
JSON
    ;;
*--platform\ chatgpt-enterprise)
    cat <<'JSON'
{"costBasis":"reported_usage_charges","dataThrough":"2026-12-31","period":{"end":"2026-12-31","start":"2026-12-01"},"platform":"chatgpt-enterprise","refreshedAt":"2026-12-31T12:00:00Z","requests":0,"spendUSD":null,"state":"empty","totalTokens":0,"version":1}
JSON
    ;;
*--platform\ openai-cyber)
    cat <<'JSON'
{"costBasis":"reported_usage_charges","dataThrough":"2026-12-31","period":{"end":"2026-12-31","start":"2026-12-01"},"platform":"openai-cyber","refreshedAt":"2026-12-31T12:00:00Z","requests":3,"spendUSD":"2.00","state":"partial","totalTokens":40,"version":1}
JSON
    ;;
*--platform\ anthropic)
    cat <<'JSON'
{"costBasis":"reported_cost","dataThrough":"2026-12-30","period":null,"platform":"anthropic","refreshedAt":"2026-12-31T12:00:00Z","requests":3,"spendUSD":"3.75","state":"partial","totalTokens":70,"version":1}
JSON
    ;;
esac
)EOF");
    file.write(script.toUtf8());
    file.close();
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
    return path;
}

} // namespace

class StatusPollerTests final : public QObject {
    Q_OBJECT

private slots:
    void runsOneSerialPollPerRefresh();
    void credentialsExitStopsRefreshWithSetupState();
    void parseErrorSchedulesTheNextPoll();

private:
    QTemporaryDir temporaryDir;
};

void StatusPollerTests::runsOneSerialPollPerRefresh()
{
    qRegisterMetaType<StatusSnapshot>("StatusSnapshot");
    const QString eventsPath = temporaryDir.path() + "/events-credentials";
    const QString cliPath = makeScript(temporaryDir.path() + "/enmaas", "normal");
    qputenv("STATUS_TEST_EVENTS", eventsPath.toUtf8());
    qputenv("STATUS_TEST_MODE", "normal");

    StatusPoller poller(cliPath, QDate(2026, 12, 31));
    QSignalSpy snapshots(&poller, &StatusPoller::snapshotUpdated);
    QVERIFY(!poller.isPolling());

    poller.refresh();
    poller.refresh();
    QVERIFY(poller.isPolling());
    QVERIFY(snapshots.wait(5000));

    QVERIFY(!poller.isPolling());
    QCOMPARE(snapshots.count(), 1);
    const auto snapshot = snapshots.at(0).at(0).value<StatusSnapshot>();
    QCOMPARE(snapshot.state, SummaryState::Ok);
    QCOMPARE(snapshot.message, QStringLiteral("Ready"));
    QCOMPARE(snapshot.records.count(), 6);
    QCOMPARE(snapshot.records.at(0).platform, QStringLiteral("enmaas"));
    QVERIFY(snapshot.records.at(0).hasSpend);
    QCOMPARE(snapshot.records.at(0).spend, QStringLiteral("12.34"));
    QVERIFY(!snapshot.records.at(2).hasSpend);
    QCOMPARE(StatusParser::spendText(snapshot.records.at(2)), QStringLiteral("no data"));
    QCOMPARE(snapshot.records.at(5).state, QStringLiteral("partial"));

    const QStringList events = readAll(eventsPath).split('\n', Qt::SkipEmptyParts);
    QCOMPARE(events.count(), 12);
    QVERIFY(events.at(0).contains("--platform enmaas"));
    QVERIFY(events.at(1).startsWith("end "));
    QVERIFY(events.at(2).contains("--platform cursor"));
    QVERIFY(events.at(11).contains("--platform anthropic"));
}

void StatusPollerTests::credentialsExitStopsRefreshWithSetupState()
{
    qRegisterMetaType<StatusSnapshot>("StatusSnapshot");
    const QString eventsPath = temporaryDir.path() + "/events-invalid";
    const QString cliPath = makeScript(temporaryDir.path() + "/credentials", "credentials");
    qputenv("STATUS_TEST_EVENTS", eventsPath.toUtf8());
    qputenv("STATUS_TEST_MODE", "credentials");

    StatusPoller poller(cliPath, QDate(2026, 12, 31));
    QSignalSpy snapshots(&poller, &StatusPoller::snapshotUpdated);
    poller.refresh();

    QVERIFY(snapshots.wait(5000));
    const auto snapshot = snapshots.at(0).at(0).value<StatusSnapshot>();
    QCOMPARE(snapshot.state, SummaryState::NeedsSetup);
    QVERIFY(snapshot.message.contains(QStringLiteral("enmaas login")));
    const QStringList events = readAll(eventsPath).split('\n', Qt::SkipEmptyParts);
    QCOMPARE(events.count(), 2);
    QVERIFY(events.at(0).contains("--platform enmaas"));
}

void StatusPollerTests::parseErrorSchedulesTheNextPoll()
{
    qRegisterMetaType<StatusSnapshot>("StatusSnapshot");
    const QString eventsPath = temporaryDir.path() + "/events";
    const QString cliPath = makeScript(temporaryDir.path() + "/invalid", "invalid");
    qputenv("STATUS_TEST_EVENTS", eventsPath.toUtf8());
    qputenv("STATUS_TEST_MODE", "invalid");
    qputenv("STATUS_TEST_COUNT", (temporaryDir.path() + "/count").toUtf8());

    StatusPoller poller(cliPath, QDate(2026, 12, 31));
    poller.setPollInterval(std::chrono::milliseconds(30));
    QSignalSpy snapshots(&poller, &StatusPoller::snapshotUpdated);
    poller.refresh();

    QVERIFY(snapshots.wait(5000));
    QCOMPARE(snapshots.count(), 1);
    auto snapshot = snapshots.at(0).at(0).value<StatusSnapshot>();
    QCOMPARE(snapshot.state, SummaryState::Error);
    QVERIFY(snapshot.message.contains(QStringLiteral("Invalid status JSON")));

    QVERIFY(snapshots.wait(5000));
    QCOMPARE(snapshots.count(), 2);
    snapshot = snapshots.at(1).at(0).value<StatusSnapshot>();
    QCOMPARE(snapshot.state, SummaryState::Ok);
}

QTEST_MAIN(StatusPollerTests)
#include "StatusPollerTests.moc"
