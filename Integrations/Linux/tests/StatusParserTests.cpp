#include <QTest>
#include <QTimeZone>

#include "StatusParser.h"

class StatusParserTests final : public QObject {
    Q_OBJECT

private slots:
    void parsesVersionedStatusAndIgnoresUnknownFields();
    void nullOrMissingSpendRendersNoDataNeverZero();
    void missingOptionalCountsRenderNoData();
    void exitCodeTwoMeansCredentialsSetup();
    void invalidVersionOrJsonMeansError();
};

void StatusParserTests::parsesVersionedStatusAndIgnoresUnknownFields()
{
    const QByteArray json = R"({
        "version": 1,
        "unknownFutureField": {"nested": true},
        "state": "ready",
        "period": {"start": "2026-12-01", "end": "2026-12-31"},
        "dataThrough": "2026-12-30",
        "costBasis": "estimate",
        "spendUSD": "12.34",
        "requests": 7,
        "totalTokens": 890,
        "refreshedAt": "2026-12-31T12:00:00Z"
    })";

    const auto parsed = StatusParser::parse(json, 0, QProcess::NormalExit);

    QVERIFY(parsed.valid);
    QCOMPARE(parsed.state, SummaryState::Ok);
    QCOMPARE(parsed.record.state, QStringLiteral("ready"));
    QCOMPARE(parsed.record.periodStart, QDate(2026, 12, 1));
    QCOMPARE(parsed.record.periodEnd, QDate(2026, 12, 31));
    QCOMPARE(parsed.record.dataThrough, QStringLiteral("2026-12-30"));
    QVERIFY(parsed.record.hasSpend);
    QCOMPARE(parsed.record.spend, QStringLiteral("12.34"));
    QCOMPARE(parsed.record.requests, qlonglong(7));
    QCOMPARE(parsed.record.totalTokens, qlonglong(890));
    QCOMPARE(parsed.record.refreshedAt,
              QDateTime(QDate(2026, 12, 31), QTime(12, 0), Qt::UTC));
}

void StatusParserTests::nullOrMissingSpendRendersNoDataNeverZero()
{
    const QByteArray nullSpend = R"({
        "version": 1,
        "state": "ready",
        "period": {"start": "2026-12-01", "end": "2026-12-31"},
        "dataThrough": null,
        "costBasis": "estimate",
        "spendUSD": null,
        "requests": 12,
        "totalTokens": 250,
        "refreshedAt": "2026-12-31T12:00:00Z"
    })";
    auto parsed = StatusParser::parse(nullSpend, 0, QProcess::NormalExit);
    QVERIFY(parsed.valid);
    QVERIFY(!parsed.record.hasSpend);
    QCOMPARE(StatusParser::spendText(parsed.record), QStringLiteral("no data"));
    QCOMPARE(parsed.record.dataThrough, QStringLiteral("unavailable"));

    const QByteArray missingSpend = R"({
        "version": 1,
        "state": "partial",
        "period": {"start": "2026-12-01", "end": "2026-12-31"},
        "requests": 12,
        "totalTokens": 250,
        "refreshedAt": "2026-12-31T12:00:00Z"
    })";
    parsed = StatusParser::parse(missingSpend, 0, QProcess::NormalExit);
    QVERIFY(parsed.valid);
    QVERIFY(!parsed.record.hasSpend);
    QCOMPARE(StatusParser::spendText(parsed.record), QStringLiteral("no data"));
    QCOMPARE(parsed.state, SummaryState::Stale);
}

void StatusParserTests::exitCodeTwoMeansCredentialsSetup()
{
    const auto parsed = StatusParser::parse(
        QByteArray(), 2, QProcess::NormalExit);

    QVERIFY(parsed.valid);
    QCOMPARE(parsed.state, SummaryState::NeedsSetup);
    QVERIFY(parsed.message.contains(QStringLiteral("enmaas login")));
}

void StatusParserTests::missingOptionalCountsRenderNoData()
{
    const QByteArray json = R"({
        "version": 1,
        "platform": "openai",
        "state": "ready",
        "dataThrough": "2026-12-30",
        "costBasis": "reported_usage_charges",
        "spendUSD": null,
        "requests": null,
        "totalTokens": null,
        "refreshedAt": "2026-12-31T12:00:00Z"
    })";

    const auto parsed = StatusParser::parse(json, 0, QProcess::NormalExit);

    QVERIFY(parsed.valid);
    QCOMPARE(parsed.record.requests, qlonglong(-1));
    QCOMPARE(parsed.record.totalTokens, qlonglong(-1));
}

void StatusParserTests::invalidVersionOrJsonMeansError()
{
    auto parsed = StatusParser::parse(
        QByteArray("{\"version\":2}"), 0, QProcess::NormalExit);
    QVERIFY(!parsed.valid);
    QCOMPARE(parsed.state, SummaryState::Error);

    parsed = StatusParser::parse(QByteArray("{not json"), 0, QProcess::NormalExit);
    QVERIFY(!parsed.valid);
    QCOMPARE(parsed.state, SummaryState::Error);
}

QTEST_MAIN(StatusParserTests)
#include "StatusParserTests.moc"
