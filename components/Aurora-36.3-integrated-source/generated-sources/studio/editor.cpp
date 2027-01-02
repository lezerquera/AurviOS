#include "common.h"
#include <QtGui/QGuiApplication>
#include <QtGui/QIcon>
#include <QtGui/QScreen>
#include <QtGui/QColor>
#include <QtQml/QQmlApplicationEngine>
#include <QtQml/QQmlContext>
#include <QTranslator>
class Editor: public QObject {
 Q_OBJECT Q_CLASSINFO("D-Bus Interface","org.aurvios.Studio.Editor")
 Q_PROPERTY(QVariantMap styles READ styles NOTIFY changed)
 Q_PROPERTY(bool windowsAvailable READ windowsAvailable NOTIFY changed)
 Q_PROPERTY(QString windowsNotice READ windowsNotice NOTIFY changed)
 Q_PROPERTY(QVariantMap windowConflict READ windowConflict NOTIFY changed)
 Q_PROPERTY(QVariantList nativeConflicts READ nativeConflicts NOTIFY changed)
 Q_PROPERTY(QVariantMap bases READ bases NOTIFY changed)
 Q_PROPERTY(QVariantMap limits READ limits NOTIFY changed)
 Q_PROPERTY(QStringList scopes READ scopes NOTIFY changed)
 Q_PROPERTY(QStringList profiles READ profiles NOTIFY changed)
 Q_PROPERTY(QVariantList interactionTargets READ interactionTargets NOTIFY changed)
 Q_PROPERTY(QString status READ status NOTIFY changed)
 Q_PROPERTY(QString adaptation READ adaptation NOTIFY changed)
 Q_PROPERTY(bool dirty READ dirty NOTIFY changed)
 QVariantMap applied,draft,named,original,liveRegistry,windowBase,conflictInfo; QString msg,windowError,expectedAppearance; bool guardOK=false;
 QString helperPath()const{return QCoreApplication::applicationDirPath()+"/windows05.py";}
 static QString fingerprint(QString name){QFile f(name);if(!f.exists())return "missing";if(!f.open(QIODevice::ReadOnly))return "unreadable";return QString::fromLatin1(QCryptographicHash::hash(f.readAll(),QCryptographicHash::Sha256).toHex());}
 QVariantMap helper(QString mode,QVariantMap w={}){QProcess p;p.start(helperPath(),{mode,QString::fromUtf8(encode(w))});if(!p.waitForStarted(2000)||!p.waitForFinished(24000)){p.kill();p.waitForFinished();windowError=tr("El motor de ventanas no respondió; revisa recuperación antes de continuar.");return {};}auto result=decode(p.readAllStandardOutput());if(!result.value("ok").toBool()){windowError=result.value("error",tr("Fallo del motor de ventanas.")).toString();if(result.contains("conflict"))conflictInfo=result.value("conflict").toMap();return {};}windowError.clear();if(mode=="status"||mode=="recover"||mode=="resolve")conflictInfo.clear();return result;}
 bool changeWindows(QVariantMap next){if(next.value("windows").toMap()==draft.value("windows").toMap())return true;if(!conflictInfo.isEmpty()){windowError=tr("Resuelve primero los cambios externos de Ventanas.");return false;}if(!guardOK){windowError=tr("La recuperación de ventanas no está disponible.");return false;}if(helper("preview",next.value("windows").toMap()).isEmpty())return false;return true;}
 bool switchDraft(QVariantMap next){if(!changeWindows(next)){msg=tr("Vista previa detenida: %1").arg(windowError);emit changed();return false;}draft=next;return true;}
 void refreshWindows(){auto result=helper("status");if(!result.isEmpty())windowBase=result.value("values").toMap();else windowBase.clear();}
 bool saveState(QVariantMap styles,QVariantMap profiles){auto result=helper("commit",{{"expectedAppearance",expectedAppearance},{"appearance",QVariantMap{{"version",1},{"styles",styles},{"profiles",profiles}}}});if(result.isEmpty()){msg=tr("No se pudo confirmar el aspecto: %1").arg(windowError);emit changed();return false;}expectedAppearance=result.value("values").toMap().value("appearanceFingerprint").toString();return true;}
 void readSaved(){auto s=saved();applied=s.value("styles").toMap();named=s.value("profiles").toMap();expectedAppearance=fingerprint(statePath());}
 void startGuard(){QFile f(QString("/proc/%1/stat").arg(QCoreApplication::applicationPid()));if(!f.open(QIODevice::ReadOnly))return;auto stat=f.readAll();auto fields=stat.mid(stat.lastIndexOf(") ")+2).split(' ');if(fields.size()<=19)return;QProcess p;p.start("systemd-run",{"--user","--collect","--quiet",QString("--unit=aurvi-studio-window-guard-%1").arg(QCoreApplication::applicationPid()),helperPath(),"guard",QString::number(QCoreApplication::applicationPid()),QString::fromUtf8(fields[19])});guardOK=p.waitForStarted(2000)&&p.waitForFinished(3000)&&p.exitCode()==0;if(!guardOK)windowError=tr("No se pudo iniciar la recuperación independiente.");}
 QStringList order={"top.widgets","top.trayWidgets","top.panel","bottom.widgets","bottom.trayWidgets","bottom.panel","island","orbe","menu","popovers"};
 QStringList capabilities;
 QMap<QString,QString> capabilityFingerprints;
 QSet<QString> detachedScopes;
 static bool installedRegular(const QString &name){QFileInfo f(name);return f.isFile()&&!f.isSymLink()&&f.ownerId()==0;}
 void loadCapabilities(){
   const QString base="/usr/share/aurvi-studio/";
   const QString manifest=base+"interaction-capabilities-v1.json";
   if(!installedRegular(manifest))return;
   QFile file(manifest);if(!file.open(QIODevice::ReadOnly)||file.size()>16384)return;
   QJsonParseError error;auto doc=QJsonDocument::fromJson(file.readAll(),&error);
   if(error.error!=QJsonParseError::NoError||!doc.isObject())return;
   const auto obj=doc.object();
   if(obj.size()!=2||obj.value("version").toInt(-1)!=1||!obj.value("consumers").isArray())return;
   QSet<QString> seen;QStringList local;QStringList remote;
   for(auto v:obj.value("consumers").toArray()){
     if(!v.isObject())return;
     auto row=v.toObject();const auto id=row.value("id").toString(),delivery=row.value("delivery").toString();
     if(row.size()!=2||!interactionConsumers().contains(id)||seen.contains(id)||delivery!="local"&&delivery!="external")return;
     const bool expectedExternal=id=="vigia"||id=="welcome";
     if((delivery=="external")!=expectedExternal)return;
     seen.insert(id);
     const QString marker=base+"consumers/"+id+".v1";
     if(!installedRegular(marker))continue;
     QFile f(marker);if(!f.open(QIODevice::ReadOnly)||f.size()>128||f.readAll()!=QByteArray("interaction-v1:")+id.toUtf8()+"\n")continue;
     if(expectedExternal)remote<<id;else local<<id;
   }
   if(!local.contains("mind"))return; // the General reporting anchor must be installed
   capabilityFingerprints[manifest]=fingerprint(manifest);
   for(const auto &id:local+remote){const auto marker=base+"consumers/"+id+".v1";capabilityFingerprints[marker]=fingerprint(marker);}
   order<<"interaction.general"<<"motion.interaction.general";
   for(auto id:local){capabilities<<id;order<<"interaction."+id<<"motion.interaction."+id;}
   for(auto id:remote){capabilities<<id;const auto color="interaction."+id,motion="motion.interaction."+id;order<<color<<motion;detachedScopes.insert(color);detachedScopes.insert(motion);}
 }
 bool capabilitiesStable()const{for(auto it=capabilityFingerprints.cbegin();it!=capabilityFingerprints.cend();++it)if(!installedRegular(it.key())||fingerprint(it.key())!=it.value())return false;return true;}
 QStringList localScopes()const{QStringList out;for(auto s:order)if(!detachedScopes.contains(s)&&original.contains(s))out<<s;return out;}
 bool interactionAnchor()const{return original.contains("interaction.general")&&original.contains("motion.interaction.general");}
 bool interactionEditable(const QString &scope)const{return interactionScope(scope)&&interactionAnchor()&&scopes().contains(scope);}

