#pragma once

#include <QDate>
#include <QDateTime>
#include <QMetaType>
#include <QProcess>
#include <QString>

#include <optional>

enum class SummaryState {
    Loading,
    Ok,
    Stale,
    Error,
    NeedsSetup,
};

struct StatusRecord {
    QString platform;
    QString state;
    QDate periodStart;
    QDate periodEnd;
    QString dataThrough = QStringLiteral("unavailable");
    QString costBasis = QStringLiteral("unavailable");
    bool hasSpend = false;
    QString spend;
    qint64 requests = -1;
    qint64 totalTokens = -1;
    QDateTime refreshedAt;
};

struct StatusParseResult {
    bool valid = false;
    SummaryState state = SummaryState::Error;
    StatusRecord record;
    QString message;
};

class StatusParser {
public:
    static StatusParseResult parse(
        const QByteArray &stdoutData,
        int exitCode,
        QProcess::ExitStatus exitStatus);
    static QString spendText(const StatusRecord &record);

private:
    static SummaryState stateFor(const QString &state);
};
