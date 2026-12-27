#include <QCoreApplication>
#include "telemetry.h"
#include "labflags.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <cmath>
#include <QRegularExpression>
#include <algorithm>
#include <QDebug>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QDir>
#include <QSaveFile>
#include <QStandardPaths>
#include <QMetaType>
namespace {
const QString service="org.kde.ksystemstats1", path="/org/kde/ksystemstats1";
const QStringList ids={"cpu/all/usage","cpu/all/name","gpu/all/usage","memory/physical/usedPercent","memory/physical/used","memory/physical/total","disk/root/usedPercent","disk/root/used","disk/root/total","gpu/all/usedVram","gpu/all/totalVram","network/all/download","network/all/upload"};
int expectedUnit(const QString &k){
 const auto tail=k.section('/',-1);
 if(tail=="usage"||tail=="signal"||tail.endsWith("Percent")||k.startsWith("pressure/"))return 1002;
 if(tail=="read"||tail=="write"||tail=="download"||tail=="upload")return 200;
 if(tail=="frequency"||tail.endsWith("Frequency"))return 302;
 if(tail=="temperature")return 1000;
 if(QRegularExpression("^fan[0-9]+$").match(tail).hasMatch())return 1004;
 if(tail=="power")return 700;
 if(QStringList{"used","total","free","cache","buffer","application","usedVram","totalVram","totalDownload","totalUpload"}.contains(tail))return 100;
 if(tail=="coreCount")return -1;
 return -999;
}
const QStringList series={ids[0],ids[2],ids[3],ids[6]};
QDBusMessage message(const QString &method,const QStringList &keys){auto m=QDBusMessage::createMethodCall(service,path,service,method);m<<keys;return m;}
}
QDBusArgument &operator<<(QDBusArgument &a,const Reading &r){a.beginStructure();a<<r.id<<r.value;a.endStructure();return a;}
const QDBusArgument &operator>>(const QDBusArgument &a,Reading &r){a.beginStructure();a>>r.id>>r.value;a.endStructure();return a;}
Telemetry::Telemetry(QObject *parent):QObject(parent),watcher(service,QDBusConnection::sessionBus(),QDBusServiceWatcher::WatchForOwnerChange){
 qDBusRegisterMetaType<Reading>();qDBusRegisterMetaType<Readings>();clock.start();
 QDBusConnection::sessionBus().connect(service,path,service,"newSensorData",this,SLOT(receive(Readings)));
 connect(&watcher,&QDBusServiceWatcher::serviceOwnerChanged,this,[this](const QString&,const QString&,const QString &owner){reset();if(visible&&!owner.isEmpty()){subscribe(true);request();if(catalogNeeded())discover();}});
 connect(&sampleTimer,&QTimer::timeout,this,&Telemetry::tick);
 connect(&sensesTimer,&QTimer::timeout,this,[this](){readSenses();if(catalogNeeded() && clock.elapsed()-lastCatalog>=120000)discover();});
 deadline.setSingleShot(true);connect(&deadline,&QTimer::timeout,&reader,&QProcess::kill);
 connect(&reader,&QProcess::finished,this,[this](int code,QProcess::ExitStatus status){deadline.stop();m_senses.clear();if(visible&&code==0&&status==QProcess::NormalExit){auto doc=QJsonDocument::fromJson(reader.readAllStandardOutput());auto root=doc.object();if(root.value("version").toInt()==1){auto obs=root.value("observations").toObject();QVariantMap coverage;for(auto it=obs.constBegin();it!=obs.constEnd();++it){auto o=it.value().toObject();auto q=o.value("quality").toString();if(o.value("freshness").toString()=="FRESH"&&(q=="KNOWN"||q=="PARTIAL"))coverage[it.key()]=q;}m_senses["coverage"]=coverage;auto valid=[&](const QString &key){auto o=obs.value(key).toObject();auto q=o.value("quality").toString();return o.value("freshness").toString()=="FRESH"&&(q=="KNOWN"||q=="PARTIAL")?o.value("value").toObject():QJsonObject{};};auto sensors=valid("temperature").value("sensors").toArray();m_senses["temperatures"]=sensors.toVariantList();for(auto v:sensors){auto o=v.toObject();auto cat=o.value("category").toString();auto c=o.value("celsius");if((cat=="CPU"||cat=="GPU")&&o.value("quality").toString()=="KNOWN"&&c.isDouble()){double n=c.toDouble();if(!m_senses.contains(cat)||n>m_senses.value(cat).toDouble())m_senses[cat]=n;}}auto net=valid("network.state").value("state").toString();if(!net.isEmpty())m_senses["network"]=net; m_senses["connectivity"]=valid("network.connectivity").toVariantMap(); m_senses["storage"]=valid("device.storage").toVariantMap();}}reader.readAllStandardOutput();reader.readAllStandardError();emit sensesChanged();});
 connect(&reader,&QProcess::errorOccurred,this,[this](QProcess::ProcessError){deadline.stop();m_senses.clear();emit sensesChanged();});
 if(!lab::off("CAPSULE_VIGIA_NO_HISTORY"))loadArchive();
}
Telemetry::~Telemetry(){saveArchive();subscribe(false);if(reader.state()!=QProcess::NotRunning){reader.kill();reader.waitForFinished(100);}}
void Telemetry::reset(){++generation;pending=false;discovering=false;lastCatalog=-120000;subscribed=false;subscribedIds.clear();m_values.clear();timestamps.clear();units.clear();kernel.reset();m_history.clear();m_status=QCoreApplication::translate("VigiaBackend", "No telemetry");emit changed();emit historyChanged();}
void Telemetry::subscribe(bool enabled){if(lab::off("CAPSULE_VIGIA_NO_DBUS")||enabled==subscribed)return;
 if(enabled)subscribedIds=providerIds();
 if(!subscribedIds.isEmpty())QDBusConnection::sessionBus().asyncCall(message(enabled?"subscribe":"unsubscribe",subscribedIds),3000);
 subscribed=enabled;if(!enabled)subscribedIds.clear();}