 static bool panelFillSupported(const QString &scope,const QVariantMap &registry){
   if(!scope.endsWith(".panel"))return true;
   const auto entries=registry.value(scope).toList();if(entries.isEmpty())return false;
   for(const auto &entry:entries)if(!entry.toMap().value("baseline").toMap().contains("fill"))return false;
   return true;
 }
 static QStringList unsupportedPanelFills(const QVariantMap &styles,const QVariantMap &registry){
   QStringList keys;for(const auto &scope:styles.keys())if(scope.endsWith(".panel")&&styles.value(scope).toMap().contains("fill")&&!panelFillSupported(scope,registry))keys<<scope;
   return keys;
 }
 QVariantMap getRegistry(){QDBusInterface i(plasmaService,path,plasmaIface,QDBusConnection::sessionBus());QDBusReply<QString> r=i.call("snapshot");return r.isValid()?decode(r.value().toUtf8()):QVariantMap{};}
 void broadcast(){emit preview(QString::fromUtf8(encode(draft)));emit changed();}
 public: Editor(){loadCapabilities();original=getRegistry();liveRegistry=original;auto b=QDBusConnection::sessionBus();if(!b.registerService(service))qFatal("Studio already open");b.registerObject(path,this,QDBusConnection::ExportScriptableSlots|QDBusConnection::ExportScriptableSignals);helper("recover");readSaved();draft=applied;msg=unsupportedPanelFills(draft,original).isEmpty()?tr("Vista previa en el escritorio real"):tr("El perfil aplicado contiene un fondo continuo oculto incompatible. Su opacidad no se aplica.");refreshWindows();if(!windowBase.isEmpty())startGuard();}
 bool windowsAvailable()const{return guardOK&&!windowBase.isEmpty()&&conflictInfo.isEmpty();} QString windowsNotice()const{return windowError;} QVariantMap windowConflict()const{return conflictInfo;} QVariantMap styles()const{return draft;} QVariantMap bases()const{QVariantMap out;for(auto s:order){if(interactionScope(s))continue;auto l=original.value(s).toList();if(l.isEmpty())continue;QVariantMap m=l.first().toMap().value("baseline").toMap();for(auto v:l){auto b=v.toMap().value("baseline").toMap();for(auto k:m.keys())if(b.value(k)!=m.value(k))m[k]="Mixto";}out[s]=m;}for(auto scope:QStringList{"top.panel","bottom.panel"})if(out.contains(scope)&&!panelFillSupported(scope,original)){auto b=out.value(scope).toMap();b.remove("fill");out[scope]=b;}if(windowsAvailable())out["windows"]=windowBase;return out;}
 QVariantMap limits()const{QVariantMap out;for(auto s:order){if(interactionScope(s))continue;auto entries=liveRegistry.value(s).toList();QVariantMap result;for(auto entry:entries){auto mm=entry.toMap().value("limits").toMap();for(auto k:mm.keys()){auto v=mm[k].toMap();if(result.contains(k)){auto old=result[k].toMap();v["min"]=qMax(old["min"].toDouble(),v["min"].toDouble());v["max"]=qMin(old["max"].toDouble(),v["max"].toDouble());}result[k]=v;}}out[s]=result;}return out;}
 QStringList scopes()const{
   auto out=localScopes();
   if(interactionAnchor())for(auto s:order)if(detachedScopes.contains(s))out<<s;
   return out;
 }
 QVariantList interactionTargets()const{
   QVariantList out;
   for(auto id:capabilities)out<<QVariantMap{{"id",id},{"external",detachedScopes.contains("interaction."+id)},{"available",interactionEditable("interaction."+id)&&interactionEditable("motion.interaction."+id)}};
   return out;
 }
 QString adaptation() const {QStringList notes;for(auto s:QStringList{"top.widgets","bottom.widgets"}){auto rows=liveRegistry.value(s).toList();for(auto row:rows){auto m=row.toMap().value("measured").toMap();if(!m.contains("spacingRequested"))continue;const auto req=m.value("spacingRequested").toDouble(),target=m.value("spacingTarget").toDouble();if(qAbs(req-target)>0.5)notes<<tr("%1: separación temporal %2 px (preferencia %3 px).").arg(s.startsWith("top")?tr("Superior"):tr("Inferior")).arg(target).arg(req);if(m.value("quickBudget").toDouble()>=0&&m.value("quickBudget").toDouble()<m.value("quickNatural").toDouble())notes<<tr("Quick: las acciones restantes están en el menú ⋯; los botones conservan tamaño.");if(m.contains("quickFeasible")&&!m.value("quickFeasible").toBool())notes<<tr("Espacio insuficiente para centrar todos los módulos; amplía la salida o reduce márgenes.");if(s=="bottom.widgets"&&m.value("bottomCompact").toBool())notes<<tr("Inferior: modo compacto; fecha y red disponibles en el detalle del Hub.");if(s=="bottom.widgets"&&m.value("bottomOverflow").toBool())notes<<tr("Inferior: todas las tareas en el menú ⋯, con iconos y acciones.");if(s=="bottom.widgets"&&m.value("bottomUltra").toBool())notes<<tr("Hub: abre Detalles para acceder a fecha, red, clima y métricas.");if(s=="bottom.widgets"&&m.contains("bottomFeasible")&&!m.value("bottomFeasible").toBool())notes<<tr("Inferior: no hay espacio suficiente para conservar las zonas de clic; amplía la salida.");}}for(auto s:QStringList{"top.panel","bottom.panel"})for(auto row:liveRegistry.value(s).toList()){auto m=row.toMap().value("measured").toMap();for(auto k:QStringList{"height","margin"}){auto r=m.value(k+"Requested");if(r.isValid()&&r.toDouble()>=0&&qAbs(r.toDouble()-m.value(k).toDouble())>0.5)notes<<tr("%1: %2 efectivo %3 px (preferencia %4 px).").arg(s.startsWith("top")?tr("Superior"):tr("Inferior")).arg(k=="height"?tr("altura"):tr("margen")).arg(m.value(k).toDouble()).arg(r.toDouble());}}return notes.join(" "); }
 QVariantList nativeConflicts()const{QVariantList entries;for(auto scope:QStringList{"top.panel","bottom.panel"})for(auto row:liveRegistry.value(scope).toList()){auto m=row.toMap().value("measured").toMap();if(m.value("nativeConflict").toBool()&&!m.value("nativeKey").toString().isEmpty())entries<<QVariantMap{{"scope",scope},{"key",m.value("nativeKey")},{"height",m.value("height")}};}return entries;}
 QStringList profiles()const{return named.keys();} QString status()const{return msg;}bool dirty()const{return draft!=applied;}
 public slots: Q_SCRIPTABLE QString snapshot(){return QString::fromUtf8(encode(draft));}
 Q_INVOKABLE void refreshLimits(){auto r=getRegistry();if(r!=liveRegistry){liveRegistry=r;emit changed();}}
 Q_INVOKABLE void refreshWindowStatus(){refreshWindows();if(!windowBase.isEmpty()&&!guardOK)startGuard();emit changed();}
 Q_INVOKABLE void retryWindowRecovery(){if(!conflictInfo.value("recoveryPending").toBool())return;if(helper("recover").isEmpty()){msg=tr("Recuperación pendiente: %1").arg(windowError);emit changed();return;}readSaved();draft.remove("windows");if(applied.contains("windows"))draft["windows"]=applied.value("windows");refreshWindows();if(!windowBase.isEmpty()&&!guardOK)startGuard();msg=tr("Recuperación completada; edición externa conservada");broadcast();}
 Q_INVOKABLE void resolveWindows(QString strategy,QString token){
   if(token.isEmpty()||token!=conflictInfo.value("token").toString())return;
   auto result=helper("resolve",{{"strategy",strategy},{"token",token},{"expectedAppearance",expectedAppearance}});
   if(result.isEmpty()){msg=tr("Resolución detenida: %1").arg(windowError);emit changed();return;}
   readSaved();draft.remove("windows");refreshWindows();if(!windowBase.isEmpty()&&!guardOK)startGuard();
   msg=tr("Edición externa conservada como base de Ventanas; perfiles intactos");broadcast();
 }
 Q_INVOKABLE void adoptNativeHeight(QString scope,QString key,int observed){
   liveRegistry=getRegistry();if(liveRegistry.value(scope).toList().size()!=1){msg=tr("Hay varias barras en este destino; resolución individual no disponible.");emit changed();return;}bool match=false;for(auto e:nativeConflicts()){auto row=e.toMap();if(row.value("scope").toString()==scope&&row.value("key").toString()==key&&row.value("height").toInt()==observed)match=true;}
   if(!match){msg=tr("La altura volvió a cambiar; revisa antes de confirmar.");emit changed();return;}
   auto result=helper("adopt_height",{{"scope",scope},{"key",key},{"height",observed},{"expectedAppearance",expectedAppearance}});
   if(result.isEmpty()){msg=tr("Resolución de altura detenida: %1").arg(windowError);emit changed();return;}
   readSaved();auto rows=original.value(scope).toList();for(int i=0;i<rows.size();++i){auto row=rows[i].toMap();if(row.value("measured").toMap().value("nativeKey").toString()==key){auto b=row.value("baseline").toMap();b["height"]=observed;row["baseline"]=b;rows[i]=row;}}original[scope]=rows;auto d=draft.value(scope).toMap();d.remove("height");if(d.isEmpty())draft.remove(scope);else draft[scope]=d;
   msg=tr("Altura externa conservada como nueva base; perfiles intactos");broadcast();QTimer::singleShot(250,this,&Editor::refreshLimits);
 }
 // Closed interaction schema: exact keys, opaque RGB only.
 bool validInteraction(const QVariantMap &styles)const{
   for(auto it=styles.cbegin();it!=styles.cend();++it){
     const auto k=it.key();
     if(k.startsWith("interaction.")||k.startsWith("motion.interaction.")){
       if(!interactionEditable(k)||!validInteractionPreference(k,it.value()))return false;
     }
   }
   return true;
 }
 Q_INVOKABLE int interactionIndex(QString scope) const {
   if(!colorInteractionScope(scope)||!interactionEditable(scope))return -1;
   if(!draft.contains(scope))return 0;
   const auto raw=draft.value(scope);
   if(!validInteractionRow(raw))return -1;
   const auto row=raw.toMap();if(row.isEmpty())return 0;
   const auto i=interactionModes().indexOf(row.value("style").toString());
   return i<0?-1:i+(scope!="interaction.general"?1:0);
 }
 Q_INVOKABLE void editInteraction(QString scope,QString style){
   if(!colorInteractionScope(scope)||!interactionEditable(scope))return;
   if((style=="inherit"&&scope!="interaction.general")||(style=="aurora"&&scope=="interaction.general"))draft.remove(scope);
   else if(interactionModes().contains(style)){
     const auto old=draft.value(scope);
     if(validInteractionRow(old)&&old.toMap().value("style")==style)return;
     QVariantMap row{{"style",style}};
     if(style=="custom-solid")row["color"]="#F0FAFF";
     if(style=="custom-gradient")row["colors"]=QVariantList{"#40FFA6","#4DD8FF","#A666FF","#FF66D9"};
     draft[scope]=row;
   }else return;
   msg=tr("Estilo de interacción · Vista previa pendiente");broadcast();
 }
 Q_INVOKABLE void editInteractionColor(QString scope,int stop,QString color){
   if(!colorInteractionScope(scope)||!interactionEditable(scope)||!validInteractionColor(color))return;
   auto raw=draft.value(scope);if(!validInteractionRow(raw))return;
   auto row=raw.toMap();const auto style=row.value("style").toString();
   const auto normalized=color.toUpper();
   if(style=="custom-solid"&&stop==-1)row["color"]=normalized;
   else if(style=="custom-gradient"&&stop>=0&&stop<4){auto colors=row.value("colors").toList();colors[stop]=normalized;row["colors"]=colors;}
   else return;
   if(!validInteractionRow(row)||raw.toMap()==row)return;
   draft[scope]=row;
   msg=tr("Color de interacción · Vista previa pendiente");broadcast();
 }
 Q_INVOKABLE bool motionValid(QString scope)const{return motionInteractionScope(scope)&&interactionEditable(scope)&&(!draft.contains(scope)||validMotionRow(draft.value(scope)));}
 Q_INVOKABLE bool motionExplicit(QString scope,QString key)const{return motionValid(scope)&&draft.value(scope).toMap().contains(key);}
 Q_INVOKABLE double motionValue(QString scope,QString key)const{
   if(!motionValid(scope))return 1.0;
   const auto row=draft.value(scope).toMap();
   if(row.contains(key))return row.value(key).toDouble();
   if(scope!="motion.interaction.general"&&motionValid("motion.interaction.general")){
      const auto general=draft.value("motion.interaction.general").toMap();if(general.contains(key))return general.value(key).toDouble();
   }
   return 1.0;
 }
 Q_INVOKABLE void editMotion(QString scope,QString key,QVariant value){
   if(!motionInteractionScope(scope)||!interactionEditable(scope)||!validMotionNumber(key,value))return;
   auto row=motionValid(scope)?draft.value(scope).toMap():QVariantMap{};
   row[key]=value;if(!validMotionRow(row))return;draft[scope]=row;
   msg=tr("Movimiento de interacción · Vista previa pendiente");broadcast();
 }
 Q_INVOKABLE void inheritMotion(QString scope,QString key){
   if(!motionInteractionScope(scope)||!interactionEditable(scope)||!motionValid(scope)||!QStringList{"rimOpacity","speed"}.contains(key))return;
   auto row=draft.value(scope).toMap();row.remove(key);if(row.isEmpty())draft.remove(scope);else draft[scope]=row;
   msg=tr("Movimiento de interacción · Vista previa pendiente");broadcast();
 }
 Q_INVOKABLE void resetMotion(QString scope){
   if(!motionInteractionScope(scope)||!interactionEditable(scope))return;
   draft.remove(scope);msg=tr("Movimiento de interacción · Vista previa pendiente");broadcast();
 }
 Q_INVOKABLE void resetInteraction(){
   if(!interactionAnchor())return;
   for(auto scope:draft.keys())if(interactionEditable(scope))draft.remove(scope);
   msg=tr("Interacción Aurora Original · Vista previa");broadcast();
 }
 Q_INVOKABLE QStringList resetAffectedScopes()const{
   auto keys=draft.keys();for(auto k:applied.keys())if(!keys.contains(k))keys<<k;keys.sort();return keys;
 }
 Q_INVOKABLE void edit(QString scope,QString key,QVariant v){if(scope.startsWith("interaction.")||scope.startsWith("motion.interaction.")||key=="style")return;if(scope=="windows"){if(!windowsAvailable()||!windowBase.contains(key))return;auto next=draft;auto w=next.value("windows").toMap();w[key]=v;next["windows"]=w;if(switchDraft(next)){msg=tr("Ventanas · Vista previa real");broadcast();}return;}auto b=bases();bool adjusted=false;
 if(QStringList{"height","spacing","margin"}.contains(key)){
   liveRegistry=getRegistry();double lo=0,hi=1e9;bool supported=false;auto lims=limits();
   for(auto s:localScopes()){if(interactionScope(s)||scope!="all"&&scope!=s)continue;auto lim=lims.value(s).toMap().value(key).toMap();if(lim.isEmpty())continue;lo=qMax(lo,lim.value("min").toDouble());hi=qMin(hi,lim.value("max").toDouble());supported=true;}
   if(!supported||hi<lo){msg=tr("No hay margen geométrico compatible ahora.");emit changed();return;}
   bool ok=false;double requested=v.toDouble(&ok);if(!ok||!qIsFinite(requested))return;
   double effective=qBound(lo,requested,hi);if(key=="spacing")effective=qBound(lo,double(2*qRound(effective/2.0)),hi);
   adjusted=qAbs(effective-requested)>0.01;v=effective;
 }for(auto s:localScopes()){if(interactionScope(s)||scope!="all"&&scope!=s)continue;
 // Todo edits individual capsule surfaces; the continuous native panel is explicit Fondo only.
 if(scope=="all"&&(key=="fill"||key=="tint")&&s.endsWith(".panel"))continue;
 if(!b.value(s).toMap().contains(key))continue;auto row=draft.value(s).toMap();
 if(key=="width"){bool valid=false;double n=v.toDouble(&valid);if(!valid||!qIsFinite(n)||n<0||n>2)continue;row["border"]=n>0;if(n>0)row[key]=n;}
 else if(key=="border"){if(v.toBool()&&row.contains("width")&&row["width"].toDouble()==0)row.remove("width");row[key]=v.toBool();}
 else if(key=="blur"||key=="shadow"||key=="pause"){row[key]=v.toBool();}
 else if(key=="radiusPct"||key=="spacing"||key=="margin"||key=="height"||key=="shadowSize"||key=="shadowAlpha"||key=="speed"||key=="auroraIntensity"){bool valid=false;double n=v.toDouble(&valid);auto lim=limits().value(s).toMap().value(key).toMap();if(!valid||!qIsFinite(n)||lim.isEmpty()||n<lim["min"].toDouble()||n>lim["max"].toDouble())continue;row[key]=n;}
 else if(key=="strength"||key=="fill"){bool valid=false;double n=v.toDouble(&valid);if(!valid||!qIsFinite(n)||n<0||n>1)continue;row[key]=n;}
 else{QColor c(v.toString());if(!c.isValid())continue;row[key]=c.name();}
 draft[s]=row;}msg=adjusted?tr("Límite geométrico ajustado al espacio actual (%1 px).").arg(v.toDouble()):tr("Vista previa pendiente");broadcast();}
 Q_INVOKABLE void resetAll(){if(!switchDraft({}))return;msg=tr("Aurora Original · Vista previa");broadcast();}
 Q_INVOKABLE void cancel(){
   if(fingerprint(statePath())!=expectedAppearance){helper("recover");readSaved();draft=applied;refreshWindows();msg=tr("Se descartó la vista previa y se conservó el aspecto guardado externamente.");broadcast();return;}
   if(!conflictInfo.isEmpty()){draft=applied;msg=tr("Vista previa de Plasma descartada; Ventanas requiere resolver el conflicto.");broadcast();return;}
   if(!switchDraft(applied))return;msg=tr("Último aspecto aplicado");broadcast();}

