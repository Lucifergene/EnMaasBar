#include "StatusPoller.h"

namespace {

QString stateMessage(SummaryState state, const QString &rawState)
{
    switch (state) {
    case SummaryState::Ok:
        return QStringLiteral("Ready");
    case SummaryState::Stale:
        return QStringLiteral("Stale data: %1").arg(rawState);
    case SummaryState::Error:
        return QStringLiteral("Error: %1").arg(rawState);
    case SummaryState::NeedsSetup:
        return QStringLiteral("Credentials needed. Run: enmaas login --confirm-origin <https-origin>");
    case SummaryState::Loading:
        return QStringLiteral("Refreshing");
    }
    return QStringLiteral("Unknown state");
}

} // namespace

StatusPoller::StatusPoller(
    const QString &cliPath,
    QDate mtdDate,
    QObject *parent)
    : QObject(parent)
    , cliPath_(cliPath)
    , mtdDate_(mtdDate)
{
    timer_.setSingleShot(true);
    timer_.setInterval(pollInterval_);
    connect(&timer_, &QTimer::timeout, this, &StatusPoller::refresh);

    connect(
        &process_,
        &QProcess::finished,
        this,
        [this](int exitCode, QProcess::ExitStatus exitStatus) {
            const auto parsed = StatusParser::parse(
                process_.readAllStandardOutput(), exitCode, exitStatus);

            if (parsed.state == SummaryState::NeedsSetup) {
                records_.clear();
                polling_ = false;
                currentRequest_.reset();
                queue_.clear();
                finishWithSnapshot({SummaryState::NeedsSetup, parsed.message, {}});
                return;
            }

            if (!parsed.valid) {
                sawError_ = true;
                if (currentRequest_->platform == QStringLiteral("enmaas")) {
                    records_.clear();
                    polling_ = false;
                    currentRequest_.reset();
                    queue_.clear();
                    finishWithSnapshot({SummaryState::Error, parsed.message, {}});
                    return;
                }

                StatusRecord failedRecord;
                failedRecord.platform = currentRequest_->platform;
                failedRecord.state = QStringLiteral("failed");
                records_.append(failedRecord);
            } else {
                auto record = parsed.record;
                if (record.platform.isEmpty()) {
                    record.platform = currentRequest_->platform;
                }
                records_.append(record);
            }

            currentRequest_.reset();
            startNext();
        });

    connect(
        &process_,
        &QProcess::errorOccurred,
        this,
        [this](QProcess::ProcessError error) {
            if (error != QProcess::FailedToStart) {
                return;
            }
            records_.clear();
            polling_ = false;
            currentRequest_.reset();
            queue_.clear();
            finishWithSnapshot(
                {SummaryState::Error,
                 QStringLiteral("The enmaas CLI could not start. Check ENMAAS_CLI or PATH."),
                 {}});
        });
}

StatusPoller::~StatusPoller()
{
    timer_.stop();
    if (process_.state() != QProcess::NotRunning) {
        process_.kill();
        process_.waitForFinished(100);
    }
}

std::chrono::milliseconds StatusPoller::pollInterval() const
{
    return pollInterval_;
}

void StatusPoller::setPollInterval(std::chrono::milliseconds interval)
{
    if (interval > std::chrono::milliseconds::zero()) {
        pollInterval_ = interval;
        timer_.setInterval(pollInterval_);
    }
}

bool StatusPoller::isPolling() const
{
    return polling_;
}

void StatusPoller::start()
{
    refresh();
}

void StatusPoller::refresh()
{
    if (polling_) {
        return;
    }

    timer_.stop();
    records_.clear();
    sawError_ = false;
    polling_ = true;
    currentRequest_.reset();

    const auto monthStart = QDate(mtdDate_.year(), mtdDate_.month(), 1);
    queue_ = {
        {QStringLiteral("enmaas"),
         {QStringLiteral("status"),
          QStringLiteral("--json"),
          QStringLiteral("--start"),
          monthStart.toString(Qt::ISODate),
          QStringLiteral("--end"),
          mtdDate_.toString(Qt::ISODate),
          QStringLiteral("--platform"),
          QStringLiteral("enmaas")}},
        {QStringLiteral("cursor"),
         {QStringLiteral("status"), QStringLiteral("--json"), QStringLiteral("--platform"), QStringLiteral("cursor")}},
        {QStringLiteral("openai"),
         {QStringLiteral("status"), QStringLiteral("--json"), QStringLiteral("--platform"), QStringLiteral("openai")}},
        {QStringLiteral("chatgpt-enterprise"),
         {QStringLiteral("status"), QStringLiteral("--json"), QStringLiteral("--platform"), QStringLiteral("chatgpt-enterprise")}},
        {QStringLiteral("openai-cyber"),
         {QStringLiteral("status"), QStringLiteral("--json"), QStringLiteral("--platform"), QStringLiteral("openai-cyber")}},
        {QStringLiteral("anthropic"),
         {QStringLiteral("status"), QStringLiteral("--json"), QStringLiteral("--platform"), QStringLiteral("anthropic")}},
    };
    startNext();
}

void StatusPoller::startNext()
{
    if (queue_.isEmpty()) {
        polling_ = false;

        if (records_.isEmpty()) {
            finishWithSnapshot(
                {SummaryState::Error, QStringLiteral("No status data was returned"), {}});
            return;
        }

        const auto &primary = records_.at(0);
        const auto state = sawError_
            ? SummaryState::Error
            : (primary.state == QStringLiteral("ready") ? SummaryState::Ok : SummaryState::Stale);
        finishWithSnapshot({state, stateMessage(state, primary.state), records_});
        return;
    }

    currentRequest_ = queue_.takeFirst();
    if (cliPath_.isEmpty()) {
        polling_ = false;
        currentRequest_.reset();
        queue_.clear();
        finishWithSnapshot(
            {SummaryState::Error,
             QStringLiteral("The enmaas CLI was not found. Set ENMAAS_CLI or install it on PATH."),
             {}});
        return;
    }

    process_.start(cliPath_, currentRequest_->arguments);
    process_.closeWriteChannel();
}

void StatusPoller::finishWithSnapshot(const StatusSnapshot &snapshot)
{
    emit snapshotUpdated(snapshot);
    timer_.start(pollInterval_);
}