void Telemetry::request(){if(lab::off("CAPSULE_VIGIA_NO_DBUS")||pending||!visible||units.isEmpty())return;pending=true;auto gen=generation;auto *w=new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message("sensorData",providerIds()),3000),this);connect(w,&QDBusPendingCallWatcher::finished,this,[this,gen](QDBusPendingCallWatcher *w){QDBusPendingReply<Readings> reply=*w;w->deleteLater();if(gen!=generation)return;pending=false;if(reply.isError()){m_status=m_values.contains(ids[0])?QCoreApplication::translate("VigiaBackend", "Local telemetry · D-Bus unavailable"):QCoreApplication::translate("VigiaBackend", "Telemetry unavailable");emit changed();return;}receive(reply.value());});}
void Telemetry::receive(const Readings &rows){if(!visible||lab::off("CAPSULE_VIGIA_NO_DBUS"))return;const auto keys=activeIds();for(const auto &r:rows){if(!keys.contains(r.id)||capsule::KernelMetrics::owns(r.id.toStdString()))continue;auto v=r.value.variant();if(r.id==ids[1]||r.id.endsWith("/name")||r.id.endsWith("/network")){if(v.isValid()&&!v.toString().isEmpty()){m_values[r.id]=v.toString();timestamps[r.id]=clock.elapsed();}continue;}const int expected=expectedUnit(r.id);if(expected==-999||!units.contains(r.id)||units.value(r.id)!=expected){m_values.remove(r.id);timestamps.remove(r.id);continue;}bool ok=false;double n=v.toDouble(&ok);if(!ok||!std::isfinite(n)||n<0||(expected==1002&&n>100)){m_values.remove(r.id);timestamps.remove(r.id);continue;}m_values[r.id]=n;timestamps[r.id]=clock.elapsed();}// Publish numerical updates only on the bounded sample timer.
 m_status=m_values.contains(ids[0])?QCoreApplication::translate("VigiaBackend", "Telemetry active"):QCoreApplication::translate("VigiaBackend", "Waiting for data");}
