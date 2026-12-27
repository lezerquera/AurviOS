#include <QCoreApplication>
#include "control.h"
#include <QStorageInfo>
#include <QVariantMap>
#include <QFile>
#include <QSaveFile>
#include <QStandardPaths>
#include <QDir>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <unistd.h>
#include <signal.h>
#include <sys/syscall.h>
#include <cerrno>
#include <cstring>
QVariantList Control::mounts() const {
 QVariantList rows;
 for(const auto &s:QStorageInfo::mountedVolumes()){
 if(!s.isValid()||!s.isReady()||!s.device().startsWith("/dev/"))continue;
 rows.append(QVariantMap{{"device",QString::fromUtf8(s.device())},{"mount",s.rootPath()},{"fs",QString::fromUtf8(s.fileSystemType())},{"total",double(s.bytesTotal())},{"available",double(s.bytesAvailable())},{"readonly",s.isReadOnly()}});
 }return rows;
}
QString Control::signalProcess(int pid,const QString &start,bool force){
 if(pid<=1||pid==getpid()||start.isEmpty())return QCoreApplication::translate("VigiaBackend", "Protected process or unknown identity");
#if defined(SYS_pidfd_open) && defined(SYS_pidfd_send_signal)
 int fd=static_cast<int>(syscall(SYS_pidfd_open,pid,0));if(fd<0)return QString::fromLocal8Bit(strerror(errno));
 QFile f(QString("/proc/%1/stat").arg(pid)); QByteArray raw;if(f.open(QIODevice::ReadOnly))raw=f.readAll();
 int end=raw.lastIndexOf(')');auto fields=raw.mid(end+1).simplified().split(' ');
 QFile status(QString("/proc/%1/status").arg(pid));QByteArray uid;if(status.open(QIODevice::ReadOnly)){for(auto line:status.readAll().split('\n'))if(line.startsWith("Uid:")){uid=line.mid(4).simplified().split(' ').value(0);break;}}
 bool ok=false;auto owner=uid.toULongLong(&ok);if(end<0||fields.value(19)!=start.toLatin1()||!ok||owner!=getuid()){close(fd);return QCoreApplication::translate("VigiaBackend", "Identity changed or process belongs to another user");}
 auto result=syscall(SYS_pidfd_send_signal,fd,force?SIGKILL:SIGTERM,nullptr,0);int err=errno;close(fd);return result==0?QCoreApplication::translate("VigiaBackend", "Signal sent; check process status"):QString::fromLocal8Bit(strerror(err));
#else
 return QCoreApplication::translate("VigiaBackend", "Operation unavailable: pidfd required");
#endif
}
QString Control::exportReport(const QVariantMap &values,const QVariantMap &senses){
 auto dir=QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);if(dir.isEmpty()||!QDir().mkpath(dir))return QCoreApplication::translate("VigiaBackend", "Documents directory unavailable");
 auto path=dir+"/capsule-monitor-"+QDateTime::currentDateTimeUtc().toString("yyyyMMdd-hhmmss-zzz")+".json";
 QVariantMap metrics;for(auto i=values.cbegin();i!=values.cend();++i)if(i.value().metaType().id()==QMetaType::Double && !i.key().startsWith("network/"))metrics.insert(i.key(),i.value());
 QVariantMap temps;for(auto k:{"CPU","GPU"})if(senses.contains(k))temps[k]=senses.value(k);
 auto bytes=QJsonDocument::fromVariant(QVariantMap{{"utc",QDateTime::currentDateTimeUtc().toString(Qt::ISODate)},{"metrics",metrics},{"temperatures",temps}}).toJson();
 QSaveFile f(path);if(!f.open(QIODevice::WriteOnly)||f.write(bytes)!=bytes.size()||!f.commit())return QCoreApplication::translate("VigiaBackend", "Could not save the report");return path;
}
