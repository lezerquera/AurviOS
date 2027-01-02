#pragma once
#include <QtCore>
#include <QtDBus>
inline const QString service="org.aurvios.Studio.Editor", path="/Studio", iface="org.aurvios.Studio.Editor";
inline const QString plasmaService="org.aurvios.Studio.Plasma", plasmaIface="org.aurvios.Studio.Plasma";
inline QString statePath(){return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)+"/aurvi-studio/appearance.json";}
inline QByteArray encode(const QVariantMap &m){return QJsonDocument::fromVariant(m).toJson(QJsonDocument::Compact);}
inline QVariantMap decode(const QByteArray &s){return QJsonDocument::fromJson(s).toVariant().toMap();}
inline QVariantMap saved(){QFile f(statePath());return f.open(QIODevice::ReadOnly)?decode(f.readAll()):QVariantMap{};}
inline bool persist(const QVariantMap &m){QDir().mkpath(QFileInfo(statePath()).absolutePath());QSaveFile f(statePath());const QByteArray data=encode(m);return f.open(QIODevice::WriteOnly)&&f.write(data)==data.size()&&f.commit();}

// Exact closed interaction schema shared by editor and every reader.
inline bool validInteractionColor(const QVariant &v){
  static const QRegularExpression pattern(QStringLiteral("^#[0-9a-fA-F]{6}$"));
   return v.metaType().id()==QMetaType::QString && v.toString().size()==7 && pattern.match(v.toString()).hasMatch();
 }
inline const QStringList interactionModes(){return {"aurora","white","discreet","custom-solid","custom-gradient"};}
inline bool validInteractionRow(const QVariant &raw){
   if(raw.metaType().id()!=QMetaType::QVariantMap)return false;
   const auto row=raw.toMap();
   if(row.isEmpty())return true;
   if(row.value("style").metaType().id()!=QMetaType::QString)return false;
   const auto style=row.value("style").toString();
   if(QStringList{"aurora","white","discreet"}.contains(style))return row.size()==1;
   if(style=="custom-solid")return row.size()==2&&validInteractionColor(row.value("color"));
   if(style=="custom-gradient"){
     if(row.size()!=2||row.value("colors").metaType().id()!=QMetaType::QVariantList)return false;
     const auto colors=row.value("colors").toList();
     if(colors.size()!=4)return false;
     for(const auto &color:colors)if(!validInteractionColor(color))return false;
     return true;
   }
   return false;
 }

// v1 appearance envelope; known consumer names are finite. Delivery eligibility
// is a separate installed-capability check performed by the editor.
inline const QStringList interactionConsumers(){return {"mind","mind.ia","vigia","welcome","orbe","island","quick","pager","hub","taskhover"};}
inline bool knownInteractionConsumer(const QString &s){return s=="general"||interactionConsumers().contains(s);}
inline bool colorInteractionScope(const QString &s){return s.startsWith("interaction.")&&knownInteractionConsumer(s.mid(QString("interaction.").size()));}
inline bool motionInteractionScope(const QString &s){return s.startsWith("motion.interaction.")&&knownInteractionConsumer(s.mid(QString("motion.interaction.").size()));}
inline bool interactionScope(const QString&s){return colorInteractionScope(s)||motionInteractionScope(s);}
inline bool validMotionNumber(const QString &key,const QVariant &raw){
 const int t=raw.metaType().id();
 if(t!=QMetaType::Double&&t!=QMetaType::Float&&t!=QMetaType::Int&&t!=QMetaType::UInt&&t!=QMetaType::LongLong&&t!=QMetaType::ULongLong)return false;
 const auto v=raw.toDouble();
 return qIsFinite(v)&&((key=="rimOpacity"&&v>=0.4&&v<=1.0)||(key=="speed"&&v>=0.75&&v<=1.5));
}
inline bool validMotionRow(const QVariant &raw){
 if(raw.metaType().id()!=QMetaType::QVariantMap)return false;
 const auto row=raw.toMap();
 for(auto it=row.cbegin();it!=row.cend();++it)if(!validMotionNumber(it.key(),it.value()))return false;
 return true;
}
inline bool validInteractionPreference(const QString &scope,const QVariant &raw){
 return colorInteractionScope(scope)?validInteractionRow(raw):motionInteractionScope(scope)?validMotionRow(raw):false;
}
