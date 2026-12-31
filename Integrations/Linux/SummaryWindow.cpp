#include "SummaryWindow.h"

#include <QGridLayout>
#include <QHBoxLayout>
#include <QHeaderView>
#include <QPushButton>
#include <QVBoxLayout>
#include <QWidget>

namespace {

QString displayPlatform(const QString &platform)
{
    if (platform == QStringLiteral("enmaas")) {
        return QStringLiteral("EnMaaS");
    }
    if (platform == QStringLiteral("cursor")) {
        return QStringLiteral("Cursor");
    }
    if (platform == QStringLiteral("openai")) {
        return QStringLiteral("OpenAI");
    }
    if (platform == QStringLiteral("chatgpt-enterprise")) {
        return QStringLiteral("ChatGPT Enterprise");
    }
    if (platform == QStringLiteral("openai-cyber")) {
        return QStringLiteral("OpenAI Cyber");
    }
    if (platform == QStringLiteral("anthropic")) {
        return QStringLiteral("Anthropic");
    }
    return platform;
}

QString countText(qint64 value)
{
    return value >= 0 ? QString::number(value) : QStringLiteral("no data");
}

QString periodText(const StatusRecord &record)
{
    if (!record.periodStart.isValid() || !record.periodEnd.isValid()) {
        return QStringLiteral("unavailable");
    }
    return QStringLiteral("%1 to %2")
        .arg(record.periodStart.toString(Qt::ISODate),
             record.periodEnd.toString(Qt::ISODate));
}

QString stateText(SummaryState state)
{
    switch (state) {
    case SummaryState::Loading:
        return QStringLiteral("Refreshing");
    case SummaryState::Ok:
        return QStringLiteral("Ready");
    case SummaryState::Stale:
        return QStringLiteral("Stale");
    case SummaryState::Error:
        return QStringLiteral("Error");
    case SummaryState::NeedsSetup:
        return QStringLiteral("Credentials setup");
    }
    return QStringLiteral("Unknown");
}

void addField(QGridLayout *layout, int row, const QString &name, QLabel *value)
{
    layout->addWidget(new QLabel(name, layout->parentWidget()), row, 0);
    layout->addWidget(value, row, 1);
}

} // namespace

SummaryWindow::SummaryWindow(QWidget *parent)
    : QMainWindow(parent)
    , stateLabel_(new QLabel(stateText(SummaryState::Loading), this))
    , messageLabel_(new QLabel(QStringLiteral("Waiting for the first status"), this))
    , periodLabel_(new QLabel(QStringLiteral("unavailable"), this))
    , spendLabel_(new QLabel(QStringLiteral("no data"), this))
    , requestsLabel_(new QLabel(QStringLiteral("no data"), this))
    , tokensLabel_(new QLabel(QStringLiteral("no data"), this))
    , refreshedAtLabel_(new QLabel(QStringLiteral("unavailable"), this))
    , caveatLabel_(
          new QLabel(QStringLiteral("Estimates and provider-reported charges; not billed cost."), this))
    , table_(new QTableWidget(this))
{
    setWindowTitle(tr("EnMaaS Companion"));
    resize(920, 480);

    auto *root = new QWidget(this);
    auto *layout = new QVBoxLayout(root);
    stateLabel_->setStyleSheet(QStringLiteral("font-weight: bold;"));
    layout->addWidget(stateLabel_);
    layout->addWidget(messageLabel_);

    auto *fields = new QGridLayout;
    addField(fields, 0, tr("Period:"), periodLabel_);
    addField(fields, 1, tr("MTD spend:"), spendLabel_);
    addField(fields, 2, tr("Requests:"), requestsLabel_);
    addField(fields, 3, tr("Tokens:"), tokensLabel_);
    addField(fields, 4, tr("Refreshed at:"), refreshedAtLabel_);
    layout->addLayout(fields);

    table_->setColumnCount(8);
    table_->setHorizontalHeaderLabels(
        {tr("Platform"),
         tr("State"),
         tr("Period"),
         tr("Spend"),
         tr("Requests"),
         tr("Tokens"),
         tr("Data through"),
         tr("Cost basis")});
    table_->horizontalHeader()->setStretchLastSection(true);
    table_->setEditTriggers(QAbstractItemView::NoEditTriggers);
    table_->setSelectionBehavior(QAbstractItemView::SelectRows);
    layout->addWidget(table_, 1);
    layout->addWidget(caveatLabel_);

    auto *buttons = new QHBoxLayout;
    auto *refreshButton = new QPushButton(tr("Refresh"), this);
    auto *closeButton = new QPushButton(tr("Close"), this);
    buttons->addWidget(refreshButton);
    buttons->addStretch(1);
    buttons->addWidget(closeButton);
    layout->addLayout(buttons);

    connect(refreshButton, &QPushButton::clicked, this, &SummaryWindow::refreshRequested);
    connect(closeButton, &QPushButton::clicked, this, &QWidget::close);
    setCentralWidget(root);
    updateSnapshot({SummaryState::Loading, QStringLiteral("Refreshing"), {}});
}

void SummaryWindow::updateSnapshot(const StatusSnapshot &snapshot)
{
    stateLabel_->setText(stateText(snapshot.state));
    messageLabel_->setText(snapshot.message);

    const bool hasPrimary = !snapshot.records.isEmpty();
    const StatusRecord primary = hasPrimary ? snapshot.records.at(0) : StatusRecord{};
    periodLabel_->setText(hasPrimary ? periodText(primary) : QStringLiteral("unavailable"));
    spendLabel_->setText(StatusParser::spendText(primary));
    requestsLabel_->setText(countText(primary.requests));
    tokensLabel_->setText(countText(primary.totalTokens));
    refreshedAtLabel_->setText(
        primary.refreshedAt.isValid()
            ? primary.refreshedAt.toUTC().toString(Qt::ISODate)
            : QStringLiteral("unavailable"));

    table_->setRowCount(snapshot.records.size());
    for (int row = 0; row < snapshot.records.size(); ++row) {
        const auto &record = snapshot.records.at(row);
        const QStringList values = {
            displayPlatform(record.platform),
            record.state,
            periodText(record),
            StatusParser::spendText(record),
            countText(record.requests),
            countText(record.totalTokens),
            record.dataThrough,
            record.costBasis,
        };
        for (int column = 0; column < values.size(); ++column) {
            table_->setItem(row, column, new QTableWidgetItem(values.at(column)));
        }
    }
}
