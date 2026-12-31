#pragma once

#include "StatusPoller.h"

#include <QLabel>
#include <QMainWindow>
#include <QTableWidget>

class SummaryWindow final : public QMainWindow {
    Q_OBJECT

public:
    explicit SummaryWindow(QWidget *parent = nullptr);

signals:
    void refreshRequested();

public slots:
    void updateSnapshot(const StatusSnapshot &snapshot);

private:
    QLabel *stateLabel_;
    QLabel *messageLabel_;
    QLabel *periodLabel_;
    QLabel *spendLabel_;
    QLabel *requestsLabel_;
    QLabel *tokensLabel_;
    QLabel *refreshedAtLabel_;
    QLabel *caveatLabel_;
    QTableWidget *table_;
};