void Telemetry::sampleKernel(){
 if(lab::off("CAPSULE_VIGIA_NO_KERNEL"))return;
 for(auto it=m_values.begin();it!=m_values.end();){if(capsule::KernelMetrics::owns(it.key().toStdString())){timestamps.remove(it.key());it=m_values.erase(it);}else ++it;}
 QElapsedTimer duration;duration.start();const auto result=kernel.sample();if(lab::trace()&&duration.elapsed()>100)qWarning()<<"lab slow kernel sample (ms)"<<duration.elapsed();for(const auto &entry:result){const auto k=QString::fromStdString(entry.first);m_values[k]=entry.second;timestamps[k]=clock.elapsed();}
 // Reject impossible capacity pairs without replacing them with zeros.
 const auto keys=m_values.keys();for(const auto &k:keys){if(!k.endsWith("/used")&&!k.endsWith("/usedVram"))continue;const auto total=k.endsWith("/usedVram")?QString(k).replace("/usedVram","/totalVram"):QString(k).replace("/used","/total");if(m_values.contains(total)&&m_values.value(k).toDouble()>m_values.value(total).toDouble()){m_values.remove(k);timestamps.remove(k);const auto pct=QString(k).replace("/used","/usedPercent");m_values.remove(pct);timestamps.remove(pct);}}
}
void Telemetry::tick(){if(!visible)return;sampleKernel();bool stale=false;for(const auto &id:timestamps.keys()){if(timestamps.contains(id)&&clock.elapsed()-timestamps.value(id)>6000){m_values.remove(id);timestamps.remove(id);stale=true;}}if(!lab::off("CAPSULE_VIGIA_NO_HISTORY"))for(const auto &id:series){auto list=m_history.value(id).toList();list.append(m_values.value(id,-1));while(list.size()>31)list.removeFirst();m_history[id]=list;}if(!m_values.contains(ids[0])){m_status=QCoreApplication::translate("VigiaBackend", "Waiting for data");request();}else {m_status=m_values.contains(ids[2])?QCoreApplication::translate("VigiaBackend", "Telemetry active"):QCoreApplication::translate("VigiaBackend", "Local telemetry · no GPU data");if(stale || (!m_values.contains(ids[2]) && clock.elapsed()%10000<2000))request();}if(!lab::off("CAPSULE_VIGIA_NO_HISTORY"))recordArchive();emit changed();if(!lab::off("CAPSULE_VIGIA_NO_HISTORY"))emit historyChanged();}
void Telemetry::readSenses(){if(lab::off("CAPSULE_VIGIA_NO_SENSES")||!visible||reader.state()!=QProcess::NotRunning)return;reader.start("/usr/bin/python3",{"-I","-B","/usr/lib/capsule/capsule_senses.py","--read"});deadline.start(4000);}
void Telemetry::setVisible(bool value){if(visible==value)return;visible=value;if(!value){saveArchive();subscribe(false);reset();m_history.clear();m_senses.clear();sampleTimer.stop();sensesTimer.stop();deadline.stop();if(reader.state()!=QProcess::NotRunning)reader.kill();}else{sampleKernel();subscribe(true);request();if(catalogNeeded())discover();readSenses();sampleTimer.start(2000);sensesTimer.start(20000);}emit changed();emit sensesChanged();if(lab::trace())qInfo()<<"lab telemetry active"<<visible;}

