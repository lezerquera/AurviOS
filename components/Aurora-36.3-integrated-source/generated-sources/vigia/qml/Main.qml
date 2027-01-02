import QtQuick
import QtQuick.Window
import QtCore as Core
import QtQuick.Controls as C
import Aurvi.Studio 1.0 as Studio
import org.kde.kirigami as Kirigami
Window {
 id: win
 readonly property bool appMotionAllowed: Kirigami.Units.longDuration > 1
 Studio.InteractionResolver { id: interaction; consumer: "vigia"; reportLocal: false; reportGeneral: false }
 width:1320;height:744;minimumWidth:900;minimumHeight:510;visible:true
 title:qsTr("Aurvi Vigía — live monitoring");color:"transparent"
 flags: Qt.Window
 property bool compositorGlass: false
 property bool glassEnabled: true
 readonly property bool liveGlass: compositorGlass && glassEnabled
 // Qt already accounts for screen DPI. Never magnify the reference UI beyond its normal window size.
 readonly property real uiScale: Math.min(0.8, width/1648, height/928)
 property bool runtimeActive: false
 property bool minimizeRequested: false
 onVisibilityChanged: if (visibility!==Window.Minimized && visibility!==Window.Hidden) minimizeRequested=false
 onActiveChanged: if(active) minimizeRequested=false
 property bool motion: false
 property bool mapMotion: true
 Core.Settings {
  category: "Appearance"
  property alias backgroundAurora: win.motion
  property alias sensoryAurora: win.mapMotion
  property alias compositorGlassEnabled: win.glassEnabled
 }
 // Session-wide deduplication, even when the map Loader is recreated.
 property double lastPresentedCheck: 0
 property real phase: 0
 property string notice: ""
 property string selected: "Vigía del sistema"
 Component.onCompleted: telemetry.setPage(selected)
 onSelectedChanged: telemetry.setPage(selected)
 function localizedPage(page) {
  if(page==="Almacenamiento")return qsTr("Storage")
  if(page==="Historial")return qsTr("History")
  if(page==="Procesos")return qsTr("Processes")
  if(page==="Recursos")return qsTr("Resources")
  if(page==="Red")return qsTr("Network")
  if(page==="Sensores")return qsTr("Sensors")
  if(page==="Vigía del sistema")return qsTr("System Vigía")
  return page
 }
 property int period: 60
 C.Dialog {id:settings;title:qsTr("Preferences and diagnostics");modal:true;anchors.centerIn:parent;width:490;standardButtons:C.Dialog.Close
  Column {width:parent.width;spacing:10
   C.CheckBox {text:qsTr("Background Aurora animation");checked:win.motion;onToggled:win.motion=checked}
   C.CheckBox {text:qsTr("Sensory map Aurora");checked:win.mapMotion;onToggled:win.mapMotion=checked}
   C.CheckBox {text:qsTr("Compositor glass");checked:win.glassEnabled;onToggled:win.glassEnabled=checked}
   VigiaInteractionButton {appSpec:interaction.spec;appMotionAllowed:win.appMotionAllowed;text:qsTr("Export metrics as JSON (Documents)");onClicked:win.notice=monitorControl.exportReport(telemetry.values,telemetry.senses)}
   Label {width:parent.width;wrapMode:Text.WordWrap;text:qsTr("The report contains available numeric metrics and temperatures; it does not include processes or network traffic.")}
  }
 }
 C.Dialog {id:processConfirm;property int pid:0;property string start:"";property string procName:"";property bool force:false;title:force?qsTr("Force quit"):qsTr("End process");modal:true;anchors.centerIn:parent;standardButtons:C.Dialog.Ok|C.Dialog.Cancel
  Label {width:420;wrapMode:Text.WordWrap;text:qsTr("Send signal to ")+processConfirm.procName+" (PID "+processConfirm.pid+qsTr(")? You may lose unsaved work.")}
  onAccepted:win.notice=monitorControl.signalProcess(pid,start,force)
 }

 function processCpu(v) { return v<0 ? "—" : v.toFixed(1)+" %" }
 function processRam(v) { return v<0 ? "—" : (v/1048576).toFixed(1)+" MiB" }
 function val(id) { let v=telemetry.values[id]; return typeof v === "number" ? v : -1 }
 function pct(id) { let v=val(id); return v<0 ? "—" : Math.round(v)+" %" }
 function history(id, seconds) { let a=telemetry.histories[id] || []; let n=seconds/2+1; let result=a.slice(-n); while(result.length<n) result.unshift(-1); return result }
 function capacity(prefix) { let u=val(prefix+"/used"), t=val(prefix+"/total"); return u<0 || t<=0 ? qsTr("Unavailable") : (u/1073741824).toFixed(1)+" / "+(t/1073741824).toFixed(1)+" GiB" }
 function temp(key) { let t=telemetry.senses[key]; return typeof t === "number" ? t.toFixed(0)+" °C" : "— °C" }
 function networkState() { let n=telemetry.senses.network; if(!n) return qsTr("No data"); if(n.indexOf("CONNECTED_")===0) return qsTr("Connected"); if(n==="DISCONNECTED") return qsTr("Disconnected"); return qsTr("Partial status") }
 property color green: "#40ffa6"
 property color cyan: "#4dd8ff"
 property color violet: "#cc66ff"
 Timer { interval:66;running:win.appMotionAllowed && win.motion && win.runtimeActive && !labNoAurora;repeat:true;onTriggered:win.phase+=.022 }
 ShaderEffect {
  anchors.fill: parent
  property size surfaceSize: Qt.size(width, height)
  property vector4d clipFrame: Qt.vector4d(windowFrame.x - x, windowFrame.y - y, windowFrame.width, windowFrame.height)
  property real clipRadius: windowFrame.radius
  property real sidebar: 0
  property real glassAlpha: win.liveGlass ? .79 : 1
  fragmentShader: "qrc:/shaders/ambient.frag.qsb"
 }
 // Sidebar background is in window coordinates, not the centered design canvas.
 ShaderEffect {
  x: 0; y: Math.max(0, (win.height-design.height*design.scale)/2+55*design.scale)
  width: 190*design.scale
  height: win.height-y
  property size surfaceSize: Qt.size(width, height)
  property vector4d clipFrame: Qt.vector4d(windowFrame.x - x, windowFrame.y - y, windowFrame.width, windowFrame.height)
  property real clipRadius: windowFrame.radius
  property real sidebar: 1
  property real glassAlpha: win.liveGlass ? .25 : .88
  fragmentShader: "qrc:/shaders/ambient.frag.qsb"
  Rectangle {anchors.right:parent.right; width:1; height:Math.max(0, parent.height - windowFrame.y); color:"#555b6378"}
 }
 Timer { id: noticeTimer; interval:3500; onTriggered:win.notice="" }
 onNoticeChanged: { if(notice!=="") noticeTimer.restart(); else noticeTimer.stop() }
 Item { id:design; width:win.width/win.uiScale;height:win.height/win.uiScale;anchors.centerIn:parent;scale:win.uiScale
  readonly property real extraHeight: Math.max(0, height-928)
  readonly property real activityHeight: 326+extraHeight
  readonly property real lowerY: 777+extraHeight
  readonly property real mainX: 207
  readonly property real rightX: width-440
  readonly property real leftWidth: rightX-mainX-14
  readonly property real cardWidth: (leftWidth-39)/4
  Rectangle {anchors.fill:parent;radius:0;color:"transparent"}
  Aurora {x:design.mainX+440;y:48;width:design.width-design.mainX-498;height:123;phase:win.phase;intensity:.78}
  Aurora {x:design.mainX;y:design.height-78;width:design.width-design.mainX-18;height:70;phase:win.phase+1.3;intensity:.58}

  Rectangle {x:4;y:4;width:design.width-8;height:51;radius:25;color:"#99101015"}
  Rectangle {x:6;y:54;width:design.width-12;height:1;color:"#393942"}
  ThemeIcon {x:16;y:13;width:34;height:34;iconName:"capsule";logo:true;fallback:"capsule";ink:win.cyan}
  Label {x:62;y:12;height:32;text:telemetry.status.toUpperCase() + " · " + Qt.application.version;font.pixelSize:13;color:"#b8c8dd";font.letterSpacing:1}
  Column {x:9;y:131;spacing:7
   Repeater {model:[{t:"Vigía del sistema",g:"orbita"},{t:"Recursos",g:"pulse"},{t:"Procesos",g:"list"},{t:"Almacenamiento",g:"disk"},{t:"Red",g:"wifi"},{t:"Sensores",g:"temp"},{t:"Historial",g:"history"}]
    delegate:Item {id: navCard; required property var modelData;width:172;height:51;activeFocusOnTab:true;Accessible.role:Accessible.Button;Accessible.name:win.localizedPage(modelData.t)
     Glass {anchors.fill:parent;visible:win.selected===modelData.t;tint:win.cyan;strength:.75;corner:15}
     Rectangle {anchors.fill:parent;radius:15;color:"transparent";border.color:"#f0faff";border.width:2;visible:navCard.activeFocus}
     Studio.InteractionRim {anchors.fill:parent;corner:15;spec:interaction.spec;active:navCard.enabled&&(nav.containsMouse||nav.pressed);suppressed:navCard.activeFocus||win.selected===modelData.t||!navCard.enabled;pressed:nav.pressed;motionAllowed:win.appMotionAllowed}
     Keys.onReturnPressed: {win.selected=modelData.t;win.notice=""}
     Keys.onSpacePressed: {win.selected=modelData.t;win.notice=""}
     Glyph {x:12;y:12;width:27;height:27;name:modelData.g;visible:modelData.g!=="orbita"}
     Image {x:10;y:10;width:31;height:31;visible:modelData.g==="orbita";source:"qrc:/packaging/capsule-vigia-ui.svg";sourceSize.width:64;sourceSize.height:64;smooth:true}
     Label {x:47;height:parent.height;text:win.localizedPage(modelData.t);font.pixelSize:modelData.t==="Vigía del sistema"?13:15}
     MouseArea {id:nav;anchors.fill:parent;hoverEnabled:true;onClicked:{win.selected=modelData.t;win.notice=""}}
    }
   }
  }
  Rectangle {x:design.mainX+22;y:76;width:75;height:75;radius:38;color:"#141722";border.width:2;border.color:win.cyan
   Glyph {anchors.centerIn:parent;width:50;height:50;name:"pulse";visible:win.selected!=="Vigía del sistema";ink:win.cyan;weight:2.2}
   Image {anchors.centerIn:parent;width:57;height:57;visible:win.selected==="Vigía del sistema";source:"qrc:/packaging/capsule-vigia-ui.svg";sourceSize.width:128;sourceSize.height:128;smooth:true}
  }
  Label {x:design.mainX+122;y:71;text:win.localizedPage(win.selected);font.pixelSize:37;font.weight:Font.Bold}
  Label {x:design.mainX+124;y:120;text:win.selected==="Vigía del sistema"?qsTr("Live monitoring · Senses in real time"):qsTr("Aurvi Vigía · telemetry and diagnostics");font.pixelSize:21;color:"#c7d6e9"}
  Repeater {model:["bell","gear"]
   delegate:Item {id:toolCard;required property string modelData;required property int index;Accessible.role:Accessible.Button;Accessible.name:index===0?"Vigía":qsTr("Preferences and diagnostics");x:design.width-152+index*69;y:80;width:49;height:47;activeFocusOnTab:true
    Glass {anchors.fill:parent;corner:15}
    Rectangle {anchors.fill:parent;radius:15;color:"transparent";border.color:"#f0faff";border.width:2;visible:toolCard.activeFocus}
    Studio.InteractionRim {anchors.fill:parent;corner:15;spec:interaction.spec;active:toolCard.enabled&&(toolHit.containsMouse||toolHit.pressed);suppressed:toolCard.activeFocus||!toolCard.enabled;pressed:toolHit.pressed;motionAllowed:win.appMotionAllowed}
    Glyph {anchors.centerIn:parent;name:modelData;width:29;height:29}
    Keys.onReturnPressed:{if(index===0)win.selected="Vigía";else settings.open()}
    Keys.onSpacePressed:{if(index===0)win.selected="Vigía";else settings.open()}
    MouseArea {id:toolHit;anchors.fill:parent;hoverEnabled:true;onClicked:{if(index===0)win.selected="Vigía";else settings.open()}}
   }
  }
  Loader {visible:active;active:!labNoViews && win.selected==="Vigía del sistema";x:design.mainX;y:168;width:design.width-design.mainX-21;height:691+design.extraHeight;z:12;sourceComponent:Component {VigiaMap {appSpec:interaction.spec;appMotionAllowed:win.appMotionAllowed;dataSource:telemetry;coreSource:coreStatus;animate:win.mapMotion && !labNoAurora;lastPresentedCheck:win.lastPresentedCheck;onCheckObserved:function(stamp){win.lastPresentedCheck=Math.max(win.lastPresentedCheck,stamp)};onAnimationRequested:function(enabled){win.mapMotion=enabled};windowActive:win.runtimeActive;onNavigate:function(page){win.selected=page}}}}
  Loader {visible:active;active:!labNoViews && win.selected==="Vigía";x:design.mainX;y:168;width:design.width-design.mainX-21;height:691+design.extraHeight;z:11;sourceComponent:Component {CoreView {appSpec:interaction.spec;appMotionAllowed:win.appMotionAllowed;cyan:win.cyan;violet:win.violet;onCloseRequested:win.selected="Vigía del sistema"}}}
  Loader {visible:active;active:!labNoViews && ["Almacenamiento","Red","Sensores","Historial"].indexOf(win.selected)>=0;x:design.mainX;y:168;width:design.width-design.mainX-21;height:691+design.extraHeight;z:10;sourceComponent:Component {DiagnosticsView {appSpec:interaction.spec;appMotionAllowed:win.appMotionAllowed;page:win.selected;dataSource:telemetry;green:win.green;cyan:win.cyan;violet:win.violet}}}
  Loader {visible:active;active:!labNoViews && win.selected==="Recursos";x:design.mainX;y:168;width:design.width-design.mainX-21;height:691+design.extraHeight;z:10;sourceComponent:Component {ResourcesView {dataSource:telemetry;green:win.green;cyan:win.cyan;violet:win.violet}}}
  Item {id: processView;visible:!labNoViews && win.selected==="Procesos";x:design.mainX;y:168;width:design.width-design.mainX-21;height:691+design.extraHeight;z:10
   property string order: "cpu"
   Rectangle {anchors.fill:parent;radius:23;color:"#171923";border.color:"#424959"}
   Label {x:24;y:16;text:qsTr("Processes");font.pixelSize:29;font.weight:Font.DemiBold}
   Label {x:24;y:59;text:processes.ready ? processes.rows.length+qsTr(" visible processes · CPU: percentage of total capacity · RAM: RSS") : qsTr("Calculating first sample…");color:"#b5bed0";font.pixelSize:15}
   C.TextField {id: filter;x:24;y:95;width:350;height:42;placeholderText:qsTr("Search name or PID");color:"#f3f5ff";font.pixelSize:17;background:Rectangle {radius:13;color:"#202432";border.color:"#535b70"}}
   Row {x:400;y:95;spacing:8
    Repeater {model:[{label:"CPU",key:"cpu"},{label:qsTr("Memory"),key:"rss"},{label:qsTr("Name"),key:"name"}]
     delegate:Rectangle {id:sortCard;required property var modelData;Accessible.role:Accessible.Button;Accessible.name:modelData.label;width:120;height:42;radius:21;activeFocusOnTab:true;color:processView.order===modelData.key?"#29414c":"#202432";border.color:sortCard.activeFocus?"#f0faff":processView.order===modelData.key?win.cyan:"#535b70";border.width:sortCard.activeFocus?2:1
      Label {anchors.centerIn:parent;text:modelData.label}
      Studio.InteractionRim {anchors.fill:parent;corner:sortCard.radius;spec:interaction.spec;active:sortCard.enabled&&(sortHit.containsMouse||sortHit.pressed);suppressed:sortCard.activeFocus||processView.order===modelData.key||!sortCard.enabled;pressed:sortHit.pressed;motionAllowed:win.appMotionAllowed}
      Keys.onReturnPressed:processView.order=modelData.key
      Keys.onSpacePressed:processView.order=modelData.key
      MouseArea {id:sortHit;anchors.fill:parent;hoverEnabled:true;onClicked:processView.order=modelData.key}
     }
    }
   }
   Rectangle {x:24;y:153;width:parent.width-48;height:38;radius:8;color:"#353440"
    Label {x:12;height:38;text:"PID"}
    Label {x:130;height:38;text:qsTr("Process")}
    Label {x:parent.width-280;height:38;text:"CPU"}
    Label {x:parent.width-140;height:38;text:qsTr("RSS memory")}
   }
   ListView {id: processList;x:24;y:195;width:parent.width-48;height:parent.height-215;clip:true;spacing:1
    model: {if(!processView.visible || !win.runtimeActive)return [];let query=filter.text.toLowerCase().trim();let rows=processes.rows.filter(r=>!query || r.name.toLowerCase().indexOf(query)>=0 || String(r.pid).indexOf(query)>=0);let key=processView.order;if(key==="name")rows.sort((a,b)=>a.name.localeCompare(b.name));else rows.sort((a,b)=>b[key]-a[key]);return rows}
    C.ScrollBar.vertical: C.ScrollBar {}
    delegate:Rectangle {required property var modelData;width:processList.width-14;height:38;radius:5;color:index%2?"#20232d":"#1a1d27"
     required property int index
     Label {x:12;height:38;text:modelData.pid;font.pixelSize:15}
     Label {x:130;width:Math.max(50,parent.width-580);height:38;text:modelData.name;elide:Text.ElideRight;font.pixelSize:16}
     Label {x:parent.width-266;width:105;height:38;text:win.processCpu(modelData.cpu);horizontalAlignment:Text.AlignRight}
     Label {x:parent.width-126;width:112;height:38;text:win.processRam(modelData.rss);horizontalAlignment:Text.AlignRight}
     VigiaInteractionButton {appSpec:interaction.spec;appMotionAllowed:win.appMotionAllowed;x:parent.width-410;width:120;height:36;text:qsTr("Actions");onClicked:{processConfirm.pid=modelData.pid;processConfirm.start=modelData.start;processConfirm.procName=modelData.name;processMenu.popup()}
      C.Menu {id:processMenu;C.MenuItem {text:qsTr("End");onTriggered:{processConfirm.force=false;processConfirm.open()}} C.MenuItem {text:qsTr("Force quit");onTriggered:{processConfirm.force=true;processConfirm.open()}}}
     }
    }
   }
  }
  Rectangle {visible:win.notice!=="";x:(design.width-width)/2;y:design.height-62;width:900;height:45;radius:12;color:"#f017171e";border.color:win.cyan;z:20
   Label {anchors.centerIn:parent;text:win.notice;font.pixelSize:17}
   MouseArea {anchors.fill:parent;onClicked:win.notice=""}
  }

 }
 Item { id:windowFrame; anchors.fill:parent; readonly property real radius: 0 }
 Shortcut {sequence:"Esc";onActivated:{if(settings.visible)settings.close();else if(processConfirm.visible)processConfirm.close();else if(win.selected==="Vigía")win.selected="Vigía del sistema";else win.notice=""}}
 Shortcut {sequence:"Ctrl+B";onActivated:{win.glassEnabled=!win.glassEnabled;win.notice=win.liveGlass?qsTr("Aurora glass 0.7 · blur requested"):qsTr("Opaque background · comparison")}}
 Shortcut {sequence:"Ctrl+M";onActivated:win.motion=!win.motion}
 // Native compositor resize, no privileged operations.
}
