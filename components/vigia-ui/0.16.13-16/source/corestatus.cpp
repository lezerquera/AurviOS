#include <QCoreApplication>
#include "corestatus.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QFile>
#include <QDir>
#include <QDateTime>
#include <QRegularExpression>
CoreStatus::CoreStatus(QObject *parent):QObject(parent){
 timer.setInterval(20000); deadline.setSingleShot(true); deadline.setInterval(4000);
 connect(&timer,&QTimer::timeout,this,&CoreStatus::refresh);
 connect(&deadline,&QTimer::timeout,this,[this]{fail(QCoreApplication::translate("VigiaBackend", "Request timed out"));child.kill();});
 connect(&child,&QProcess::errorOccurred,this,[this](QProcess::ProcessError){deadline.stop();fail(QCoreApplication::translate("VigiaBackend", "Could not contact Core"));});
 connect(&child,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus exit){
  deadline.stop(); child.readAllStandardError(); if(!active){child.readAllStandardOutput();return;}
  QJsonParseError error; const auto doc=QJsonDocument::fromJson(child.readAllStandardOutput(),&error);
  if(exit!=QProcess::NormalExit||code!=0||error.error!=QJsonParseError::NoError||!doc.isObject()){fail(QCoreApplication::translate("VigiaBackend", "Core unavailable or invalid response"));return;}
  const auto obj=doc.object();
  if(!reading){if(obj.value("ready")!=QJsonValue(true)){fail(QCoreApplication::translate("VigiaBackend", "Core is not ready"));return;}reading=true;start("--read");return;}
  if(obj.value("version").toInt()!=1||!obj.value("vigia").isObject()||!obj.value("ai").isObject()){fail(QCoreApplication::translate("VigiaBackend", "Incompatible Core contract"));return;}
  data=obj.toVariantMap();
  QFile report(QDir::homePath()+QStringLiteral("/.config/capsule-agent/vigia.json"));
  targets.clear();
  if(report.open(QIODevice::ReadOnly)){
   const auto bytes=report.read(256*1024+1);
   if(bytes.size()<=256*1024)
    targets=matchDiagnosticTargets(obj.value("vigia").toObject(),QJsonDocument::fromJson(bytes).object());
  }
  message=QCoreApplication::translate("VigiaBackend", "Last Core check successful");emit changed();
 });
 openerDeadline.setSingleShot(true);
 openerDeadline.setInterval(10000);
 connect(&opener,&QProcess::stateChanged,this,&CoreStatus::diagnosticChanged);
 connect(&openerDeadline,&QTimer::timeout,this,[this]{opener.kill();});
 connect(&opener,&QProcess::errorOccurred,this,[this](QProcess::ProcessError){
  openerDeadline.stop();
  diagnosticMessage=QCoreApplication::translate("VigiaBackend", "Could not open the local diagnosis in Island.");
  emit diagnosticChanged();
 });
 connect(&opener,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus exit){
  openerDeadline.stop();
  diagnosticMessage=exit==QProcess::NormalExit&&code==0
   ? QCoreApplication::translate("VigiaBackend", "Diagnosis requested in Island.")
   : QCoreApplication::translate("VigiaBackend", "Could not open the diagnosis in Island. Refresh the status if the issue changed.");
  emit diagnosticChanged();
 });
 opener.setStandardOutputFile(QProcess::nullDevice());
 opener.setStandardErrorFile(QProcess::nullDevice());
}
void CoreStatus::fail(const QString &reason){data.clear();targets.clear();message=reason;emit changed();}
void CoreStatus::start(const QString &arg){child.setProgram("/usr/bin/capsule-core");child.setArguments({arg});child.start();deadline.start();}
void CoreStatus::refresh(){if(!active||child.state()!=QProcess::NotRunning)return;reading=false;start("--health");}
void CoreStatus::setVisible(bool enabled){if(active==enabled)return;active=enabled;if(enabled){timer.start();refresh();}else{timer.stop();deadline.stop();fail(QCoreApplication::translate("VigiaBackend", "Check paused"));if(child.state()!=QProcess::NotRunning)child.kill();}}

QVariantMap CoreStatus::matchDiagnosticTargets(const QJsonObject &vigia, const QJsonObject &report)
{
 const auto checked=vigia.value("last_check").toDouble();
 if(checked<=0 || report.value("checked_at").toDouble()!=checked) return {};
 QVariantMap matched;
 const auto checks=report.value("checks").toArray();
 for(const auto &value:vigia.value("alerts").toArray()){
  const auto alert=value.toObject();
  const auto incident=alert.value("id").toString();
  const bool service=incident=="services:system" || incident=="services:user";
  if(!service && incident!="processes:memory" && incident!="health:pulse" && incident!="memory") continue;
  for(const auto &entry:checks){
   const auto row=entry.toObject();
   const auto episode=row.value("episode_id").toString();
   const auto revision=row.value("episode_revision").toString();
   if(row.value("id").toString()!=incident || row.value("status").toString()!="alert" ||
      row.value("message")!=alert.value("message") || row.value("severity")!=alert.value("severity") ||
      !QRegularExpression("^vigia:"+incident+":[0-9]{1,12}$").match(episode).hasMatch() ||
      !QRegularExpression("^vigia-transition:[0-9]{1,16}$").match(revision).hasMatch() ||
      vigia.value("attention").toObject().value(episode).toString()!=revision) continue;
   QVariantList rows;
   if(service){
    for(const auto &item:row.value("units").toArray()){
     const auto unit=item.toString();
     if(unit.endsWith(".service"))
      rows.push_back(QVariantMap{{"episode",episode},{"revision",revision},{"unit",unit}});
    }
   }else{
    rows.push_back(QVariantMap{{"episode",episode},{"revision",revision},{"unit",QStringLiteral("")}});
   }
   matched.insert(incident,rows);
   break;
  }
 }
 return matched;
}

void CoreStatus::openDiagnostic(const QString &incident, const QString &episode, const QString &unit, const QString &revision)
{
 if(openingDiagnostic()) return;
 const auto current=data.value("vigia").toMap().value("last_check").toDouble();
 const auto age=QDateTime::currentMSecsSinceEpoch()/1000.0-current;
 const auto options=targets.value(incident).toList();
 if(current>0 && age>=0 && age<=900 && options.contains(QVariantMap{{"episode",episode},{"revision",revision},{"unit",unit}})){
  diagnosticMessage.clear();
  opener.start(QStringLiteral("/usr/bin/capsule-ai-native"),
               {QStringLiteral("--open-vigia"),incident,episode,unit,revision});
  openerDeadline.start();
 }else{
  diagnosticMessage=QCoreApplication::translate("VigiaBackend", "The issue has changed. Refresh its status to identify it.");
 }
 emit diagnosticChanged();
}