QStringList Telemetry::activeIds() const { auto keys=ids; keys.append(extraIds);keys.removeDuplicates();return keys; }
QStringList Telemetry::providerIds() const {auto keys=activeIds();keys.removeIf([](const QString &k){return capsule::KernelMetrics::owns(k.toStdString());});return keys;}
bool Telemetry::catalogNeeded() const {return true;}
void Telemetry::setPage(const QString &next){
 if(page==next)return;
 if(visible)subscribe(false);
 ++generation;pending=false;
 for(const auto &key:extraIds)if(!ids.contains(key)&&!capsule::KernelMetrics::owns(key.toStdString())){m_values.remove(key);timestamps.remove(key);}
 page=next;extraIds.clear();m_devices.clear();discovering=false;emit devicesChanged();
 if(page=="Recursos") extraIds=QStringList{"cpu/all/averageFrequency","cpu/all/coreCount","memory/physical/free","memory/physical/cache","memory/physical/buffer","memory/physical/application","memory/swap/used","memory/swap/total","memory/swap/usedPercent","pressure/cpu/some10Sec","pressure/memory/some10Sec","pressure/io/some10Sec"};
 if(page=="Vigía del sistema")extraIds=QStringList{"cpu/all/averageFrequency","disk/all/read","disk/all/write","pressure/cpu/some10Sec","pressure/memory/some10Sec","pressure/io/some10Sec"};
 if(page=="Almacenamiento")extraIds=QStringList{"disk/all/read","disk/all/write"};
 if(page=="Red")extraIds=QStringList{"network/all/totalDownload","network/all/totalUpload"};
 if(visible){subscribe(true);request();if(catalogNeeded())discover();}emit changed();
}
void Telemetry::discover(){
 if(lab::off("CAPSULE_VIGIA_NO_DBUS")||!catalogNeeded()||!visible||discovering)return;
 discovering=true;lastCatalog=clock.elapsed();auto gen=generation;
 auto msg=QDBusMessage::createMethodCall(service,path,service,"allSensors");
 auto *w=new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg,3000),this);
 connect(w,&QDBusPendingCallWatcher::finished,this,[this,gen](QDBusPendingCallWatcher *w){
  auto reply=w->reply();w->deleteLater();if(gen==generation)discovering=false;if(gen!=generation||!catalogNeeded()||!visible||reply.type()!=QDBusMessage::ReplyMessage||reply.arguments().isEmpty())return;
  const auto v=reply.arguments().constFirst();if(v.metaType()!=QMetaType::fromType<QDBusArgument>())return;
  // The const overloads of beginMap/beginMapEntry/beginStructure read incoming data.
  const auto a=qvariant_cast<QDBusArgument>(v);QStringList found;
  const QRegularExpression resourcePattern(QStringLiteral("^(cpu/cpu[0-9]+/(usage|frequency)|cpu/all/(averageFrequency|coreCount)|memory/(physical/(free|cache|buffer|application)|swap/(used|total|usedPercent))|pressure/(cpu|memory|io)/some10Sec|gpu/gpu[0-9]+/(usage|usedVram|totalVram|coreFrequency|temperature|power|fan1))$"));
  const QRegularExpression diskPattern(QStringLiteral("^disk/[^/]+/(read|write|used|total|free|usedPercent|name)$"));
  const QRegularExpression networkPattern(QStringLiteral("^network/[^/]+/(download|upload|totalDownload|totalUpload|signal|network)$"));
  const QRegularExpression fanPattern(QStringLiteral("^gpu/gpu[0-9]+/fan[0-9]+$"));
  QVariantMap groups;QHash<QString,QString> labels;QHash<QString,int> newUnits;
  // Consume each metadata structure explicitly; asVariant() is not a skip operation.
  const QString signature=a.currentSignature();
  if(signature!="a{s(sssuuddi)}" && signature!="a{s(sssuidd)}") {qWarning()<<"Resource catalog: unsupported signature"<<signature;return;}
  a.beginMap();while(!a.atEnd()){
   QString key,label,shortName,description;quint32 type=0;int unitCode=-999;double minimum=0,maximum=0;
   a.beginMapEntry();a>>key;a.beginStructure();a>>label>>shortName>>description>>type;
   if(signature=="a{s(sssuuddi)}"){quint32 unit=0;qint32 extra=0;a>>unit>>minimum>>maximum>>extra;unitCode=int(unit);}
   else {qint32 unit=0;a>>unit>>minimum>>maximum;unitCode=unit;}
   a.endStructure();a.endMapEntry();newUnits[key]=unitCode;
   const bool match=(page=="Recursos"&&resourcePattern.match(key).hasMatch())||(page=="Almacenamiento"&&diskPattern.match(key).hasMatch())||(page=="Red"&&networkPattern.match(key).hasMatch())||(page=="Sensores"&&fanPattern.match(key).hasMatch());
   if(match){found.append(key);const QString prefix=key.section('/',0,1);if(prefix.endsWith("/all"))continue;auto g=groups.value(prefix).toMap();g["id"]=prefix;g["label"]=prefix.section('/',1,1);if(page=="Almacenamiento"){const QString block=prefix.section('/',1,1);g["kind"]=QFileInfo::exists("/sys/class/block/"+block)&&!QFileInfo::exists("/sys/class/block/"+block+"/partition")?QCoreApplication::translate("VigiaBackend", "Block device"):QCoreApplication::translate("VigiaBackend", "Volume / partition");}groups[prefix]=g;}
   if(key.count('/')==1)labels[key]=label;

  }a.endMap();units=newUnits;QVariantList devices;for(auto it=groups.cbegin();it!=groups.cend();++it){auto g=it.value().toMap();if(labels.contains(it.key()))g["label"]=labels.value(it.key());devices.append(g);}if(m_devices!=devices){m_devices=devices;emit devicesChanged();}found.removeDuplicates();found.sort();qInfo()<<"Resource catalog: matched sensors"<<found.size();
  for(const auto &key:extraIds){const bool seed=(page=="Recursos"&&(key.startsWith("cpu/all/")||key.startsWith("memory/")||key.startsWith("pressure/")))||(page=="Almacenamiento"&&key.startsWith("disk/all/"))||(page=="Red"&&key.startsWith("network/all/"));if((seed||page=="Vigía del sistema")&&!found.contains(key))found.append(key);}found.sort();if(found==extraIds){request();return;}subscribe(false);++generation;pending=false;for(const auto &key:extraIds)if(!found.contains(key)&&!ids.contains(key)&&!capsule::KernelMetrics::owns(key.toStdString())){m_values.remove(key);timestamps.remove(key);}extraIds=found;subscribe(true);request();emit changed();
 });
}

