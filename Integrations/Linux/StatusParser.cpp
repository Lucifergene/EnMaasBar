#include "StatusParser.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>

namespace {

QDate requiredDate(const QJsonObject &object, const QString &key)
{
    const auto value = object.value(key);
    if (!value.isString()) {
        return {};
    }
    return QDate::fromString(value.toString(), Qt::ISODate);
}

std::optional<qint64> integerValue(const QJsonObject &object, const QString &key)
{
    const auto value = object.value(key);
    if (value.isUndefined() || value.isNull()) {
        return std::nullopt;
    }
    if (!value.isDouble()) {
        return std::nullopt;
    }
    const double number = value.toDouble();
    if (std::fpclassify(number) != FP_ZERO && std::trunc(number) != number) {
        return std::nullopt;
    }
    if (number < static_cast<double>(std::numeric_limits<qint64>::min())
        || number > static_cast<double>(std::numeric_limits<qint64>::max())) {
        return std::nullopt;
    }
    return static_cast<qint64>(number);
}

} // namespace

StatusParseResult StatusParser::parse(
    const QByteArray &stdoutData,
    int exitCode,
    QProcess::ExitStatus exitStatus)
{
    StatusParseResult result;

    if (exitCode == 2) {
        result.valid = true;
        result.state = SummaryState::NeedsSetup;
        result.message = QStringLiteral("Credentials missing or unsafe. Run: enmaas login --confirm-origin <https-origin>");
        return result;
    }
    if (exitCode != 0 || exitStatus != QProcess::NormalExit) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("The enmaas command failed. Next poll is scheduled.");
        return result;
    }

    QJsonParseError parseError{};
    const auto document = QJsonDocument::fromJson(stdoutData, &parseError);
    if (parseError.error != QJsonParseError::NoError || !document.isObject()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Invalid status JSON. Next poll is scheduled.");
        return result;
    }

    const auto object = document.object();
    const auto version = object.value(QStringLiteral("version"));
    if (!version.isDouble() || version.toInt() != 1) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Unsupported status JSON version. Next poll is scheduled.");
        return result;
    }

    const auto stateValue = object.value(QStringLiteral("state"));
    const auto refreshedAtValue = object.value(QStringLiteral("refreshedAt"));
    if (!stateValue.isString() || !refreshedAtValue.isString()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Incomplete status JSON. Next poll is scheduled.");
        return result;
    }

    StatusRecord record;
    record.state = stateValue.toString();
    record.refreshedAt = QDateTime::fromString(refreshedAtValue.toString(), Qt::ISODateWithMs);
    if (!record.refreshedAt.isValid()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Invalid refreshedAt timestamp. Next poll is scheduled.");
        return result;
    }

    const auto platform = object.value(QStringLiteral("platform"));
    if (platform.isString()) {
        record.platform = platform.toString();
    }

    const auto period = object.value(QStringLiteral("period"));
    if (period.isObject()) {
        const auto periodObject = period.toObject();
        record.periodStart = requiredDate(periodObject, QStringLiteral("start"));
        record.periodEnd = requiredDate(periodObject, QStringLiteral("end"));
        if (!record.periodStart.isValid() || !record.periodEnd.isValid()) {
            result.state = SummaryState::Error;
            result.message = QStringLiteral("Invalid status period. Next poll is scheduled.");
            return result;
        }
    } else if (!period.isUndefined() && !period.isNull()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Invalid status period. Next poll is scheduled.");
        return result;
    }

    const auto dataThrough = object.value(QStringLiteral("dataThrough"));
    if (dataThrough.isString()) {
        record.dataThrough = dataThrough.toString();
    } else if (!dataThrough.isUndefined() && !dataThrough.isNull()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Invalid data-through value. Next poll is scheduled.");
        return result;
    }

    const auto costBasis = object.value(QStringLiteral("costBasis"));
    if (costBasis.isString()) {
        record.costBasis = costBasis.toString();
    } else if (!costBasis.isUndefined() && !costBasis.isNull()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Invalid cost basis. Next poll is scheduled.");
        return result;
    }

    const auto spend = object.value(QStringLiteral("spendUSD"));
    if (spend.isString()) {
        bool numberOk = false;
        QLocale::c().toDouble(spend.toString(), &numberOk);
        if (!numberOk) {
            result.state = SummaryState::Error;
            result.message = QStringLiteral("Invalid spend value. Next poll is scheduled.");
            return result;
        }
        record.hasSpend = true;
        record.spend = spend.toString();
    } else if (!spend.isUndefined() && !spend.isNull()) {
        result.state = SummaryState::Error;
        result.message = QStringLiteral("Invalid spend value. Next poll is scheduled.");
        return result;
    }

    const auto requestValue = object.value(QStringLiteral("requests"));
    if (requestValue.isUndefined() || requestValue.isNull()) {
        record.requests = -1;
    } else {
        const auto requests = integerValue(object, QStringLiteral("requests"));
        if (!requests) {
            result.state = SummaryState::Error;
            result.message = QStringLiteral("Invalid request count. Next poll is scheduled.");
            return result;
        }
        record.requests = *requests;
    }

    const auto tokenValue = object.value(QStringLiteral("totalTokens"));
    if (tokenValue.isUndefined() || tokenValue.isNull()) {
        record.totalTokens = -1;
    } else {
        const auto totalTokens = integerValue(object, QStringLiteral("totalTokens"));
        if (!totalTokens) {
            result.state = SummaryState::Error;
            result.message = QStringLiteral("Invalid token count. Next poll is scheduled.");
            return result;
        }
        record.totalTokens = *totalTokens;
    }

    result.valid = true;
    result.record = record;
    result.state = stateFor(record.state);
    return result;
}

QString StatusParser::spendText(const StatusRecord &record)
{
    return record.hasSpend
        ? QStringLiteral("USD %1").arg(record.spend)
        : QStringLiteral("no data");
}

SummaryState StatusParser::stateFor(const QString &state)
{
    if (state == QStringLiteral("ready")) {
        return SummaryState::Ok;
    }
    if (state == QStringLiteral("error") || state == QStringLiteral("failed")) {
        return SummaryState::Error;
    }
    return SummaryState::Stale;
}
