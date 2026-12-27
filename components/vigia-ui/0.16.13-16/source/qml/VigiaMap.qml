import QtQuick
import QtQuick.Controls as C
Item {
 id: root
 required property var dataSource
 required property var coreSource
 property bool animate: true
 property bool windowActive: true
 signal navigate(string page)
 signal animationRequested(bool enabled)
 property real phase: 0
 // Start on the first visible cadence. Clock only during the one-shot reveal.
 property real eyeOpenedAt: -1
 property real eyeFormation: 0
 property double now: Date.now()/1000
 // A manifestation can happen periodically as identity, and more strongly when a new report arrives.
 property double lastPresentedCheck: 0
 signal checkObserved(double stamp)
 property bool manifestationReady: false
 property real manifestationStart: -1
 property real pulsePeriod: 30
 property real pulseLeadIn: 2.3
 property real pulseHold: 2.0
 property real pulseFade: 2.7
 readonly property double checkStamp: Number(report.last_check || 0)
 readonly property real manifestationElapsed: manifestationStart < 0 ? -1 : phase-manifestationStart
 function eased(x) {let u=Math.max(0,Math.min(1,x));return u*u*(3-2*u)}
 function pulseShape(t, a, b, c) {
  if(t < 0) return 0
  return eased(t/a) * (1 - eased((t-(a+b))/c))
 }
 readonly property real periodicElapsed: ((phase % pulsePeriod) + pulsePeriod) % pulsePeriod
 readonly property real periodicManifestation: (!animate || !windowActive || !visible || !fresh) ? 0 : 0.62 * pulseShape(periodicElapsed, pulseLeadIn, pulseHold, pulseFade)
 readonly property real eventManifestation: (!animate || !windowActive || !fresh || manifestationElapsed<0) ? 0 : pulseShape(manifestationElapsed, 1.8, 1.6, 3.0)
 readonly property real manifestation: Math.max(periodicManifestation, eventManifestation)
 function observeCheck() {
  if(!manifestationReady)return
  let stamp=checkStamp, seconds=Date.now()/1000-stamp
  if(!isFinite(stamp)||stamp<=0||seconds<0||seconds>900){manifestationStart=-1;return}
  if(stamp<=lastPresentedCheck)return
  checkObserved(stamp)
  if(animate&&windowActive&&visible)manifestationStart=phase
 }
 onCheckStampChanged: observeCheck()
 onAnimateChanged: if(!animate)manifestationStart=-1
 onWindowActiveChanged: if(!windowActive)manifestationStart=-1
 Component.onCompleted: {manifestationReady=true;observeCheck()}
 readonly property var report: coreSource.snapshot.vigia || ({})
 readonly property var alerts: report.alerts || []
 readonly property real age: now-Number(report.last_check||0)
 readonly property bool fresh: Number(report.last_check)>0 && age>=0 && age<=900
 readonly property bool critical: {if(!fresh)return false;for(let a of alerts){if(a.severity==="critical")return true}return false}
 readonly property bool warning: {if(!fresh)return false;for(let a of alerts){if(a.severity==="warning")return true}return false}
 readonly property color stateInk: !fresh?"#8593a7":critical?"#ff717b":warning?"#e9b95c":alerts.length?"#4dd8ff":report.state==="ok"?"#40ffa6":"#a4b6c8"
 readonly property string stateText: !fresh?qsTr("No current report"):critical?qsTr("Critical issue"):alerts.length?qsTr("Published issues"):report.state==="ok"?qsTr("No published alerts"):qsTr("Status: ")+(report.state||qsTr("unknown"))
 property color green: "#40ffa6"
 property color cyan: "#4dd8ff"
 property color violet: "#cc66ff"
 function value(k){let v=dataSource.values[k];return typeof v==="number"&&isFinite(v)&&v>=0?v:-1}
 function percent(k){let v=value(k);return v<0||v>100?"—":Math.round(v)+" %"}
 function ratio(k){let v=value(k);return v<0||v>100?-1:v/100}
 function fmt(n){if(n<0)return "—";let units=["B","KiB","MiB","GiB","TiB"],i=0;while(n>=1024&&i<4){n/=1024;i++}return n.toFixed(i===0?0:1)+" "+units[i]}
 function networkLabel(){let n=String(dataSource.senses.network||"");if(n==="CONNECTED_GLOBAL")return qsTr("Global connection");if(n==="CONNECTED_SITE")return qsTr("Site connection");if(n==="CONNECTED_LOCAL")return qsTr("Local connection");if(n==="DISCONNECTED")return qsTr("Disconnected");if(n==="CONNECTING")return qsTr("Connecting");return n?qsTr("Partial status"):qsTr("No data")}
 function rate(k){let v=value(k);return v<0?"—":fmt(v)+"/s"}
 function sumRates(a,b){let x=value(a),y=value(b);return x<0||y<0?-1:x+y}
 function flowRate(a,b,reference){let v=sumRates(a,b);return v<0?-1:Math.min(1,Math.log(1+v/65536)/Math.log(1+reference/65536))}
 function temp(k){let v=dataSource.senses[k];return typeof v==="number"&&isFinite(v)?Math.round(v)+" °C":"— °C"}
 function capacity(k){let u=value(k+"/used"),t=value(k+"/total");return u<0||t<=0?"—":(u/1073741824).toFixed(1)+" / "+(t/1073741824).toFixed(1)+" GiB"}
 function series(k){return (dataSource.histories[k]||[]).slice(-16)}
 function quality(k){let s=dataSource.senses.coverage||({});return s[k]==="KNOWN"?1:s[k]==="PARTIAL"?.45:-1}
 function sensedText(k){let q=quality(k);return q===1?qsTr("Current"):q>0?qsTr("Partial"):qsTr("No data")}
 readonly property int sensesKnown: sensesList.reduce((n,s)=>n + (quality(s.k)===1 ? 1 : 0), 0)
 readonly property int sensesAvailable: sensesList.reduce((n,s)=>n + (quality(s.k)>=0 ? 1 : 0), 0)
 readonly property bool allSensesKnown: sensesKnown===sensesList.length
 function since(){if(!fresh)return qsTr("No current check");let t=Math.floor(age);return t<60?qsTr("Ago: ")+t+" s":qsTr("Ago: ")+Math.floor(t/60)+" min"}
 readonly property real cpu:ratio("cpu/all/usage")
 readonly property real gpu:ratio("gpu/all/usage")
 readonly property real ram:ratio("memory/physical/usedPercent")
 readonly property real disk:flowRate("disk/all/read","disk/all/write",268435456)
 readonly property real net:flowRate("network/all/download","network/all/upload",33554432)
 // Visual modulation only: not a health score.
 readonly property real energy: {let a=[cpu,gpu,ram,disk,net].filter(v=>v>=0);return a.length?a.reduce((x,y)=>x+y,0)/a.length:0}
 readonly property var sensesList:[{k:"temperature",n:qsTr("Thermal"),g:"temp",c:violet},{k:"network.state",n:qsTr("Network"),g:"wifi",c:cyan},{k:"device.storage",n:qsTr("Drives"),g:"disk",c:green},{k:"power.source",n:qsTr("Power"),g:"speed",c:green},{k:"session.locked",n:qsTr("Session"),g:"shield",c:cyan},{k:"input.idle_threshold",n:qsTr("Input"),g:"pulse",c:violet}]
 function sensePortX(index){return sensesCard.x+sensesRow.x+49+index*98}
 readonly property real sensePortY:sensesCard.y+sensesCard.height
 Timer {interval:34;repeat:true;running:root.animate&&root.windowActive&&root.visible
  onTriggered: {
   root.phase+=.034
   if(root.eyeFormation<1.13) {
    const stamp=Date.now()
    if(root.eyeOpenedAt<0 || stamp<root.eyeOpenedAt) root.eyeOpenedAt=stamp
    root.eyeFormation=Math.max(root.eyeFormation, Math.min(1.13, (stamp-root.eyeOpenedAt)/1320))
   }
  }
 }
 Timer {interval:1000;repeat:true;running:root.windowActive&&root.visible;onTriggered:root.now=Date.now()/1000}
 Rectangle {anchors.fill:parent;anchors.margins:-2;x:0;y:10;radius:26;color:"#13000000"}
 Rectangle {anchors.fill:parent;radius:24;color:"#e6111520";border.color:"#41495b"}
 // Permanent right-hand diagnostic panel. Resize the map, never relocate the panel.
 readonly property real sideWidth: Math.min(392,Math.max(330,width*.255))
 Item {id:mapArea;x:10;y:8
  width:root.width-root.sideWidth-30
  height:root.height-76
  clip:true
  Item {id:scene;width:1040;height:620;anchors.centerIn:parent;scale:Math.min(mapArea.width/width,mapArea.height/height,1.13)
   readonly property real coreX:520
   readonly property real coreY:326
   readonly property real coreSize:300
   readonly property real coreRadius:coreSize*.35
   // Quiet field geometry. Flows use actual per-source values, not a fabricated bus topology.
   Item {x:120;y:68;width:800;height:500;opacity:.23
    Aurora {anchors.fill:parent;phase:root.phase*.3;tint:root.cyan;intensity:.4}
   }
   Rectangle {x:190;y:105;width:660;height:440;radius:220;color:"transparent";border.color:"#243a5268"}
   Rectangle {x:260;y:145;width:520;height:360;radius:180;color:"transparent";border.color:"#23415b76"}
   Rectangle {x:346;y:190;width:348;height:270;radius:135;color:"transparent";border.color:"#263f576e"}
   Aurora {x:48;y:502;width:944;height:115;phase:root.phase*.24;intensity:.24}
   // Ports remain at the exact capsule-edge coordinates.
   SensoryFlow {id:cpuFlow;sx:cpuNode.x+cpuNode.connectorX;sy:cpuNode.y+cpuNode.connectorY;ex:scene.coreX-9;ey:scene.coreY-8;coreX:scene.coreX;coreY:scene.coreY;coreRadius:scene.coreRadius;outwardAngle:0;level:root.cpu;phase:root.phase;bend:32;tint:root.green}
   SensoryFlow {id:ramFlow;sx:ramNode.x+ramNode.connectorX;sy:ramNode.y+ramNode.connectorY;ex:scene.coreX-10;ey:scene.coreY+8;coreX:scene.coreX;coreY:scene.coreY;coreRadius:scene.coreRadius;outwardAngle:0;level:root.ram;phase:root.phase;bend:-26;tint:root.violet}
   SensoryFlow {id:gpuFlow;sx:gpuNode.x+gpuNode.connectorX;sy:gpuNode.y+gpuNode.connectorY;ex:scene.coreX+9;ey:scene.coreY-8;coreX:scene.coreX;coreY:scene.coreY;coreRadius:scene.coreRadius;outwardAngle:180;level:root.gpu;phase:root.phase;bend:-32;tint:root.cyan}
   SensoryFlow {id:netFlow;sx:netNode.x+netNode.connectorX;sy:netNode.y+netNode.connectorY;ex:scene.coreX+10;ey:scene.coreY+8;coreX:scene.coreX;coreY:scene.coreY;coreRadius:scene.coreRadius;outwardAngle:180;level:root.net;phase:root.phase;bend:26;tint:root.cyan}
   SensoryFlow {id:diskFlow;sx:diskNode.x+diskNode.connectorX;sy:diskNode.y+diskNode.connectorY;ex:scene.coreX;ey:scene.coreY+11;coreX:scene.coreX;coreY:scene.coreY;coreRadius:scene.coreRadius;outwardAngle:-90;level:root.disk;phase:root.phase;bend:24;tint:root.green}
   ShaderEffect {x:scene.coreX-scene.coreSize/2;y:scene.coreY-scene.coreSize/2;width:scene.coreSize;height:scene.coreSize
    property real phase:root.phase
    property real energy:root.energy
    property real manifestation:root.manifestation
    property color manifestationTint:root.stateInk
    property real pupilForm: root.animate ? root.eyeFormation : 1.13
    property real liveCoverage: root.fresh && root.sensesAvailable>0 ? 1 : 0
    fragmentShader:"qrc:/shaders/vigiacore.frag.qsb"
   }
   Repeater {model:[0,1]
    delegate: OrbitalFlow {
     anchors.fill:parent
     required property int modelData
     socketX:0;socketY:0;coreX:scene.coreX;coreY:scene.coreY;upper:modelData===0
     phase:root.phase*.65
     // Once a group has any evidence, one missing branch must not dim its arc.
     level:(upper ? Math.max(root.quality(root.sensesList[0].k),root.quality(root.sensesList[1].k),root.quality(root.sensesList[2].k))
                  : Math.max(root.quality(root.sensesList[3].k),root.quality(root.sensesList[4].k),root.quality(root.sensesList[5].k))) >= 0 ? 1 : -1
     joinedTint:upper ? "#68eacb" : "#aa8bff"
     statusTint:root.stateInk;attention:root.manifestation
     formation:root.animate ? root.eyeFormation : 1.13
    }
   }
   Repeater {model:root.sensesList
    delegate: OrbitalFlow {
     anchors.fill:parent
     required property var modelData
     required property int index
     branch:true;socketX:root.sensePortX(index);socketY:root.sensePortY
     coreX:scene.coreX;coreY:scene.coreY;upper:index<3
     phase:root.phase*.65;level:root.quality(modelData.k)
     tint:modelData.c;joinedTint:upper ? "#68eacb" : "#aa8bff"
    }
   }
   Item {x:scene.coreX-scene.coreRadius;y:scene.coreY-scene.coreRadius;width:scene.coreRadius*2;height:scene.coreRadius*2
    // The central hitbox and its accessibility semantics remain unchanged.
    Accessible.role: Accessible.Button
    Accessible.name: qsTr("Vigía · review evidence")
    Accessible.onPressAction: root.navigate("Vigía")
    activeFocusOnTab: true
    Keys.onReturnPressed: root.navigate("Vigía")
    Keys.onSpacePressed: root.navigate("Vigía")
    MouseArea {id:coreHit;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:root.navigate("Vigía")}
    C.ToolTip.visible: coreHit.containsMouse || activeFocus
    C.ToolTip.delay: 700
    C.ToolTip.text: qsTr("Vigía · review evidence")
   }
   Item {id:sensesCard;x:214;y:8;width:612;height:126
    Rectangle {anchors.fill:parent;anchors.margins:-1;y:8;radius:42;color:"#12000000"}
    Glass {anchors.fill:parent;corner:42;tint:root.cyan;strength:1}
    Label {anchors.horizontalCenter:parent.horizontalCenter;y:8;text:qsTr("Senses · system awareness");font.pixelSize:18;color:"#dfebf5";font.weight:Font.DemiBold}
    Row {id:sensesRow;x:12;y:38;spacing:0
     Repeater {model:root.sensesList
      delegate:Item {required property var modelData;width:98;height:72
       Rectangle {anchors.horizontalCenter:parent.horizontalCenter;width:34;height:34;radius:17;color:"#33202f41";border.color:root.quality(modelData.k)>=0?modelData.c:"#566273";border.width:1
        Glyph {anchors.centerIn:parent;width:19;height:19;name:modelData.g;ink:root.quality(modelData.k)>=0?modelData.c:"#8492a4"}
       }
       Label {y:36;width:parent.width;height:20;text:modelData.n;font.pixelSize:16;horizontalAlignment:Text.AlignHCenter}
       Label {visible:!root.allSensesKnown && root.quality(modelData.k)!==1;y:56;width:parent.width;height:16;text:root.sensedText(modelData.k);font.pixelSize:12;color:"#c4d4e3";horizontalAlignment:Text.AlignHCenter}
      }
     }
    }
    Label {anchors.horizontalCenter: parent.horizontalCenter; y: 104; width: parent.width-24; text: root.allSensesKnown ? (root.sensesKnown + "/" + root.sensesList.length + qsTr(" current")) : (root.sensesAvailable + "/" + root.sensesList.length + qsTr(" available · review stale sources")); font.pixelSize: 13; color: "#c4d4e3"; horizontalAlignment: Text.AlignHCenter}
   }
   // Each Senses channel also has a visible terminal on the lower glass edge.
   Repeater {model:root.sensesList
    delegate:Item {required property var modelData;required property int index
     x:root.sensePortX(index)-8;y:root.sensePortY-8;width:16;height:16
     readonly property color portInk:root.quality(modelData.k)>=0?modelData.c:"#748094"
     Rectangle {anchors.centerIn:parent;width:13;height:13;radius:6.5;color:"#151e2b";border.color:parent.portInk;opacity:.95}
     Rectangle {anchors.centerIn:parent;width:5;height:5;radius:2.5;color:parent.portInk}
    }
   }
   SensoryNode {id:cpuNode;x:24;y:160;outputSide:"east";name:qsTr("Processor");glyph:"cpu";ink:root.green;primary:root.percent("cpu/all/usage");secondary:(root.value("cpu/all/averageFrequency")>=0?Math.round(root.value("cpu/all/averageFrequency"))+" MHz · ":"")+root.temp("CPU");fraction:root.cpu;hasData:root.cpu>=0;samples:root.series("cpu/all/usage");onActivated:root.navigate("Recursos")}
   SensoryNode {id:ramNode;x:24;y:354;outputSide:"east";name:qsTr("RAM");glyph:"ram";ink:root.violet;primary:root.percent("memory/physical/usedPercent");secondary:root.capacity("memory/physical");fraction:root.ram;hasData:root.ram>=0;samples:root.series("memory/physical/usedPercent");onActivated:root.navigate("Recursos")}
   SensoryNode {id:gpuNode;x:730;y:160;outputSide:"west";name:qsTr("Graphics");glyph:"gpu";ink:root.cyan;primary:root.percent("gpu/all/usage");secondary:"VRAM "+root.fmt(root.value("gpu/all/usedVram"))+" · "+root.temp("GPU");fraction:root.gpu;hasData:root.gpu>=0;samples:root.series("gpu/all/usage");onActivated:root.navigate("Recursos")}
   SensoryNode {id:netNode;x:730;y:354;outputSide:"west";name:qsTr("Network · physical interfaces");glyph:"wifi";ink:root.cyan;primary:"↓ "+root.rate("network/all/download");secondary:"↑ "+root.rate("network/all/upload");tertiary:root.networkLabel();hasData:root.value("network/all/download")>=0||root.value("network/all/upload")>=0;signalAvailable:root.net>=0;onActivated:root.navigate("Red")}
   SensoryNode {id:diskNode;x:355;y:508;width:330;outputSide:"north";name:qsTr("Storage · system");glyph:"disk";ink:root.green;primary:root.percent("disk/root/usedPercent")+qsTr(" used");secondary:qsTr("R: ")+root.rate("disk/all/read")+qsTr(" · W: ")+root.rate("disk/all/write");tertiary:root.capacity("disk/root");fraction:root.ratio("disk/root/usedPercent");hasData:root.ratio("disk/root/usedPercent")>=0;signalAvailable:root.disk>=0;onActivated:root.navigate("Almacenamiento")}
  }
 }
 Item {id:side
  x:root.width-root.sideWidth-10
  y:10
  width:root.sideWidth
  height:root.height-20
  Rectangle {anchors.fill:parent;anchors.margins:-1;y:10;radius:22;color:"#14000000"}
  Rectangle {anchors.fill:parent;radius:21;color:"#9c151b27";border.color:"#435066"}
  Flickable {anchors.fill:parent;anchors.margins:16;clip:true;contentWidth:width;contentHeight:body.height;flickableDirection:Flickable.VerticalFlick;C.ScrollBar.vertical:C.ScrollBar{}
   Column {id:body;width:parent.width-7;spacing:13
    Column {id:diagnosisColumn;width:body.width;spacing:13
    Row {width:parent.width;spacing:12
     Glyph {width:48;height:48;name:"shield";ink:root.stateInk}
     Column {width:parent.width-60;spacing:4
      Label {width:parent.width;text:qsTr("Vigía status");font.pixelSize:24;font.weight:Font.DemiBold;elide:Text.ElideRight}
      Label {width:parent.width;text:root.stateText;wrapMode:Text.WordWrap;color:root.stateInk;font.pixelSize:18}
      Label {width:parent.width;text:root.since();color:"#adbdcf";font.pixelSize:15;wrapMode:Text.WordWrap}
     }
    }
    Rectangle {width:parent.width;height:1;color:"#384759"}
    Label {text:qsTr("Published diagnosis");font.pixelSize:20;font.weight:Font.DemiBold}
    Label {width:parent.width;wrapMode:Text.WordWrap;text:root.fresh?(root.alerts.length?root.alerts.length+qsTr(" issue(s) in the latest report."):qsTr("No alerts were published in the latest report. This does not certify the health of every component.")):qsTr("We cannot establish system stability without a current report.");color:"#c3d2e0";font.pixelSize:16}
    Repeater {model:root.alerts
     delegate:Rectangle {required property var modelData;width:diagnosisColumn.width;height:alertBody.height+22;radius:13;color:"#29242d";border.color:modelData.severity==="critical"?"#8f505a":"#77644c"
      Column {id:alertBody;x:11;y:11;width:parent.width-22;spacing:6
       Label {width:parent.width;text:!root.fresh?qsTr("Previous report"):modelData.severity==="critical"?qsTr("Critical"):modelData.severity==="warning"?qsTr("Attention"):qsTr("Issue");color:root.fresh?root.stateInk:"#a7b3c3";font.pixelSize:14}
       Label {width:parent.width;text:String(modelData.message||modelData.id||qsTr("No description"));textFormat:Text.PlainText;wrapMode:Text.WordWrap;font.pixelSize:16}
      }
     }
    }
    C.Button {
     id: evidenceButton
     width:parent.width;height:39;font.pixelSize:16;text:qsTr("View evidence  ›")
     contentItem:Label {text:evidenceButton.text;font:evidenceButton.font;horizontalAlignment:Text.AlignHCenter;color:"#e8f2fc"}
     background:Rectangle {radius:12;color:evidenceButton.down?"#304151":evidenceButton.hovered?"#253441":"#1a2431";border.color:evidenceButton.activeFocus?root.cyan:Qt.rgba(root.cyan.r,root.cyan.g,root.cyan.b,.32)}
     onClicked:root.navigate("Vigía")
    }
    }
    Column {id:perceptionColumn;width:body.width;spacing:13
    Rectangle {width:parent.width;height:1;color:"#384759"}
    Label {text:qsTr("Available observations");font.pixelSize:20;font.weight:Font.DemiBold}
    Repeater {model:root.sensesList
     delegate:Item {required property var modelData;width:perceptionColumn.width;height:32
      Glyph {x:0;y:4;width:20;height:20;name:modelData.g;ink:root.quality(modelData.k)>=0?modelData.c:"#8492a4"}
      Label {x:30;height:parent.height;text:modelData.n;font.pixelSize:16}
      Label {anchors.right:parent.right;height:parent.height;text:root.sensedText(modelData.k);color:"#c8d7e6";font.pixelSize:15}
     }
    }
    Rectangle {width:parent.width;height:1;color:"#384759"}
    Label {width:parent.width;text:qsTr("Aurora represents observed signals, not physical data paths. I/O and network flows use a logarithmic visual scale.");wrapMode:Text.WordWrap;font.pixelSize:14;color:"#c0cddd"}
    C.Button {
     id: auroraButton
     width:parent.width;height:39;font.pixelSize:16;text:root.animate?qsTr("Pause Aurora"):qsTr("Animate Aurora")
     contentItem:Label {text:auroraButton.text;font:auroraButton.font;horizontalAlignment:Text.AlignHCenter;color:"#e8f2fc"}
     background:Rectangle {radius:12;color:auroraButton.down?"#304151":auroraButton.hovered?"#253441":"#1a2431";border.color:auroraButton.activeFocus?root.cyan:Qt.rgba(root.violet.r,root.violet.g,root.violet.b,.32)}
     onClicked:root.animationRequested(!root.animate)
    }
    }
   }
  }
 }
 Row {id:pressureRow;x:22;y:root.height-60;width:mapArea.width-24;height:47;spacing:12
  Repeater {model:[{n:qsTr("CPU pressure"),v:root.percent("pressure/cpu/some10Sec")},{n:qsTr("RAM pressure"),v:root.percent("pressure/memory/some10Sec")},{n:qsTr("I/O pressure"),v:root.percent("pressure/io/some10Sec")}]
   delegate:Item {required property var modelData;width:(mapArea.width-48)/3;height:47
    Rectangle {anchors.fill:parent;y:5;radius:18;color:"#12000000"}
    Glass {anchors.fill:parent;corner:18;tint:root.cyan}
    Label {x:12;y:3;height:19;text:modelData.n;color:"#d0ddeb";font.pixelSize:14}
    Label {x:12;y:21;height:24;text:modelData.v;font.pixelSize:21;color:"#dfeaf5"}
   }
  }
 }
}