namespace {
QString archiveFile(){return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)+"/history-v2.json";}
constexpr qint64 retention=86400;
}
void Telemetry::loadArchive(){
 QFile f(archiveFile());if(!f.exists()){m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Local history · 24 hours");return;}
 if(!f.open(QIODevice::ReadOnly)||f.size()>4000000){m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Could not read local history");return;}
 QJsonParseError error;auto doc=QJsonDocument::fromJson(f.readAll(),&error);if(error.error!=QJsonParseError::NoError||!doc.isArray()){m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Invalid local history");return;}
 const auto now=QDateTime::currentSecsSinceEpoch();qint64 previous=0;
 for(const auto &item:doc.array()){auto row=item.toObject();qint64 t=row.value("t").toInteger();if(t<=previous||t<now-retention||t>now)continue;QVariantMap clean;clean["t"]=t;for(const auto &key:series){auto n=row.value(key);if(n.isDouble()&&n.toDouble()>=0&&n.toDouble()<=100)clean[key]=n.toDouble();}m_archive.append(clean);previous=t;}
 while(m_archive.size()>8640)m_archive.removeFirst();m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Local history · 24 hours");
}
void Telemetry::recordArchive(){
 const auto now=QDateTime::currentSecsSinceEpoch();if(lastArchive&&now>=lastArchive&&now-lastArchive<10)return;lastArchive=now;
 if(!m_archive.isEmpty()&&m_archive.constLast().toMap().value("t").toLongLong()>=now)return;
 QVariantMap row;row["t"]=now;for(const auto &key:series)if(m_values.contains(key))row[key]=m_values.value(key);if(row.size()==1)return;m_archive.append(row);
 while(!m_archive.isEmpty()&&(m_archive.size()>8640||m_archive.constFirst().toMap().value("t").toLongLong()<now-retention))m_archive.removeFirst();
 if(++unsaved>=12)saveArchive();emit archiveChanged();
}
void Telemetry::saveArchive(){
 if(!unsaved||lab::off("CAPSULE_VIGIA_NO_HISTORY"))return;QElapsedTimer duration;duration.start();const QString file=archiveFile();if(!QDir().mkpath(QFileInfo(file).absolutePath())){m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Could not save history");emit archiveChanged();return;}
 QSaveFile out(file);const QByteArray data=QJsonDocument(QJsonArray::fromVariantList(m_archive)).toJson(QJsonDocument::Compact);
 if(!out.open(QIODevice::WriteOnly)||out.write(data)!=data.size()||!out.commit()){m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Could not save history");emit archiveChanged();return;}
 if(lab::trace()&&duration.elapsed()>100)qWarning()<<"lab slow history write (ms)"<<duration.elapsed();unsaved=0;m_archiveStatus=QCoreApplication::translate("VigiaBackend", "Local history · 24 hours");emit archiveChanged();
}
void Telemetry::clearArchive(){if(lab::off("CAPSULE_VIGIA_NO_HISTORY"))return;m_archive.clear();lastArchive=0;unsaved=1;saveArchive();emit archiveChanged();}
