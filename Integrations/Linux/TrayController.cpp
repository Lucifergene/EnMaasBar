#include "TrayController.h"

#include <QCoreApplication>

namespace {

QString stateIconName(SummaryState state)
{
    switch (state) {
    case SummaryState::Ok:
        return QStringLiteral("enmaas-companion-ok");
    case SummaryState::Stale:
    case SummaryState::Loading:
        return QStringLiteral("enmaas-companion-stale");
    case SummaryState::Error:
    case SummaryState::NeedsSetup:
        return QStringLiteral("enmaas-companion-error");
    }
    return QStringLiteral("enmaas-companion-stale");
}

} // namespace

TrayController::TrayController(
    StatusPoller &poller,
    SummaryWindow &window,
    QObject *parent)
    : QObject(parent)
    , poller_(poller)
    , window_(window)
    , showAction_(new QAction(tr("Show summary"), &menu_))
    , refreshAction_(new QAction(tr("Refresh"), &menu_))
    , quitAction_(new QAction(tr("Quit"), &menu_))
{
    menu_.addAction(showAction_);
    menu_.addAction(refreshAction_);
    menu_.addSeparator();
    menu_.addAction(quitAction_);

    trayIcon_.setContextMenu(&menu_);
    trayIcon_.setIcon(iconForState(SummaryState::Loading));
    trayIcon_.setToolTip(
        QStringLiteral("EnMaaS Companion — refreshing MTD spend; data through pending"));

    connect(showAction_, &QAction::triggered, &window_, &QWidget::showNormal);
    connect(
        refreshAction_,
        &QAction::triggered,
        &poller_,
        &StatusPoller::refresh);
    connect(quitAction_, &QAction::triggered, qApp, &QCoreApplication::quit);
    connect(
        &trayIcon_,
        &QSystemTrayIcon::activated,
        this,
        [this](QSystemTrayIcon::ActivationReason reason) {
            if (reason == QSystemTrayIcon::Trigger
                || reason == QSystemTrayIcon::DoubleClick) {
                window_.showNormal();
                window_.raise();
                window_.activateWindow();
            }
        });
    connect(
        &poller_,
        &StatusPoller::snapshotUpdated,
        this,
        &TrayController::handleSnapshot);

    if (QSystemTrayIcon::isSystemTrayAvailable()) {
        trayIcon_.show();
    } else {
        window_.show();
    }
}

void TrayController::handleSnapshot(const StatusSnapshot &snapshot)
{
    trayIcon_.setIcon(iconForState(snapshot.state));
    trayIcon_.setToolTip(tooltipForSnapshot(snapshot));
    if (!QSystemTrayIcon::isSystemTrayAvailable()) {
        window_.show();
    }
}

QIcon TrayController::iconForState(SummaryState state) const
{
    return QIcon(QStringLiteral(":/icons/%1.png").arg(stateIconName(state)));
}

QString TrayController::tooltipForSnapshot(const StatusSnapshot &snapshot) const
{
    if (snapshot.state == SummaryState::NeedsSetup) {
        return QStringLiteral("EnMaaS Companion — credentials setup required; run enmaas login --confirm-origin <https-origin>");
    }
    if (snapshot.state == SummaryState::Error) {
        return QStringLiteral("EnMaaS Companion — error; next poll scheduled");
    }
    if (snapshot.records.isEmpty()) {
        return QStringLiteral("EnMaaS Companion — no data yet");
    }

    const auto &primary = snapshot.records.at(0);
    const QString statePrefix = snapshot.state == SummaryState::Ok
        ? QStringLiteral("")
        : QStringLiteral(" (stale)");
    return QStringLiteral("EnMaaS Companion — MTD spend %1%2; data through %3")
        .arg(StatusParser::spendText(primary), statePrefix, primary.dataThrough);
}