 Q_INVOKABLE void apply(){if(!capabilitiesStable()){msg=tr("Los componentes instalados cambiaron. Cierra y vuelve a abrir Aurvi Studio.");emit changed();return;}if(!validInteraction(draft)){msg=tr("El estilo guardado no es válido. Elige un estilo de interacción o restaura solamente la interacción.");emit changed();return;}auto r=getRegistry();liveRegistry=r;if(!unsupportedPanelFills(draft,r).isEmpty()){msg=tr("No se puede aplicar la opacidad a un fondo continuo oculto. Carga Aurora Original o un perfil compatible.");emit changed();return;}if(!nativeConflicts().isEmpty()){msg=tr("Resuelve primero la altura modificada externamente.");emit changed();return;}if(!conflictInfo.isEmpty()){msg=tr("Resuelve primero el conflicto de Ventanas.");emit changed();return;}bool okay=!localScopes().isEmpty();for(auto k:draft.keys())if(k!="windows"&&!scopes().contains(k))okay=false;const bool windowsChanged=draft.value("windows").toMap()!=applied.value("windows").toMap();if(windowsChanged&&helper("verify",draft.value("windows").toMap()).isEmpty())okay=false;for(auto s:localScopes()){auto l=r.value(s).toList();if(l.isEmpty()||l.size()!=original.value(s).toList().size()){okay=false;break;}for(auto v:l){auto e=v.toMap();auto d=draft.value(s).toMap();if(e.value("patch").toMap()!=d)okay=false;
 auto m=e.value("measured").toMap();auto b=e.value("baseline").toMap();
 for(auto k:QStringList{"height","spacing","margin"})if(d.contains(k)||applied.value(s).toMap().contains(k)){auto expected=d.value(k,k=="spacing"?m.value("spacingTarget"):b.value(k));if(k=="spacing"&&d.contains(k)&&m.contains("spacingRequested")&&m.contains("spacingTarget")){const auto req=m.value("spacingRequested").toDouble(),target=m.value("spacingTarget").toDouble();if(qAbs(req-d.value(k).toDouble())>0.5||target<0||target>req+0.5)okay=false;else expected=target;}if(!m.contains(k)||!expected.isValid()||qAbs(m.value(k).toDouble()-expected.toDouble())>0.5)okay=false;}
 }}
 if(!okay){if(!switchDraft(applied))return;msg=tr("Un destino no respondió. Se conservó el aspecto aplicado.");broadcast();return;}
 if(!saveState(draft,named))return;applied=draft;if(windowsChanged&&helper("recover").isEmpty()){msg=tr("Aspecto guardado; revisar recuperación: %1").arg(windowError);broadcast();return;}if(windowsChanged)refreshWindows();msg=tr("Aspecto aplicado y guardado");broadcast();}
 Q_INVOKABLE void saveProfile(QString n){if(!capabilitiesStable()){msg=tr("Los componentes instalados cambiaron. Cierra y vuelve a abrir Aurvi Studio.");emit changed();return;}if(!validInteraction(applied)){msg=tr("El estilo de interacción guardado no es válido; corrígelo antes de guardar un perfil.");emit changed();return;}n=n.trimmed();if(n.isEmpty()||n.size()>60||dirty()||!conflictInfo.isEmpty()||!nativeConflicts().isEmpty())return;auto prev=named;named[n]=applied;if(!saveState(applied,named)){named=prev;}else msg=tr("Perfil guardado: %1").arg(n);emit changed();}
 Q_INVOKABLE void loadProfile(QString n){if(!named.contains(n))return;auto next=named[n].toMap();const auto skip=unsupportedPanelFills(next,getRegistry());for(const auto &scope:skip){auto row=next.value(scope).toMap();row.remove("fill");if(row.isEmpty())next.remove(scope);else next[scope]=row;}if(!switchDraft(next))return;msg=skip.isEmpty()?tr("Perfil %1 · Vista previa").arg(n):tr("Perfil %1 · Vista previa sin opacidad de fondos ocultos (el perfil guardado no cambia)").arg(n);broadcast();}
 signals: void changed(); Q_SCRIPTABLE void preview(QString state);
};
// Wayland does not permit a normal top-level client to choose its coordinates.
 // Ask for a compact initial client size that fits each currently connected output;
 // the compositor places the window on the active output according to user policy.
