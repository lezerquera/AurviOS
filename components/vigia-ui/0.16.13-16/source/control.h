#pragma once
#include <QObject>
#include <QString>
#include <QVariantList>
class Control : public QObject {
 Q_OBJECT
 Q_PROPERTY(QVariantList mounts READ mounts NOTIFY changed)
public:
 using QObject::QObject;
 QVariantList mounts() const;
 Q_INVOKABLE void refresh(){emit changed();}
 Q_INVOKABLE QString exportReport(const QVariantMap &values, const QVariantMap &senses);
 Q_INVOKABLE QString signalProcess(int pid, const QString &start, bool force);
signals: void changed();
};
