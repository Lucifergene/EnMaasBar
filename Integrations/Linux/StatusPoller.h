#pragma once

#include "StatusParser.h"

#include <QDate>
#include <QObject>
#include <QProcess>
#include <QTimer>

#include <chrono>

struct StatusSnapshot {
    SummaryState state = SummaryState::Loading;
    QString message;
    QList<StatusRecord> records;
};
Q_DECLARE_METATYPE(StatusSnapshot)

class StatusPoller final : public QObject {
    Q_OBJECT

public:
    explicit StatusPoller(
        const QString &cliPath,
        QDate mtdDate,
        QObject *parent = nullptr);
    ~StatusPoller() override;

    std::chrono::milliseconds pollInterval() const;
    void setPollInterval(std::chrono::milliseconds interval);
    bool isPolling() const;

    void start();
    void refresh();

signals:
    void snapshotUpdated(const StatusSnapshot &snapshot);

private:
    struct Request {
        QString platform;
        QStringList arguments;
    };

    void startNext();
    void finishWithSnapshot(const StatusSnapshot &snapshot);

    QString cliPath_;
    QDate mtdDate_;
    QTimer timer_;
    QProcess process_;
    QList<Request> queue_;
    std::optional<Request> currentRequest_;
    QList<StatusRecord> records_;
    bool polling_ = false;
    bool sawError_ = false;
    std::chrono::milliseconds pollInterval_{std::chrono::minutes(5)};
};
