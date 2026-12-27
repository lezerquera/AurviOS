import QtQuick
import QtQuick.Controls as C
Item {
 id: root
 required property var dataSource
 required property color green
 required property color cyan
 required property color violet
 function number(k) { let v=dataSource.values[k]; return typeof v === "number" ? v : -1 }
 function fmt(k,unit,div,precision) { let v=number(k); return v<0 ? "—" : (v/div).toFixed(precision)+" "+unit }
 function keys(regex) { return Object.keys(dataSource.values).filter(k=>regex.test(k)).sort((a,b)=>Number(a.match(/[0-9]+/)[0])-Number(b.match(/[0-9]+/)[0])) }
 function ram(k) { return fmt(k,"GiB",1073741824,2) }
 function pct(k) { return fmt(k,"%",1,1) }
 Rectangle {anchors.fill:parent;radius:23;color:"#171923";border.color:"#424959"}
 Label {x:24;y:16;text:qsTr("Resources");font.pixelSize:29;font.weight:Font.DemiBold}
 Label {x:24;y:58;text:qsTr("Live telemetry · kernel and KSystemStats · “—” means unavailable");color:"#b5bed0";font.pixelSize:15}
 component Metric: Item {
  required property string title
  required property string reading
  property color accent:root.cyan
  height:49
  Label {x:0;y:0;width:parent.width*.55;text:title;font.pixelSize:16;color:"#c6d9e8";elide:Text.ElideRight}
  Label {anchors.right:parent.right;y:0;width:parent.width*.44;text:reading;color:accent;font.pixelSize:17;horizontalAlignment:Text.AlignRight;elide:Text.ElideRight}
  Rectangle {anchors.bottom:parent.bottom;width:parent.width;height:1;color:"#35343d"}
 }
 Flickable {x:24;y:96;width:parent.width-48;height:parent.height-116;contentHeight:body.height;clip:true
  C.ScrollBar.vertical:C.ScrollBar {}
  Column {id:body;width:parent.width-16;spacing:14
   Row {width:parent.width;spacing:14
    Item {width:(parent.width-14)*.56
     Glass {anchors.fill:parent;tint:root.green}
     Label {x:18;y:13;text:qsTr("Processor");font.pixelSize:23;font.weight:Font.DemiBold}
     Label {anchors.right:parent.right;anchors.rightMargin:18;y:15;text:root.pct("cpu/all/usage");color:root.green;font.pixelSize:22}
     Label {x:18;y:53;text:qsTr("Average frequency: ")+root.fmt("cpu/all/averageFrequency","MHz",1,0);color:"#c6d9e8"}
     Label {x:18;y:86;text:qsTr("Logical processors · usage / frequency");color:"#b5bed0";font.pixelSize:14}
     Grid {x:18;y:118;width:parent.width-36;columns:3;spacing:8
      Repeater {model:root.keys(/^cpu\/cpu[0-9]+\/usage$/)
       delegate:Rectangle {required property string modelData;width:(parent.width-16)/3;height:61;radius:12;color:"#202630";border.color:"#3a5051"
        property real usage:root.number(modelData)
        Label {x:9;y:3;text:"CPU "+modelData.match(/cpu([0-9]+)/)[1];font.pixelSize:13}
        Label {anchors.right:parent.right;anchors.rightMargin:8;y:3;text:root.pct(modelData);font.pixelSize:13;color:root.green}
        Rectangle {x:9;y:25;width:parent.width-18;height:9;radius:4.5;color:"#34433f";Rectangle {width:parent.width*Math.max(0,Math.min(100,usage))/100;height:parent.height;radius:4.5;color:root.green}}
        Label {x:9;y:37;text:root.fmt(modelData.replace("/usage","/frequency"),"MHz",1,0);font.pixelSize:12;color:"#b5bed0"}
       }
      }
     }
     Label {x:18;y:145;visible:root.keys(/^cpu\/cpu[0-9]+\/usage$/).length===0;text:qsTr("Waiting for CPU sensors…");color:"#b5bed0"}
     // Keep the grid accessible on machines with many logical CPUs.
     height:Math.max(410,140+Math.ceil(root.keys(/^cpu\/cpu[0-9]+\/usage$/).length/3)*69)
    }
    Item {width:(parent.width-14)*.44;height:410
     Glass {anchors.fill:parent;tint:root.violet}
     Label {x:18;y:13;text:qsTr("Memory");font.pixelSize:23;font.weight:Font.DemiBold}
     Column {x:18;y:58;width:parent.width-36;spacing:0
      Metric {width:parent.width;title:qsTr("RAM unavailable");reading:root.ram("memory/physical/used");accent:root.violet}
      Metric {width:parent.width;title:qsTr("Total RAM");reading:root.ram("memory/physical/total");accent:root.violet}
      Metric {width:parent.width;title:qsTr("Available RAM");reading:root.ram("memory/physical/available")}
      Metric {width:parent.width;title:qsTr("File cache");reading:root.ram("memory/physical/cache")}
      Metric {width:parent.width;title:qsTr("Applications (KSystemStats)");reading:root.ram("memory/physical/application")}
      Metric {width:parent.width;title:qsTr("Used swap");reading:root.ram("memory/swap/used")}
      Metric {width:parent.width;title:qsTr("Total swap");reading:root.ram("memory/swap/total")}
     }
    }
   }
   Row {width:parent.width;spacing:14
    Item {width:(parent.width-14)*.56;height:285
     Glass {anchors.fill:parent;tint:root.cyan}
     Label {x:18;y:13;text:qsTr("Graphics");font.pixelSize:23;font.weight:Font.DemiBold}
     Column {x:18;y:58;width:parent.width-36
      Metric {width:parent.width;title:qsTr("Total usage");reading:root.pct("gpu/all/usage")}
      Metric {width:parent.width;title:qsTr("Used VRAM");reading:root.ram("gpu/all/usedVram")}
      Metric {width:parent.width;title:qsTr("Total VRAM");reading:root.ram("gpu/all/totalVram")}
      Metric {width:parent.width;title:qsTr("Maximum temperature");reading:typeof dataSource.senses.GPU==="number"?dataSource.senses.GPU.toFixed(0)+" °C":"—"}
     }
    }
    Item {width:(parent.width-14)*.44;height:285
     Glass {anchors.fill:parent;tint:root.green}
     Label {x:18;y:13;text:qsTr("System pressure");font.pixelSize:23;font.weight:Font.DemiBold}
     Label {x:18;y:47;text:qsTr("Time with tasks waiting · 10 s average");font.pixelSize:13;color:"#b5bed0"}
     Column {x:18;y:81;width:parent.width-36
      Metric {width:parent.width;title:"CPU";reading:root.pct("pressure/cpu/some10Sec")}
      Metric {width:parent.width;title:qsTr("Memory");reading:root.pct("pressure/memory/some10Sec")}
      Metric {width:parent.width;title:qsTr("Input / output");reading:root.pct("pressure/io/some10Sec")}
     }
    }
   }
  }
 }
}
