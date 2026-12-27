import QtQuick
import QtQuick.Controls as C
Item {
 id: root
 required property var dataSource
 required property string page
 required property color green
 required property color cyan
 required property color violet
 function val(k) { let v=dataSource.values[k]; return typeof v === "number" && isFinite(v) ? v : -1 }
 function textValue(k) { let v=dataSource.values[k]; return typeof v === "string" && v.length ? v : "—" }
 function fmt(k, unit, div, digits) { let v=val(k); return v<0?"—":(v/div).toFixed(digits)+" "+unit }
 function bytes(k) { let v=val(k); if(v<0)return "—"; let units=["B","KiB","MiB","GiB","TiB"],i=0; while(v>=1024&&i<4){v/=1024;i++}return v.toFixed(i?2:0)+" "+units[i] }
 function speed(k) { let s=bytes(k);return s==="—"?s:s+"/s" }
 function pct(k) {return fmt(k,"%",1,1)}
 function temp(s) {return s.quality==="KNOWN" && typeof s.celsius==="number" ? s.celsius.toFixed(1)+" °C":"—"}
 function series(key, seconds) {
  let rows=dataSource.archive, n=Math.min(120,Math.floor(seconds/12)), now=Math.floor(Date.now()/1000), start=now-seconds, width=seconds/n
  let sums=Array(n).fill(0), counts=Array(n).fill(0)
  for(let r of rows){if(r.t<start||r.t>now||typeof r[key]!=="number")continue;let i=Math.min(n-1,Math.floor((r.t-start)/width));sums[i]+=r[key];counts[i]++}
  return sums.map((v,i)=>counts[i]?v/counts[i]:-1)
 }
 property int seconds: 900
 Rectangle {anchors.fill:parent;radius:23;color:"#171923";border.color:"#424959"}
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
 Label {x:24;y:16;text:root.localizedPage(root.page);font.pixelSize:29;font.weight:Font.DemiBold}
 Label {x:24;y:58;width:parent.width-48;elide:Text.ElideRight;color:"#b5bed0";font.pixelSize:15;text:root.page==="Almacenamiento"?qsTr("Drives and volumes · KSystemStats · capacity does not indicate health"):root.page==="Red"?qsTr("Live physical traffic · kernel, KSystemStats and Senses"):root.page==="Sensores"?qsTr("Senses temperatures · KSystemStats fans"):dataSource.archiveStatus+qsTr(" · samples every 10 s · no recording when minimized or closed")}
 component Metric: Item {
  required property string caption
  required property string reading
  property color ink:root.cyan
  height:39
  Label {x:0;y:0;width:parent.width*.53;height:parent.height;text:caption;elide:Text.ElideRight;color:"#c6d9e8"}
  Label {anchors.right:parent.right;width:parent.width*.46;height:parent.height;text:reading;elide:Text.ElideRight;horizontalAlignment:Text.AlignRight;color:ink}
  Rectangle {anchors.bottom:parent.bottom;width:parent.width;height:1;color:"#30343d"}
 }
 component Panel: Item {
  property string heading:""
  property string subtitle:""
  property color ink:root.cyan
  default property alias items: content.data
  height:content.y+content.height+18
  Glass {anchors.fill:parent;tint:ink}
  Label {x:18;y:13;width:parent.width-36;text:heading;elide:Text.ElideRight;font.pixelSize:22;font.weight:Font.DemiBold}
  Label {x:18;y:45;width:parent.width-36;text:subtitle;elide:Text.ElideRight;color:"#b5bed0";font.pixelSize:14;visible:subtitle!==""}
  Column {id:content;x:18;y:subtitle===""?54:73;width:parent.width-36;spacing:6}
 }
 Flickable {id:scroll;x:24;y:96;width:parent.width-48;height:parent.height-116;contentHeight:body.height;clip:true
  C.ScrollBar.vertical:C.ScrollBar {}
  Column {id:body;width:scroll.width-15;spacing:14
   Loader {width:parent.width;sourceComponent:root.page==="Almacenamiento"?storage:root.page==="Red"?network:root.page==="Sensores"?sensors:history}
  }
 }
 Component {id:storage
  Column {width:body.width;spacing:14
   Panel {width:parent.width;heading:qsTr("Storage activity");subtitle:qsTr("Physical drive I/O · root / capacity")
    Metric {width:parent.width;caption:qsTr("Read");reading:root.speed("disk/all/read")}
    Metric {width:parent.width;caption:qsTr("Write");reading:root.speed("disk/all/write");ink:root.green}
    Metric {width:parent.width;caption:qsTr("Root / capacity");reading:root.bytes("disk/root/used")+" / "+root.bytes("disk/root/total")}
   }
   Label {width:parent.width;text:qsTr("SMART health: authorized diagnostic connection pending");color:"#b5bed0";font.pixelSize:14;wrapMode:Text.WordWrap}
   Panel {width:parent.width;heading:qsTr("Mounted filesystems");subtitle:qsTr("Capacity available to the user · QStorageInfo")
    C.Button {text:qsTr("Refresh mounts");onClicked:monitorControl.refresh()}
    Repeater {model:monitorControl.mounts
     delegate:Metric {required property var modelData;width:parent.width;caption:modelData.mount+" · "+modelData.fs;reading:modelData.device+" · "+(modelData.available/1073741824).toFixed(1)+qsTr(" GiB available")+(modelData.readonly?qsTr(" · read only"):"")}
    }
   }
   Repeater {model:root.dataSource.devices
    delegate:Panel {required property var modelData;width:parent.width;heading:modelData.label;subtitle:modelData.kind+" · "+modelData.id.split("/")[1];property string key:modelData.id
     Metric {width:parent.width;caption:qsTr("Capacity");reading:root.bytes(key+"/total")}
     Metric {width:parent.width;caption:qsTr("Used / free");reading:root.bytes(key+"/used")+" / "+root.bytes(key+"/free")}
     Rectangle {width:parent.width;height:10;radius:5;color:"#29323d";Rectangle {height:parent.height;width:parent.width*Math.max(0,Math.min(100,root.val(key+"/usedPercent")))/100;radius:5;color:root.cyan}}
     Metric {width:parent.width;caption:qsTr("Usage");reading:root.pct(key+"/usedPercent")}
     Metric {width:parent.width;caption:qsTr("Read / write");reading:root.speed(key+"/read")+" / "+root.speed(key+"/write")}
    }
   }
   Label {visible:root.dataSource.devices.length===0;text:qsTr("Waiting for drive catalog…");color:"#b5bed0"}
  }
 }
 Component {id:network
  Column {width:body.width;spacing:14
   Panel {width:parent.width;heading:qsTr("Network status");subtitle:qsTr("Senses connectivity: does not guarantee universal Internet access")
    Metric {width:parent.width;caption:qsTr("Status");reading:root.dataSource.senses.network || "—"}
    Metric {width:parent.width;caption:qsTr("Download");reading:root.speed("network/all/download");ink:root.green}
    Metric {width:parent.width;caption:qsTr("Upload");reading:root.speed("network/all/upload")}
    Metric {width:parent.width;caption:qsTr("Total physical interfaces RX / TX");reading:root.bytes("network/all/totalDownload")+" / "+root.bytes("network/all/totalUpload")}
   }
   Repeater {model:root.dataSource.devices
    delegate:Panel {required property var modelData;width:parent.width;heading:modelData.id.split("/")[1];subtitle:modelData.label;property string key:modelData.id
     Metric {width:parent.width;caption:qsTr("Wi-Fi network");reading:root.textValue(key+"/network")}
     Metric {width:parent.width;caption:qsTr("Wi-Fi signal");reading:root.pct(key+"/signal")}
     Metric {width:parent.width;caption:qsTr("Download / upload");reading:root.speed(key+"/download")+" / "+root.speed(key+"/upload")}
     Metric {width:parent.width;caption:qsTr("Received / sent");reading:root.bytes(key+"/totalDownload")+" / "+root.bytes(key+"/totalUpload")}
    }
   }
   Label {visible:root.dataSource.devices.length===0;text:qsTr("Waiting for interfaces…");color:"#b5bed0"}
  }
 }
 Component {id:sensors
  Column {width:body.width;spacing:14
   Panel {width:parent.width;heading:qsTr("Temperatures");subtitle:qsTr("Current Senses data · no invented health thresholds");ink:root.violet
    Repeater {model:root.dataSource.senses.temperatures || []
     delegate:Metric {required property var modelData;width:parent.width;caption:(modelData.category||"Sensor")+" · "+(modelData.label||modelData.channel||modelData.chip||qsTr("Temperature"));reading:root.temp(modelData);ink:root.violet}
    }
    Label {visible:!(root.dataSource.senses.temperatures||[]).length;text:qsTr("No current temperatures");color:"#b5bed0"}
   }
   Panel {width:parent.width;heading:qsTr("Fans");subtitle:qsTr("RPM reported by the driver · read only")
    Repeater {model:Object.keys(root.dataSource.values).filter(k=>/^gpu\/gpu[0-9]+\/fan[0-9]+$/.test(k)).sort()
     delegate:Metric {required property string modelData;width:parent.width;caption:modelData;reading:root.fmt(modelData,"RPM",1,0)}
    }
    Label {visible:Object.keys(root.dataSource.values).filter(k=>/^gpu\/gpu[0-9]+\/fan[0-9]+$/.test(k)).length===0;text:qsTr("No fans accessible through KSystemStats");color:"#b5bed0"}
   }
  }
 }
 Component {id:history
  Column {width:body.width;spacing:14
   Row {spacing:8
    Repeater {model:[{n:"15 min",s:900},{n:"1 hora",s:3600},{n:"24 horas",s:86400}]
     delegate:C.Button {required property var modelData;width:135;height:40;text:modelData.n;checkable:true;checked:root.seconds===modelData.s;onClicked:root.seconds=modelData.s}
    }
    C.Button {text:qsTr("Clear history");onClicked:confirm.open()}
   }
   Label {width:parent.width;text:root.dataSource.archive.length+qsTr(" local samples · averaged intervals · gaps = no data");color:"#b5bed0";font.pixelSize:14}
   Repeater {model:[{n:"CPU",key:"cpu/all/usage",c:root.green},{n:"GPU",key:"gpu/all/usage",c:root.cyan},{n:"RAM",key:"memory/physical/usedPercent",c:root.violet},{n:qsTr("Root / · usage"),key:"disk/root/usedPercent",c:root.cyan}]
    delegate:Panel {required property var modelData;width:parent.width;heading:modelData.n;ink:modelData.c
     Item {width:parent.width;height:120
      Graph {x:48;y:8;width:parent.width-56;height:100;values:root.series(modelData.key,root.seconds);ink:modelData.c;fillOpacity:.14}
      Label {x:0;y:0;text:"100%";font.pixelSize:12;color:"#b5bed0"}
      Label {x:0;y:92;text:"0%";font.pixelSize:12;color:"#b5bed0"}
     }
     Row {width:parent.width;Label {width:parent.width/2;text:qsTr("Ago: ")+(root.seconds===900?"15 min":root.seconds===3600?"1 h":"24 h");font.pixelSize:12;color:"#b5bed0"} Label {width:parent.width/2;text:qsTr("Now");horizontalAlignment:Text.AlignRight;font.pixelSize:12;color:"#b5bed0"}}
    }
   }
  }
 }
 C.Dialog {id:confirm;title:qsTr("Clear local history");modal:true;standardButtons:C.Dialog.Ok|C.Dialog.Cancel;anchors.centerIn:parent;onAccepted:root.dataSource.clearArchive();Label {text:qsTr("Saved samples will be removed. Collection will continue.");wrapMode:Text.WordWrap;width:400}}
}
