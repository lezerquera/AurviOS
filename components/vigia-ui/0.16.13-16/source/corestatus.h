#pragma once
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantMap>
#include <QJsonObject>
class CoreStatus : public QObject {
 Q_OBJECT
 Q_PROPERTY(QVariantMap snapshot READ snapshot NOTIFY changed)
 Q_PROPERTY(QString status READ status NOTIFY changed)
 Q_PROPERTY(QVariantMap diagnosticTargets READ diagnosticTargets NOTIFY changed)
 Q_PROPERTY(QString diagnosticStatus READ diagnosticStatus NOTIFY diagnosticChanged)
 Q_PROPERTY(bool openingDiagnostic READ openingDiagnostic NOTIFY diagnosticChanged)
public:
 explicit CoreStatus(QObject *parent=nullptr);
 QVariantMap snapshot() const {return data;}
 QString status() const {return message;}
 void setVisible(bool enabled);
 Q_INVOKABLE void refresh();
 Q_INVOKABLE void openDiagnostic(const QString &incident, const QString &episode, const QString &unit, const QString &revision);
 QVariantMap diagnosticTargets() const {return targets;}
 QString diagnosticStatus() const {return diagnosticMessage;}
 bool openingDiagnostic() const {return opener.state()!=QProcess::NotRunning;}
 static QVariantMap matchDiagnosticTargets(const QJsonObject &vigia, const QJsonObject &report);
signals:
 void changed();
 void diagnosticChanged();
private:
 QProcess child, opener;
 QTimer timer, deadline, openerDeadline;
 QVariantMap data, targets;
 QString diagnosticMessage;
 QString message=QStringLiteral("Consultando Core…"); bool active=false, reading=false;
 void fail(const QString &reason); void start(const QString &arg);
};
