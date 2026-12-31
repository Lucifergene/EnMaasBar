#pragma once

#include "StatusPoller.h"
#include "SummaryWindow.h"

#include <QAction>
#include <QMenu>
#include <QObject>
#include <QSystemTrayIcon>

class TrayController final : public QObject {
    Q_OBJECT

public:
    TrayController(StatusPoller &poller, SummaryWindow &window, QObject *parent = nullptr);

private slots:
    void handleSnapshot(const StatusSnapshot &snapshot);

private:
    QIcon iconForState(SummaryState state) const;
    QString tooltipForSnapshot(const StatusSnapshot &snapshot) const;

    StatusPoller &poller_;
    SummaryWindow &window_;
    QMenu menu_;
    QAction *showAction_;
    QAction *refreshAction_;
    QAction *quitAction_;
    QSystemTrayIcon trayIcon_;
};
