#include <QCoreApplication>
#pragma once
#include <QObject>
#include "kernelmetrics.h"
#include <QHash>
#include <QVariantMap>
#include <QTimer>
#include <QProcess>
#include <QDBusArgument>
#include <QDBusVariant>
#include <QDBusServiceWatcher>
#include <QElapsedTimer>
struct Reading { QString id; QDBusVariant value; };
using Readings = QList<Reading>;
Q_DECLARE_METATYPE(Reading)
Q_DECLARE_METATYPE(Readings)
QDBusArgument &operator<<(QDBusArgument &, const Reading &);
const QDBusArgument &operator>>(const QDBusArgument &, Reading &);
class Telemetry : public QObject {
 Q_OBJECT
 Q_PROPERTY(QVariantMap values READ values NOTIFY changed)
 Q_PROPERTY(QVariantMap histories READ histories NOTIFY historyChanged)
 Q_PROPERTY(QVariantMap senses READ senses NOTIFY sensesChanged)
 Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
 Q_PROPERTY(QVariantList archive READ archive NOTIFY archiveChanged)
 Q_PROPERTY(QString archiveStatus READ archiveStatus NOTIFY archiveChanged)
 Q_PROPERTY(QString status READ status NOTIFY changed)
public:
 explicit Telemetry(QObject *parent=nullptr);
 ~Telemetry() override;
 QVariantMap values() const {return m_values;}
 QVariantMap histories() const {return m_history;}
 QVariantMap senses() const {return m_senses;}
 QString status() const {return m_status;}
 Q_INVOKABLE void setVisible(bool visible);
 QVariantList devices() const {return m_devices;}
 QVariantList archive() const {return m_archive;}
 QString archiveStatus() const {return m_archiveStatus;}
 Q_INVOKABLE void setPage(const QString &page);
 Q_INVOKABLE void clearArchive();
signals: void changed(); void historyChanged(); void sensesChanged(); void devicesChanged(); void archiveChanged();
private slots:
 void receive(const Readings &rows);
 void tick();
 void readSenses();
private:
 void request(); void discover();
 QStringList activeIds() const;
 QStringList providerIds() const;
 void sampleKernel();
 capsule::KernelMetrics kernel;
 QHash<QString,int> units;
 QStringList extraIds; QString page; bool catalogNeeded() const;
 QVariantList m_devices,m_archive;
 QString m_archiveStatus; qint64 lastArchive=0; int unsaved=0;
 void loadArchive(); void saveArchive(); void recordArchive(); void subscribe(bool enabled); void reset();
 QVariantMap m_values,m_history,m_senses;
 QHash<QString,qint64> timestamps;
 QElapsedTimer clock;
 QTimer sampleTimer,sensesTimer,deadline;
 QProcess reader;
 QDBusServiceWatcher watcher;
 QString m_status=QCoreApplication::translate("VigiaBackend", "Connecting…");
 bool visible=false, pending=false, subscribed=false, discovering=false;
 qint64 lastCatalog=-120000;
 QStringList subscribedIds;
 quint64 generation=0;
};