static QSize initialWindowSize(){
 QSize size(760,430);
 for(auto *screen:QGuiApplication::screens()){
  const QRect available=screen->availableGeometry();
  if(available.isEmpty())continue;
  // If Qt reports the full output, keep room for native panels/title decoration.
  const int verticalReserve=available==screen->geometry()?100:48;
  size.setWidth(qMin(size.width(),qMax(1,available.width()-24)));
  size.setHeight(qMin(size.height(),qMax(1,available.height()-verticalReserve)));
 }
 return size;
}
int main(int argc,char**argv){QGuiApplication a(argc,argv);QTranslator translation;if(translation.load(QLocale(),"aurvi-studio","_",QCoreApplication::applicationDirPath()))a.installTranslator(&translation);a.setDesktopFileName(QStringLiteral("aurvi-studio"));a.setWindowIcon(QIcon::fromTheme(QStringLiteral("aurvi-studio"),QIcon(QStringLiteral("/usr/share/icons/hicolor/128x128/apps/aurvi-studio.png"))));Editor editor;QQmlApplicationEngine e;e.rootContext()->setContextProperty("studio",&editor);e.rootContext()->setContextProperty("studioInitialSize",initialWindowSize());e.load(QUrl::fromLocalFile(QCoreApplication::applicationDirPath()+"/Studio.qml"));if(e.rootObjects().isEmpty())return 2;return a.exec();}
#include "editor.moc"
