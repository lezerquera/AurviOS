#include "common.h"
#include <QtQml/QQmlExtensionPlugin>
#include <QtQml/qqml.h>
#include <QtGui/QWindow>
#include <QtGui/QRegion>
#include <KWindowEffects>
#include <sys/file.h>
class Reader;
class Registry: public QObject {
 Q_OBJECT Q_CLASSINFO("D-Bus Interface","org.aurvios.Studio.Plasma")
 public: QMap<Reader*,QPair<QString,QVariantMap>> baselines; QMap<Reader*,QVariantMap> actual,limits,measured;
 Registry(){auto b=QDBusConnection::sessionBus();b.registerService(plasmaService);b.registerObject(path,this,QDBusConnection::ExportScriptableSlots);if(!b.interface()->isServiceRegistered(service).value()&&QFile::exists(QFileInfo(statePath()).absolutePath()+"/window-origins.json"))QProcess::startDetached("/opt/aurvi-studio/bin/windows05.py",{"recover"});}
 public slots: Q_SCRIPTABLE QString snapshot();
};
static Registry *registry(){static Registry *r=new Registry;return r;}
class Reader: public QObject {
 Q_OBJECT
 Q_PROPERTY(QString scope READ scope WRITE setScope NOTIFY scopeChanged)
 Q_PROPERTY(QVariantMap baseline READ baseline WRITE setBaseline NOTIFY baselineChanged)
 Q_PROPERTY(QVariantMap patch READ patch NOTIFY patchChanged)
 Q_PROPERTY(bool report READ report WRITE setReport NOTIFY reportChanged)
 Q_PROPERTY(QVariantMap limits READ limits WRITE setLimits NOTIFY limitsChanged)
 Q_PROPERTY(QVariantMap measured READ measured WRITE setMeasured NOTIFY measuredChanged)
 QString s; QVariantMap base, p, current, bound, measure; bool reporting=false; quint64 generation=0;
 QDBusServiceWatcher watcher;
 void update(){auto next=current.value(s).toMap();if(interactionScope(s)&&current.contains(s)&&!validInteractionPreference(s,current.value(s)))next={{"__invalid",true}};if(reporting){registry()->baselines[this]={s,base};registry()->actual[this]=next;registry()->limits[this]=bound;registry()->measured[this]=measure;}if(p!=next){p=next;emit patchChanged();}}
 public: Reader(QObject *parent=nullptr):QObject(parent),watcher(service,QDBusConnection::sessionBus(),QDBusServiceWatcher::WatchForUnregistration|QDBusServiceWatcher::WatchForRegistration){
 auto b=QDBusConnection::sessionBus();b.connect(service,path,iface,"preview",this,SLOT(receive(QString)));
 connect(&watcher,&QDBusServiceWatcher::serviceUnregistered,this,[this]{++generation;current=saved().value("styles").toMap();update();emit stateReceived();});
 connect(&watcher,&QDBusServiceWatcher::serviceRegistered,this,[this]{refresh();});refresh();}
 ~Reader(){if(reporting){registry()->baselines.remove(this);registry()->actual.remove(this);registry()->limits.remove(this);registry()->measured.remove(this);}}
 QString scope()const{return s;} void setScope(QString v){if(s!=v){s=v;update();emit scopeChanged();}}
 QVariantMap baseline()const{return base;} void setBaseline(QVariantMap v){if(base!=v){base=v;update();emit baselineChanged();}}
 QVariantMap patch()const{return p;}
 QVariantMap limits()const{return bound;} void setLimits(QVariantMap v){if(bound!=v){bound=v;update();emit limitsChanged();}}
 QVariantMap measured()const{return measure;} void setMeasured(QVariantMap v){if(measure!=v){measure=v;update();emit measuredChanged();}}
 QString originsPath(){return QFileInfo(statePath()).absolutePath()+"/native-height-origins.json";}
 bool readOrigins(QVariantMap &m){QFile f(originsPath());if(!f.exists()){m={};return true;}if(!f.open(QIODevice::ReadOnly))return false;QJsonParseError e;auto d=QJsonDocument::fromJson(f.readAll(),&e);if(e.error!=QJsonParseError::NoError||!d.isObject())return false;m=d.toVariant().toMap();return true;}
 QVariantMap origins(){QVariantMap m;readOrigins(m);return m;}
 bool writeOrigins(QVariantMap m){QDir().mkpath(QFileInfo(originsPath()).absolutePath());QSaveFile f(originsPath());auto d=encode(m);return f.open(QIODevice::WriteOnly)&&f.write(d)==d.size()&&f.commit();}
 bool nativeLock(QFile &f){QDir().mkpath(QFileInfo(originsPath()).absolutePath());f.setFileName(QFileInfo(originsPath()).absolutePath()+"/native-height.lock");return f.open(QIODevice::Append)&&flock(f.handle(),LOCK_EX|LOCK_NB)==0;}
 QVariantMap nativeRecord(QVariant v)const{
   auto r=v.toMap();if(!r.isEmpty())return r;
   bool ok=false;int o=v.toInt(&ok);if(!ok||o<=0)return {};
   // Conservative migration: accept only known original/committed value.
   auto old=saved().value("styles").toMap().value(s).toMap().value("height",o);
   return {{"origin",o},{"last",old},{"pending",o}};
 }
 bool validRecord(QVariantMap r)const{for(auto k:QStringList{"origin","last","pending"}){bool ok=false;int n=r.value(k).toInt(&ok);if(!ok||n<=0)return false;}return true;}
 Q_INVOKABLE bool hasNative(QString k){QVariantMap m;if(!readOrigins(m))return true;return m.contains(k);}
 Q_INVOKABLE int nativeBase(QString k,int v){auto r=nativeRecord(origins().value(k));return validRecord(r)?r.value("origin").toInt():v;}
 Q_INVOKABLE bool nativeConflict(QString k,int observed){QVariantMap m;if(!readOrigins(m))return true;if(!m.contains(k))return false;auto r=nativeRecord(m[k]);return !validRecord(r)||(observed!=r.value("last").toInt()&&observed!=r.value("pending").toInt());}
 Q_INVOKABLE bool prepareNative(QString k,int observed,int target){
   if(observed<=0||target<=0)return false;QFile lf;if(!nativeLock(lf))return false;QVariantMap m;if(!readOrigins(m))return false;
   auto r=m.contains(k)?nativeRecord(m[k]):QVariantMap{{"origin",observed},{"last",observed},{"pending",observed}};
   if(!validRecord(r)||(observed!=r.value("last").toInt()&&observed!=r.value("pending").toInt()))return false;
   r["last"]=observed;r["pending"]=target;if(m.value(k).toMap()==r)return true;m[k]=r;return writeOrigins(m);
 }
 Q_INVOKABLE bool completeNative(QString k,int actual){QFile lf;if(!nativeLock(lf))return false;QVariantMap m;if(!readOrigins(m)||!m.contains(k))return false;auto r=nativeRecord(m[k]);if(!validRecord(r)||actual!=r.value("pending").toInt())return false;if(r.value("last").toInt()==actual&&m[k].toMap()==r)return true;r["last"]=actual;m[k]=r;return writeOrigins(m);}
 Q_INVOKABLE bool releaseNativeIf(QString k,int actual){QFile lf;if(!nativeLock(lf))return false;QVariantMap m;if(!readOrigins(m)||!m.contains(k))return false;auto r=nativeRecord(m[k]);if(!validRecord(r)||actual!=r.value("origin").toInt()||actual!=r.value("last").toInt()||actual!=r.value("pending").toInt())return false;m.remove(k);return writeOrigins(m);}
 // Old methods retained for ABI of older QML. The 06 engine MUST call
 // prepareNative/completeNative/releaseNativeIf before writing native heights.
 Q_INVOKABLE bool rememberNative(QString k,int v){return prepareNative(k,v,v);}
 Q_INVOKABLE bool releaseNative(QString k){auto r=nativeRecord(origins().value(k));return validRecord(r)&&releaseNativeIf(k,r.value("origin").toInt());}
 Q_INVOKABLE bool localBlur(QObject* object,bool enabled,QVariant mask){
 auto *window=qobject_cast<QWindow*>(object);if(!window)return false;
 KWindowEffects::enableBlurBehind(window,enabled,mask.value<QRegion>());return true;
 }
 Q_INVOKABLE bool committedHeight(){return saved().value("styles").toMap().value(s).toMap().contains("height");} bool report()const{return reporting;} void setReport(bool v){if(reporting==v)return;if(reporting){registry()->baselines.remove(this);registry()->actual.remove(this);registry()->limits.remove(this);registry()->measured.remove(this);}reporting=v;if(v)update();emit reportChanged();}
 public slots: void receive(QString v){
 ++generation;current=decode(v.toUtf8());update();emit stateReceived();}
 void refresh(){auto requestGeneration=++generation;current=saved().value("styles").toMap();update();auto request=QDBusMessage::createMethodCall(service,path,iface,"snapshot");auto *pending=new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(request),this);connect(pending,&QDBusPendingCallWatcher::finished,this,[this,requestGeneration](QDBusPendingCallWatcher *w){QDBusPendingReply<QString> r=*w;if(!r.isError()&&requestGeneration==generation){current=decode(r.value().toUtf8());update();emit stateReceived();}w->deleteLater();});}
 signals: void scopeChanged();void baselineChanged();void patchChanged();void reportChanged();void limitsChanged();void measuredChanged();void stateReceived();
};
QString Registry::snapshot(){QVariantMap out;for(auto it=baselines.begin();it!=baselines.end();++it){auto s=it.value().first;if(s.isEmpty())continue;QVariantList entries=out.value(s).toList();entries.append(QVariantMap{{"baseline",it.value().second},{"patch",actual.value(it.key())},{"limits",limits.value(it.key())},{"measured",measured.value(it.key())}});out[s]=entries;}return QString::fromUtf8(encode(out));}
class Bridge: public QQmlExtensionPlugin {
 Q_OBJECT Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
 public: void registerTypes(const char *uri)override{qmlRegisterType<Reader>(uri,1,0,"Reader");}
};
#include "bridge.moc"
