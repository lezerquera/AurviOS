#include "processes.h"
#include <QDir>
#include <QFile>
#include <QVariantMap>
#include <algorithm>
#include <unistd.h>
namespace {
QByteArray read(const QString &path){QFile f(path);if(!f.open(QIODevice::ReadOnly))return {};return f.readAll();}
}
Processes::Processes(QObject *parent):QObject(parent){connect(&timer,&QTimer::timeout,this,&Processes::sample);}
void Processes::setVisible(bool value){if(value==timer.isActive())return;if(value){if(!timer.isActive()){sample();timer.start(2000);}}else{timer.stop();previous.clear();total=0;valid=false;data.clear();emit changed();}}
void Processes::sample(){
 auto fields=read("/proc/stat").split('\n').value(0).simplified().split(' ');quint64 now=0;
 if(fields.value(0)!="cpu"||fields.size()<9){valid=false;data.clear();previous.clear();total=0;emit changed();return;}
 for(int i=1;i<=8;++i){bool ok=false;auto n=fields[i].toULongLong(&ok);if(!ok){valid=false;data.clear();previous.clear();total=0;emit changed();return;}now+=n;}
 const bool interval=total>0&&now>total;const quint64 delta=interval?now-total:0;
 QHash<int,Previous> next;QVariantList result;const long page=sysconf(_SC_PAGESIZE);
 const auto dirs=QDir("/proc").entryList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::NoSort);
 for(const auto &dir:dirs){bool ok=false;int pid=dir.toInt(&ok);if(!ok||pid<=0)continue;
  auto stat=read("/proc/"+dir+"/stat");int begin=stat.indexOf('('),end=stat.lastIndexOf(')');if(begin<0||end<=begin)continue;
  auto f=stat.mid(end+1).simplified().split(' ');if(f.size()<22)continue;
  bool a,b,c,d;auto u=f[11].toULongLong(&a),s=f[12].toULongLong(&b),start=f[19].toULongLong(&c);auto rss=f[21].toLongLong(&d);if(!a||!b||!c||!d)continue;
  quint64 ticks=u+s;next.insert(pid,{ticks,start});double cpu=-1;
  if(interval&&previous.contains(pid)){auto old=previous.value(pid);if(old.start==start&&ticks>=old.ticks)cpu=std::clamp(100.0*double(ticks-old.ticks)/double(delta),0.0,100.0);}
  result.append(QVariantMap{{"pid",pid},{"start",QString::number(start)},{"name",QString::fromUtf8(stat.mid(begin+1,end-begin-1))},{"cpu",cpu},{"rss",page>0&&rss>=0?double(rss)*double(page):-1.0}});
 }
 std::sort(result.begin(),result.end(),[](const QVariant &a,const QVariant &b){auto x=a.toMap(),y=b.toMap();double c=x.value("cpu").toDouble(),d=y.value("cpu").toDouble();if(c!=d)return c>d;return x.value("rss").toDouble()>y.value("rss").toDouble();});
 previous=std::move(next);total=now;data=std::move(result);valid=interval&&!data.isEmpty();emit changed();
}
