import QtQuick
import QtQuick.Controls as C
Item {
 id: root
 signal closeRequested()
 property color cyan: "#4dd8ff"
 property color violet: "#cc66ff"
 readonly property var report: coreStatus.snapshot.vigia || ({})
 readonly property var alerts: report.alerts || []
 property double now: Date.now()/1000
 readonly property bool fresh: Number(report.last_check)>0 && now-Number(report.last_check)>=0 && now-Number(report.last_check)<=900
 Timer {interval:1000;running:root.visible;repeat:true;onTriggered:root.now=Date.now()/1000}
 function date(v) {return typeof v==="number" && v>0?new Date(v*1000).toLocaleString():qsTr("No recording")}
 Rectangle {anchors.fill:parent;radius:23;color:"#171923";border.color:"#424959"}
 MouseArea {anchors.fill:parent;onWheel:function(wheel){wheel.accepted=true}}
 Label {x:24;y:16;text:qsTr("Vigía · System monitoring");font.pixelSize:27;font.weight:Font.DemiBold}
 C.Button {anchors.right:parent.right;anchors.top:parent.top;anchors.margins:16;text:qsTr("Close ×");onClicked:root.closeRequested()}
 Flickable {anchors.fill:parent;anchors.margins:24;anchors.topMargin:80;clip:true;contentHeight:body.height;C.ScrollBar.vertical:C.ScrollBar {}
  Column {id:body;width:root.width-63;spacing:16
   Rectangle {width:body.width;height:140;radius:18;color:"#1b222a";border.color:"#424959"
    Glyph {x:22;y:30;width:72;height:72;name:"shield";ink:root.fresh&&root.alerts.length?"#e6b65c":"#a0a9b8"}
    Column {x:115;y:20;width:parent.width-140;spacing:10
     Label {width:parent.width;wrapMode:Text.WordWrap;font.pixelSize:25;text:!root.fresh?qsTr("Diagnosis is not current"):root.alerts.length?qsTr("Your system needs attention"):qsTr("No published alerts")}
     Label {width:parent.width;wrapMode:Text.WordWrap;text:qsTr("Last check: ")+root.date(root.report.last_check);color:"#b5bed0"}
     Label {width:parent.width;wrapMode:Text.WordWrap;text:qsTr("Published status: ")+(root.report.state||qsTr("No data"));textFormat:Text.PlainText}
    }
   }
   Label {width:parent.width;wrapMode:Text.WordWrap;text:root.alerts.length?qsTr("Issues detected by Vigía"):qsTr("Vigía does not request attention in this report. Findings remain available in Aurvi Mind Local.");color:"#c6d9e8"}
   Repeater {model:root.alerts
    delegate:Rectangle {
     id:alertCard
     required property var modelData
     readonly property var targets: coreStatus.diagnosticTargets[modelData.id] || []
     width:body.width;height:card.implicitHeight+32;radius:16;color:"#24212b";border.color:"#77644c"
     Column {id:card;x:16;y:16;width:parent.width-32;spacing:10
      Label {width:parent.width;wrapMode:Text.WordWrap;textFormat:Text.PlainText;text:(modelData.severity||qsTr("No severity"))+" · "+(modelData.id||"");color:"#e6b65c"}
      Label {width:parent.width;wrapMode:Text.WordWrap;textFormat:Text.PlainText;text:({"processes:memory":qsTr("Process memory growth"),"health:pulse":qsTr("Plasma responsiveness interrupted"),"memory":qsTr("System memory usage")})[modelData.id] || modelData.message || qsTr("No description");font.pixelSize:20}
      C.ComboBox {id:unitPicker;width:parent.width;visible:alertCard.targets.length>1;model:alertCard.targets;textRole:"unit"}
      C.Button {
       id:openDiagnosis
       objectName:"openVigiaDiagnosis"
       text:qsTr("Open local diagnosis in Island")
       enabled:root.fresh && (alertCard.targets.length===1 || unitPicker.currentIndex>=0) && !coreStatus.openingDiagnostic
       onClicked:{
        const selected=alertCard.targets[alertCard.targets.length===1 ? 0 : unitPicker.currentIndex]
        if(selected) coreStatus.openDiagnostic(modelData.id,selected.episode,selected.unit,selected.revision)
       }
      }
     }
    }
   }
   C.Button {text:qsTr("Refresh status");onClicked:coreStatus.refresh()}
   Label {width:parent.width;wrapMode:Text.WordWrap;text:coreStatus.status;color:"#b5bed0"}
   Label {visible:coreStatus.diagnosticStatus!=="";width:parent.width;wrapMode:Text.WordWrap;text:coreStatus.diagnosticStatus;color:"#b5bed0"}
  }
 }
}
