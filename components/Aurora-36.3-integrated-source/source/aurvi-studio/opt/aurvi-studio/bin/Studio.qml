import QtQuick
import QtQuick.Controls as C
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kirigami as Kirigami
import Aurvi.Studio 1.0 as Studio
C.ApplicationWindow {
 id: win
 // Size is chosen once before the window is mapped; KWin owns placement on Wayland.
 // Do not cap width/height, so manual resize, tiling and maximize remain native.
 width: studioInitialSize.width; height: studioInitialSize.height
 minimumWidth: Math.min(500, studioInitialSize.width)
 minimumHeight: Math.min(320, studioInitialSize.height)
 readonly property bool compactWidth: width < 620
 visible: true; title: qsTr("Aurvi Studio"); color: "#101a28"
 // Studio uses only General, never registers a new scope or edits its own Reader.
 Studio.Reader {id:studioMotion;scope:"motion.interaction.general";baseline:({speed:1,rimOpacity:1});report:false}
 readonly property var motionSpec:studioMotion.patch
 readonly property bool motionAllowed:Kirigami.Units.longDuration>1
 property string group: "all"
 property string part: "widgets"
 property int category: 0
 property int windowPart: 0
 property string interactionConsumer:"mind"
 readonly property color ink: "#e7eef8"
 readonly property color muted: "#afc1d5"
 readonly property color accent: "#8de1df"
 readonly property string scope: (group==="top" || group==="bottom") ? group+"."+part : group
 readonly property var destinations: [
  {key:"all",label:qsTr("Todo")},{key:"top",label:qsTr("Barra superior")},{key:"bottom",label:qsTr("Barra inferior")},
  {key:"island",label:"Island"},{key:"orbe",label:"Orbe"},{key:"menu",label:qsTr("Menú")},{key:"popovers",label:qsTr("Emergentes")},{key:"windows",label:qsTr("Ventanas")},{key:"interaction",label:qsTr("Interacción")}
 ]
 function scopesFor(k) {
   if(scope==="windows")return Object.prototype.hasOwnProperty.call(studio.bases.windows||{},k)?["windows"]:[]
   return studio.scopes.filter(s => (scope==="all" || s===scope)
     && !(scope==="all" && (k==="fill" || k==="tint") && s.endsWith(".panel"))
     && Object.prototype.hasOwnProperty.call(studio.bases[s]||{},k))
 }
 function value(k) {
   let list=scopesFor(k).map(s=>{let p=studio.styles[s]||{}, b=studio.bases[s]||{}
     // Show zero while hidden, without discarding the remembered positive thickness.
     if(k==="width" && (Object.prototype.hasOwnProperty.call(p,"border") ? p.border : b.border)===false)return 0
     return Object.prototype.hasOwnProperty.call(p,k)?p[k]:b[k]})
   if(!list.length)return undefined
   return list.every(v=>v===list[0])?list[0]:"Mixto"
 }
 function display(v){return v==="Mixto"?qsTr("Mixto"):v==="Original"?qsTr("Original"):String(v)}
 function has(k){return scopesFor(k).length>0}
 function bound(k,which,d){let a=scopesFor(k).map(s=>(studio.limits[s]||{})[k]).filter(v=>v!==undefined);if(!a.length)return d;return which==="min"?Math.max(...a.map(v=>v.min)):Math.min(...a.map(v=>v.max))}

 function labelFor(s) {
   switch(s) {
   case "top.widgets":return qsTr("Superior: módulos")
   case "top.panel":return qsTr("Superior: fondo")
   case "top.trayWidgets":return qsTr("Superior: bandeja")
   case "bottom.widgets":return qsTr("Inferior: módulos")
   case "bottom.panel":return qsTr("Inferior: fondo")
   case "bottom.trayWidgets":return qsTr("Inferior: bandeja")
   case "island":return "Island";case "orbe":return "Orbe";case "menu":return qsTr("Menú");case "popovers":return qsTr("Ventanas emergentes propias");case "windows":return qsTr("Ventanas")
   default:return s
   }
 }
 function interactionLabel(id) {
   switch(id){
    case "general":return qsTr("Preferencia general")
    case "mind":return qsTr("Aurvi Mind · Local")
    case "mind.ia":return qsTr("Aurvi Mind · IA")
    case "vigia":return qsTr("Aurvi Vigía")
    case "welcome":return qsTr("Aurvi Welcome")
    case "orbe":return "Orbe"
    case "island":return "Island"
    case "quick":return qsTr("Accesos rápidos")
    case "pager":return qsTr("Escritorios")
    case "hub":return "Hub"
    case "taskhover":return qsTr("Tareas")
    default:return id
   }
 }
 function resetScopeLabel(s) {
   if(s.startsWith("motion.interaction."))return interactionLabel(s.slice(19))+" · "+qsTr("Movimiento de interacción")
   if(s.startsWith("interaction."))return interactionLabel(s.slice(12))+" · "+qsTr("Estilo de interacción")
   return labelFor(s)
 }
 function motionValue(scope,key){const state=studio.styles;return studio.motionValue(scope,key)}
 function motionExplicit(scope,key){const state=studio.styles;return studio.motionExplicit(scope,key)}
 function motionValid(scope){const state=studio.styles;return studio.motionValid(scope)}
 function targets(k) {
   if(scope!=="all")return labelFor(scope)
   return qsTr("Afecta a: %1").arg(scopesFor(k).map(labelFor).join(", "))
 }
 function selectGroup(k) { group=k; part="widgets"; category=k==="windows"?5:k==="interaction"?6:0;windowPart=0;if(k==="windows")studio.refreshWindowStatus() }
 function selectPart(k) { part=k; if(part==="panel"&&category===0)category=3; if(category===3)studio.refreshLimits() }
 function colorKnown(v){return typeof v==="string"&&/^#[0-9a-fA-F]{6}$/.test(v)}
 function selectColor(k){picker.key=k;picker.targetScope=scope;let v=value(k);picker.selectedColor=colorKnown(v)?v:"#BEE9F7";picker.open()}
 C.Dialog{id:resolveConfirm;property string strategy:"";property string token:"";modal:true;anchors.centerIn:parent;width:Math.min(win.width-32,440);title:qsTr("Resolver cambios externos");standardButtons:C.Dialog.Ok|C.Dialog.Cancel
   contentItem:C.Label{color:win.ink;padding:12;wrapMode:Text.WordWrap;text:resolveConfirm.strategy==="safe"?qsTr("Se revertirán solo renglones de vista previa todavía idénticos a los de Studio. El resto se conservará como nueva base; tus perfiles no se eliminan."):qsTr("Se conservará el archivo externo íntegramente, sin escribirlo. Se adoptará como nueva base y se desvinculará el estilo activo de Ventanas. Tus perfiles no se eliminan.")}
   onAccepted:studio.resolveWindows(strategy,token)
 }
 C.Dialog{id:heightConfirm;property var entry:({});modal:true;anchors.centerIn:parent;width:Math.min(win.width-32,440);title:qsTr("Resolver altura externa");standardButtons:C.Dialog.Ok|C.Dialog.Cancel
   contentItem:C.Label{color:win.ink;padding:12;wrapMode:Text.WordWrap;text:qsTr("Se conservará la altura externa como nueva base. Se desvinculará solo la preferencia de altura activa de esa barra; los demás ajustes y perfiles se conservarán.")}
   onAccepted:studio.adoptNativeHeight(entry.scope,entry.key,entry.height)
 }
 C.Dialog {
   id:resetAllConfirm
   title:qsTr("Restaurar todo Aurora Original")
   modal:true;anchors.centerIn:parent;width:Math.min(win.width-32,560)
   standardButtons:C.Dialog.Ok|C.Dialog.Cancel
   property var affected:[]
   onOpened:affected=studio.resetAffectedScopes().map(win.resetScopeLabel)
   contentItem:ColumnLayout {
      C.Label{Layout.fillWidth:true;wrapMode:Text.WordWrap;color:win.ink;text:qsTr("Esto restablece todo el aspecto, no solo Interacción: barras, ventanas y preferencias de las aplicaciones. Tus perfiles guardados se conservan.")}
      C.Label{Layout.fillWidth:true;wrapMode:Text.WordWrap;color:win.muted;text:qsTr("Ámbitos modificados (%1): %2").arg(resetAllConfirm.affected.length).arg(resetAllConfirm.affected.join(", "))}
      C.Label{Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#e4c487";text:qsTr("Al confirmar solo comienza la vista previa. Para guardar, debes pulsar Aplicar; Cancelar recupera el aspecto actual.")}
   }
   onAccepted:studio.resetAll()
 }
 onClosing: studio.cancel()
 ColorDialog {id:picker;title:qsTr("Elegir color");property string key;property string targetScope;property int interactionStop:-1
   onAccepted:if(key==="interaction-color"){if(selectedColor.a===1)studio.editInteractionColor(targetScope,interactionStop,selectedColor.toString())}else studio.edit(targetScope,key,selectedColor.toString())
 }
 function selectInteractionColor(target,stop,value) {
   picker.key="interaction-color";picker.targetScope=target;picker.interactionStop=stop
   picker.selectedColor=value;picker.open()
 }
 function interactionIndex(target) {const state=studio.styles;return studio.interactionIndex(target)}
 function luminance(hex) {
   const x=[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16)/255)
   const linear=x.map(v=>v<=0.04045?v/12.92:Math.pow((v+0.055)/1.055,2.4))
   return 0.2126*linear[0]+0.7152*linear[1]+0.0722*linear[2]
 }
 function lowRimContrast(colors) {
   return colors.some(c=>["#171923","#202432"].some(bg=>{
       const a=luminance(c),b=luminance(bg);return (Math.max(a,b)+0.05)/(Math.min(a,b)+0.05)<3
   }))
 }
 component NavButton: C.Button {
   id:navControl
   property bool selected:false
   Studio.MotionValue {id:navPress;targetValue:win.motionAllowed&&navControl.down&&navControl.enabled?Studio.Motion.pressedScale:1;role:navControl.down?"press":"release";spec:win.motionSpec;motionAllowed:win.motionAllowed}
   checkable:true;checked:selected; focusPolicy:Qt.StrongFocus
   font.pixelSize:12
   contentItem:Text{text:parent.text;color:parent.enabled?win.ink:win.muted;font:parent.font;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter;scale:navPress.value}
   background:Rectangle{radius:7;color:parent.selected?"#274251":parent.hovered?"#1e2d40":"#151f2e";border.width:parent.activeFocus?2:1;border.color:parent.activeFocus?win.accent:parent.selected?"#5c9da5":"#304157"}
 }
 component Label: Text {color:win.ink;font.pixelSize:13;verticalAlignment:Text.AlignVCenter}
 component Detail: Text {color:win.muted;font.pixelSize:11;wrapMode:Text.WordWrap;Layout.fillWidth:true}
 component InteractionColors: ColumnLayout {
   id:colorEditor;property string scopeName;property bool supported:false
   readonly property int modeIndex:win.interactionIndex(scopeName)
   readonly property int offset:scopeName==="interaction.general"?0:1
   readonly property var row:studio.styles[scopeName]||{}
   readonly property bool solid:modeIndex===3+offset
   readonly property bool spectral:modeIndex===4+offset
   readonly property var colors:solid&&win.colorKnown(row.color)?[row.color]:spectral&&row.colors&&row.colors.length===4&&Array.from(row.colors).every(win.colorKnown)?Array.from(row.colors):[]
   visible:colors.length>0;Layout.fillWidth:true;spacing:4
   Detail{text:colorEditor.solid?qsTr("Color del filo"):qsTr("Cuatro colores del filo · de arriba abajo")}
   Rectangle {
     Layout.fillWidth:true;Layout.preferredHeight:8;radius:4;color:colorEditor.solid&&colorEditor.colors.length?colorEditor.colors[0]:"transparent"
     gradient:colorEditor.spectral&&colorEditor.colors.length===4?previewGradient:null
     Gradient{id:previewGradient;orientation:Gradient.Horizontal
       GradientStop{position:0;color:colorEditor.spectral&&colorEditor.colors.length===4?colorEditor.colors[0]:"transparent"}
       GradientStop{position:0.35;color:colorEditor.spectral&&colorEditor.colors.length===4?colorEditor.colors[1]:"transparent"}
       GradientStop{position:0.7;color:colorEditor.spectral&&colorEditor.colors.length===4?colorEditor.colors[2]:"transparent"}
       GradientStop{position:1;color:colorEditor.spectral&&colorEditor.colors.length===4?colorEditor.colors[3]:"transparent"}
     }
   }
   GridLayout {
     Layout.fillWidth:true;columns:colorEditor.spectral?(win.compactWidth?2:4):1;columnSpacing:8;rowSpacing:4
     Repeater {
       model:colorEditor.colors
       delegate:C.Button {
         required property string modelData;required property int index
         objectName:"interactionColor-"+colorEditor.scopeName+"-"+index
         Layout.fillWidth:true;enabled:!!colorEditor.supported
         text:(colorEditor.spectral?["0%","35%","70%","100%"][index]+" · ":"")+modelData.toUpperCase()
         Accessible.name:qsTr("Elegir color %1").arg(text)
         onClicked:win.selectInteractionColor(colorEditor.scopeName,colorEditor.solid?-1:index,modelData)
       }
     }
   }
   Detail{visible:colorEditor.colors.length>0&&win.lowRimContrast(colorEditor.colors);color:"#e4c487";text:qsTr("Alguna muestra puede resultar poco visible sobre el fondo oscuro. El foco y los avisos mantienen sus colores.")}
 }
 component InteractionMotion: ColumnLayout {
   id:motionEditor;property string scopeName;property bool supported:false
   readonly property bool valid:win.motionValid(scopeName)
   readonly property bool general:scopeName==="motion.interaction.general"
   Layout.fillWidth:true;spacing:3
   Detail{visible:!motionEditor.valid&&motionEditor.supported;color:"#e4c487";text:qsTr("Movimiento no válido · valores originales")}
   C.Button{text:qsTr("Restaurar movimiento");visible:!motionEditor.valid&&motionEditor.supported;Layout.fillWidth:true;onClicked:studio.resetMotion(motionEditor.scopeName)}
   Repeater {
     model:[{key:"rimOpacity",label:qsTr("Intensidad del filo"),lo:0.4,hi:1},{key:"speed",label:qsTr("Velocidad de respuesta"),lo:0.75,hi:1.5}]
     delegate: RowLayout {
       required property var modelData
       Layout.fillWidth:true;spacing:5
       Label{text:modelData.label;Layout.preferredWidth:win.compactWidth?110:145;wrapMode:Text.WordWrap}
       C.Slider {
         id:motionSlider
         objectName:"interactionMotion-"+motionEditor.scopeName+"-"+modelData.key
         from:modelData.lo;to:modelData.hi;stepSize:0.05
         Layout.fillWidth:true;enabled:motionEditor.supported&&motionEditor.valid
         value:win.motionValue(motionEditor.scopeName,modelData.key)
         Accessible.name:modelData.label
         onMoved:studio.editMotion(motionEditor.scopeName,modelData.key,Math.round(value*100)/100)
       }
       Label{text:modelData.key==="rimOpacity"?Math.round(motionSlider.value*100)+"%":Number(motionSlider.value).toFixed(2)+"×";Layout.preferredWidth:48}
       C.Button {
         text:motionEditor.general?qsTr("Original"):qsTr("Heredar")
         enabled:motionEditor.supported&&motionEditor.valid&&win.motionExplicit(motionEditor.scopeName,modelData.key)
         onClicked:studio.inheritMotion(motionEditor.scopeName,modelData.key)
       }
     }
   }
   Detail{text:qsTr("Solo la luz del filo y su respuesta decorativa. No cambia el movimiento ambiental, las alertas ni el foco; se respeta el movimiento reducido.")}
 }
 component InteractionControl: ColumnLayout {
   id:interactionControl
   property string consumer:"general"
   property bool supported:false
   readonly property bool general:consumer==="general"
   readonly property string colorScope:"interaction."+consumer
   readonly property string motionScope:"motion.interaction."+consumer
   readonly property var values:["aurora","white","discreet","custom-solid","custom-gradient"]
   readonly property var labels:[qsTr("Aurora Original"),qsTr("Luz blanca"),qsTr("Discreto"),qsTr("Color sólido personalizado"),qsTr("Degradado personalizado")]
   Layout.fillWidth:true;spacing:4
   C.ComboBox {
      id:styleSelector;objectName:interactionControl.general?"interactionGeneral":"interactionOverride"
      Layout.fillWidth:true;enabled:interactionControl.supported
      model:interactionControl.general?interactionControl.labels:[qsTr("Heredar preferencia general")].concat(interactionControl.labels)
      currentIndex:win.interactionIndex(interactionControl.colorScope)
      displayText:currentIndex<0?qsTr("Valor no válido · Aurora Original"):currentText
      Accessible.name:win.interactionLabel(interactionControl.consumer)
      onActivated:index=>studio.editInteraction(interactionControl.colorScope,!interactionControl.general&&index===0?"inherit":interactionControl.values[index-(interactionControl.general?0:1)])
   }
   InteractionColors{scopeName:interactionControl.colorScope;supported:interactionControl.supported}
   InteractionMotion{scopeName:interactionControl.motionScope;supported:interactionControl.supported}
 }
 component RowNumber: ColumnLayout {
   id:r;property string key;property string label;property real lo:0;property real hi:1;property real step:0.05;property bool commitOnRelease:false;property string suffix:"";property var actual:win.value(key)
   visible:actual!==undefined;Layout.fillWidth:true;spacing:1
   RowLayout {
    Layout.fillWidth:true;spacing:8
    Label{text:r.label;Layout.preferredWidth:90}
    C.Slider {id:slider;Layout.fillWidth:true;from:r.lo;to:r.hi;stepSize:r.step;value:typeof r.actual==="number"?r.actual:(r.lo+r.hi)/2;opacity:typeof r.actual==="number"?1:0.58;Accessible.name:r.label;onMoved:if(!r.commitOnRelease||!pressed)studio.edit(win.scope,r.key,value);onPressedChanged:if(r.commitOnRelease&&!pressed&&value!==r.actual)studio.edit(win.scope,r.key,value)}
    C.TextField {
     id:input;Layout.preferredWidth:90;Layout.preferredHeight:32;font.pixelSize:12;horizontalAlignment:Text.AlignHCenter;selectByMouse:true
     text:typeof r.actual==="number"?Number(r.actual).toFixed(r.step>=1?0:r.key==="width"?1:2):""
     placeholderText:typeof r.actual==="string"?win.display(r.actual):"";Accessible.name:r.label
     inputMethodHints:Qt.ImhFormattedNumbersOnly
     validator:DoubleValidator { bottom:r.lo;top:r.hi;decimals:2;notation:DoubleValidator.StandardNotation;locale:"C" }
     onEditingFinished: {if(text.trim()!=="" && acceptableInput){let n=Number(text);if(Number.isFinite(n)&&n>=r.lo&&n<=r.hi&&n!==r.actual)studio.edit(win.scope,r.key,n)}
       text=typeof r.actual==="number"?Number(r.actual).toFixed(r.step>=1?0:r.key==="width"?1:2):""}
     Connections{target:r;function onActualChanged(){if(!input.activeFocus)input.text=typeof r.actual==="number"?Number(r.actual).toFixed(r.step>=1?0:r.key==="width"?1:2):""}}
    }
    Label{text:r.suffix;Layout.preferredWidth:18}
   }
   Detail{visible:win.scope==="all";text:win.targets(r.key)}
   Detail{visible:["height","spacing","margin","radiusPct","shadowSize","speed"].includes(r.key);text:qsTr("Rango: %1–%2 %3").arg(r.lo).arg(r.hi).arg(r.suffix)}
 }
 component ToggleRow: ColumnLayout {
  id:t;property string key;property string label;property var actual:win.value(key);visible:actual!==undefined;Layout.fillWidth:true
  RowLayout{Layout.fillWidth:true;Label{text:t.label;Layout.fillWidth:true}
   C.CheckBox{Accessible.name:t.label;checkState:t.actual==="Mixto"?Qt.PartiallyChecked:t.actual?Qt.Checked:Qt.Unchecked;nextCheckState:function(){return checkState===Qt.Checked?Qt.Unchecked:Qt.Checked};onClicked:studio.edit(win.scope,t.key,checkState===Qt.Checked)}
  }
  Detail{visible:win.scope==="all";text:win.targets(t.key)}
 }
 component ColorRow: ColumnLayout {
  id:c; property string key;property string label; property var actual:win.value(key);visible:actual!==undefined;Layout.fillWidth:true;spacing:1
  RowLayout{Layout.fillWidth:true;spacing:8
   Label{text:c.label;Layout.preferredWidth:90}
   C.Button{Layout.preferredWidth:140;Layout.preferredHeight:32;Accessible.name:c.label;text:win.display(c.actual);onClicked:win.selectColor(c.key)}
   Rectangle{Layout.preferredWidth:32;Layout.preferredHeight:24;radius:5;color:win.colorKnown(c.actual)?c.actual:"#27384b";border.color:"#839ab0"}
   Item{Layout.fillWidth:true}
  }
  Detail{visible:win.scope==="all";text:win.targets(c.key)}
 }
 C.Popup {
  id:profilesPopup;anchors.centerIn:parent;width:Math.min(win.width-30,420);modal:true;focus:true;closePolicy:C.Popup.CloseOnEscape|C.Popup.CloseOnPressOutside
  background:Rectangle{color:"#162334";radius:10;border.color:"#506a83"}
  contentItem:ColumnLayout{spacing:8
   Label{text:qsTr("Perfiles personales");font.bold:true;font.pixelSize:16}
   Detail{text:qsTr("Guardar crea un perfil del aspecto ya aplicado. Cargar un perfil solo inicia una vista previa.")}
   C.TextField{id:profileName;Layout.fillWidth:true;placeholderText:qsTr("Nombre del perfil");Accessible.name:qsTr("Nombre del perfil")}
   C.Button{text:qsTr("Guardar aspecto aplicado");Layout.fillWidth:true;enabled:!studio.dirty&&!studio.windowConflict.token&&studio.nativeConflicts.length===0&&profileName.text.trim().length>0;onClicked:{studio.saveProfile(profileName.text);profilesPopup.close()}}
   C.ComboBox{id:profileList;Layout.fillWidth:true;model:studio.profiles;Accessible.name:qsTr("Perfiles guardados")}
   C.Button{text:qsTr("Previsualizar perfil");enabled:profileList.count>0;Layout.fillWidth:true;onClicked:{studio.loadProfile(profileList.currentText);profilesPopup.close()}}
   C.Button{text:qsTr("Cerrar");Layout.alignment:Qt.AlignRight;onClicked:profilesPopup.close()}
  }
 }
 ColumnLayout {
  anchors.fill:parent;anchors.margins:12;spacing:6
  RowLayout {Layout.fillWidth:true;spacing:9
   Rectangle {Layout.preferredWidth:36;Layout.preferredHeight:4;radius:2;gradient:Gradient{orientation:Gradient.Horizontal;GradientStop{position:0;color:"#40ffa6"} GradientStop{position:0.5;color:"#4dd9ff"} GradientStop{position:1;color:"#ff66d9"}}}
   Label{text:qsTr("Apariencia del escritorio");font.pixelSize:15;font.weight:Font.DemiBold}
   Item{Layout.fillWidth:true}
   C.Button{text:qsTr("Perfiles");Accessible.name:qsTr("Abrir perfiles");onClicked:profilesPopup.open()}
  }
  GridLayout{columns:win.width<410?3:4;Layout.fillWidth:true;rowSpacing:4;columnSpacing:5
   Repeater{model:win.destinations;delegate:NavButton{required property var modelData;text:modelData.label;selected:win.group===modelData.key;Layout.fillWidth:true;Layout.preferredHeight:29;onClicked:win.selectGroup(modelData.key)}}
  }
  RowLayout{visible:win.group==="top"||win.group==="bottom";Layout.fillWidth:true
   Label{text:qsTr("Editar:");color:win.muted}
   NavButton{text:qsTr("Módulos");selected:win.part==="widgets";enabled:studio.scopes.includes(win.group+".widgets");onClicked:win.selectPart("widgets")}
   NavButton{text:qsTr("Fondo");selected:win.part==="panel";enabled:studio.scopes.includes(win.group+".panel");onClicked:win.selectPart("panel")}
   NavButton{text:qsTr("Bandeja");visible:studio.scopes.includes(win.group+".trayWidgets");selected:win.part==="trayWidgets";onClicked:win.selectPart("trayWidgets")}
   Item{Layout.fillWidth:true}
  }
  Rectangle{Layout.fillWidth:true;Layout.preferredHeight:1;color:"#304157"}
  GridLayout{columns:win.compactWidth?1:2;Layout.fillWidth:true;Layout.fillHeight:true;rowSpacing:6;columnSpacing:10
   GridLayout{visible:win.group!=="windows"&&win.group!=="interaction";columns:win.compactWidth?(win.width<440?3:5):1
    Layout.preferredWidth:win.compactWidth?-1:108;Layout.fillWidth:win.compactWidth;Layout.alignment:Qt.AlignTop;rowSpacing:5;columnSpacing:5
    NavButton{text:qsTr("Bordes");selected:win.category===0;Layout.fillWidth:true;onClicked:win.category=0}
    NavButton{text:qsTr("Superficies");selected:win.category===1;Layout.fillWidth:true;onClicked:win.category=1}
    NavButton{text:qsTr("Aurora");selected:win.category===2;Layout.fillWidth:true;onClicked:win.category=2}
    NavButton{text:qsTr("Geometría");selected:win.category===3;Layout.fillWidth:true;onClicked:{win.category=3;studio.refreshLimits()}}
    NavButton{text:qsTr("Materiales");selected:win.category===4;Layout.fillWidth:true;onClicked:{win.category=4;studio.refreshLimits()}}
   }
   C.ScrollView{id:body;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;C.ScrollBar.vertical.policy:C.ScrollBar.AsNeeded;contentWidth:availableWidth;contentHeight:pageContent.implicitHeight
    ColumnLayout{id:pageContent;width:body.availableWidth;height:implicitHeight;spacing:3
     ColumnLayout{Layout.fillWidth:true;visible:win.category===6;spacing:8
      id:interactionPage
      Label{text:qsTr("Estilo de interacción");font.bold:true;font.pixelSize:15}
      Detail{text:qsTr("Vista previa en vivo al pasar el cursor por controles propios. Las aplicaciones cerradas recogen su preferencia al abrir.")}
      readonly property bool supported:studio.scopes.includes("interaction.general")&&studio.scopes.includes("motion.interaction.general")
      readonly property var targets:studio.interactionTargets.map(t=>({id:t.id,external:t.external,available:t.available,label:win.interactionLabel(t.id)}))
      readonly property var selected:targets.find(t=>t.id===win.interactionConsumer)||targets[0]||({id:"mind",available:false,external:false})
      Label{text:qsTr("Preferencia general");font.bold:true}
      InteractionControl{consumer:"general";supported:interactionPage.supported}
      Rectangle{Layout.fillWidth:true;Layout.preferredHeight:1;color:"#304157"}
      Label{text:qsTr("Por aplicación");font.bold:true}
      C.ComboBox {
        id:consumerSelector;objectName:"interactionConsumer";Layout.fillWidth:true;enabled:interactionPage.targets.length>0
        model:interactionPage.targets;textRole:"label";valueRole:"id"
        currentIndex:interactionPage.targets.findIndex(t=>t.id===interactionPage.selected.id)
        Accessible.name:qsTr("Aplicación")
        onActivated:index=>win.interactionConsumer=interactionPage.targets[index].id
      }
      InteractionControl{consumer:interactionPage.selected.id;supported:interactionPage.supported&&interactionPage.selected.available}
      Detail {
        text:!interactionPage.supported?qsTr("El receptor general no está disponible. No se aplicarán cambios."):
             !interactionPage.selected.available?qsTr("Este destino no está disponible. Se conservan sus preferencias."):
             interactionPage.selected.external?qsTr("Preferencia instalada: se aplica al abrir. Si la aplicación está abierta, puede mostrar vista previa; Studio no acredita su recepción."):
             qsTr("Receptor local instalado; Studio verifica su respuesta antes de aplicar.")
        color:interactionPage.supported&&interactionPage.selected.available?win.muted:"#e4c487"
      }
      C.Button{text:qsTr("Restaurar solo interacción");objectName:"interactionReset";enabled:interactionPage.supported;Layout.fillWidth:true;onClicked:studio.resetInteraction()}
     }
     ColumnLayout{Layout.fillWidth:true;visible:win.category===5;spacing:5
      Label{text:qsTr("Decoración de ventanas · Klassy");font.bold:true;font.pixelSize:15}
      Detail{text:qsTr("Vista previa real al soltar. Solo decoración Klassy gestionada por KWin, no marcos dibujados por la aplicación.")}
      Detail{visible:!studio.windowsAvailable||studio.windowsNotice.length>0;text:studio.windowsNotice.length?studio.windowsNotice:qsTr("Motor no disponible");color:"#e4c487"}
      ColumnLayout{visible:!!studio.windowConflict.token;Layout.fillWidth:true;spacing:4
       Label{text:qsTr("Cambios externos detectados");color:"#e4c487";font.bold:true}
       Detail{text:qsTr("Los perfiles guardados se conservan. Elige qué hacer con el archivo real de Klassy y su vista previa; se desvinculará solo el estilo activo de Ventanas.")}
       Detail{visible:studio.windowConflict.safePossible===true;text:qsTr("%1 renglones intactos de la vista previa se pueden revertir; %2 modificados externamente o ambiguos se conservarán.").arg(studio.windowConflict.safeCount).arg(studio.windowConflict.preservedCount)}
       Detail{visible:studio.windowConflict.safePossible!==true;text:studio.windowConflict.reason||qsTr("No es posible atribuir con seguridad todos los cambios de vista previa.")}
       C.Button{text:qsTr("Conservar todo como nueva base");Layout.fillWidth:true;onClicked:{resolveConfirm.strategy="adopt";resolveConfirm.token=studio.windowConflict.token;resolveConfirm.open()}}
       C.Button{text:qsTr("Descartar solo vista previa intacta");Layout.fillWidth:true;enabled:studio.windowConflict.safePossible===true;onClicked:{resolveConfirm.strategy="safe";resolveConfirm.token=studio.windowConflict.token;resolveConfirm.open()}}
       C.Button{text:qsTr("Reintentar recuperación autorizada");visible:studio.windowConflict.recoveryPending===true;Layout.fillWidth:true;onClicked:studio.retryWindowRecovery()}
       C.Button{text:qsTr("Volver a revisar");Layout.fillWidth:true;onClicked:studio.refreshWindowStatus()}
      }
      RowLayout{visible:studio.windowsAvailable;Layout.fillWidth:true
       Repeater{model:[qsTr("Forma"),qsTr("Activa"),qsTr("Inactiva"),qsTr("Título")];delegate:NavButton{required property string modelData;required property int index;text:modelData;selected:win.windowPart===index;Layout.fillWidth:true;onClicked:win.windowPart=index}}
      }
      ColumnLayout{visible:studio.windowsAvailable&&win.windowPart===0;Layout.fillWidth:true
       RowNumber{key:"corner";label:qsTr("Redondez");hi:24;step:0.5;commitOnRelease:true}
       RowNumber{key:"outlineWidth";label:qsTr("Contorno");lo:0.5;hi:10;step:0.1;commitOnRelease:true}
       Detail{text:qsTr("Grosor según Klassy. Desactiva ambos contornos para borde decorativo cero; no cambia el área de redimensionado.")}
      }
      ColumnLayout{visible:studio.windowsAvailable&&win.windowPart===1;Layout.fillWidth:true
       Label{text:qsTr("Ventana activa");font.bold:true;color:win.accent}
       ToggleRow{key:"outlineActive";label:qsTr("Contorno activo")}
       ColorRow{key:"edgeActive";label:qsTr("Color")}
       RowNumber{key:"alphaActive";label:qsTr("Opacidad borde");hi:100;step:1;suffix:"%";commitOnRelease:true}
       C.Button{text:qsTr("Opacidad de título…");Layout.fillWidth:true;onClicked:win.windowPart=3}
       C.Button{text:qsTr("Tomar primera luz de Island");Layout.fillWidth:true;onClicked:{
        let v=(studio.styles["island"]||{}).p1||(studio.bases["island"]||{}).p1
        if(win.colorKnown(v))studio.edit("windows","edgeActive",v)
       } enabled:win.colorKnown((studio.styles["island"]||{}).p1||(studio.bases["island"]||{}).p1)}
       Detail{text:qsTr("Copia la primera luz al contorno activo, sin modificar las aplicaciones.")}
      }
      ColumnLayout{visible:studio.windowsAvailable&&win.windowPart===2;Layout.fillWidth:true
       Label{text:qsTr("Ventana inactiva");font.bold:true;color:win.muted}
       ToggleRow{key:"outlineInactive";label:qsTr("Contorno inactivo")}
       ColorRow{key:"edgeInactive";label:qsTr("Color")}
       RowNumber{key:"alphaInactive";label:qsTr("Opacidad borde");hi:100;step:1;suffix:"%";commitOnRelease:true}
       C.Button{text:qsTr("Opacidad de título…");Layout.fillWidth:true;onClicked:win.windowPart=3}
      }
      ColumnLayout{visible:studio.windowsAvailable&&win.windowPart===3;Layout.fillWidth:true
       Label{text:qsTr("Barra de título · Klassy");font.bold:true}
       Detail{text:qsTr("Para comparar, usa una ventana restaurada (no maximizada). El gradiente y la negrita se ven al enfocarla. Para la opacidad inactiva, enfoca otra ventana.")}
       ToggleRow{key:"gradient";label:qsTr("Gradiente (ventana activa)")}
       ToggleRow{key:"separator";label:qsTr("Línea bajo el título");enabled:studio.bases.windows?.separatorPreviewAvailable===true}
       ToggleRow{key:"bold";label:qsTr("Negrita (ventana activa)")}
       Detail{text:studio.bases.windows?.separatorPreviewAvailable===true?qsTr("La línea solo se dibuja en la ventana activa si el marco lo permite."):qsTr("Línea no disponible con la cabecera integrada de este tema. Klassy no la dibuja; se conserva tu preferencia.");color:studio.bases.windows?.separatorPreviewAvailable===true?win.muted:"#e4c487"}
       Label{text:qsTr("Opacidad del marco del título");font.bold:true}
       RowNumber{key:"titleActive";label:qsTr("Activa");lo:65;hi:100;step:1;suffix:"%";commitOnRelease:true}
       RowNumber{key:"titleInactive";label:qsTr("Inactiva");lo:65;hi:100;step:1;suffix:"%";commitOnRelease:true}
       Detail{text:qsTr("Afecta al fondo decorativo del título, no al contenido de la ventana. Las cabeceras compatibles y los títulos maximizados conservan sus reglas nativas. Las aplicaciones con decoración propia pueden no responder.")}
      }
     }
     ColumnLayout{Layout.fillWidth:true;visible:win.category===0;spacing:3
      RowLayout{visible:win.has("border");Layout.fillWidth:true
       Label{text:qsTr("Contorno decorativo");Layout.fillWidth:true}
       C.CheckBox{Accessible.name:qsTr("Activar contorno decorativo");checkState:win.value("border")==="Mixto"?Qt.PartiallyChecked:win.value("border")?Qt.Checked:Qt.Unchecked;nextCheckState:function(){return checkState===Qt.Checked?Qt.Unchecked:Qt.Checked};onClicked:studio.edit(win.scope,"border",checkState===Qt.Checked)}
      }
      Detail{visible:win.scope==="all"&&win.has("border");text:win.targets("border")}
      RowNumber{key:"width";label:qsTr("Grosor");hi:2;step:0.1;suffix:"px"}
      Detail{visible:win.has("width");text:qsTr("0 oculta el borde y conserva el último grosor.")}
      RowNumber{key:"strength";label:qsTr("Intensidad")}
      ColorRow{key:"edge";label:qsTr("Color")}
      Detail{visible:!win.has("border");text:qsTr("Este destino no ofrece un borde decorativo editable.")}
      Detail{visible:win.scope==="popovers";text:qsTr("Solo marcos emergentes propios compatibles, con redondez canónica fija. Se conserva el marco original si no se reconoce el destino. No modifica ventanas de KDE ni el menú compacto de tareas.")}
     }
     ColumnLayout{Layout.fillWidth:true;visible:win.category===1;spacing:8
      ColorRow{key:"tint";label:qsTr("Tinte")}
      RowNumber{key:"fill";label:qsTr("Opacidad");step:0.01}
      Detail{text:win.scope==="all"?qsTr("Todo modifica las superficies compatibles de las cápsulas. El fondo continuo de cada barra se ajusta aparte en Fondo, si está disponible. El contenido conserva su opacidad."):qsTr("Solo cambia el relleno; los iconos y el texto no se atenúan.")}
      Detail{visible:!win.has("fill")&&!win.has("tint");text:qsTr("No hay ajustes de superficie en este destino.")}
     }
     ColumnLayout{Layout.fillWidth:true;visible:win.category===2;spacing:5
      Rectangle{Layout.fillWidth:true;Layout.preferredHeight:32;radius:6;visible:win.has("p1")
       gradient:Gradient{orientation:Gradient.Horizontal
        GradientStop{position:0;color:win.colorKnown(win.value("p1"))?win.value("p1"):"#354659"}
        GradientStop{position:0.5;color:win.colorKnown(win.value("p2"))?win.value("p2"):"#65768a"}
        GradientStop{position:1;color:win.colorKnown(win.value("p3"))?win.value("p3"):"#354659"}
       }
      }
      Detail{visible:win.has("p1")&&[win.value("p1"),win.value("p2"),win.value("p3")].some(v=>!win.colorKnown(v));text:qsTr("Paleta mixta: la muestra no representa un color común.")}
      ColorRow{key:"p1";label:qsTr("Primera luz")}
      ColorRow{key:"p2";label:qsTr("Segunda luz")}
      ColorRow{key:"p3";label:qsTr("Tercera luz")}
      Detail{visible:!win.has("p1")&&!win.has("speed");text:qsTr("Este destino no dispone de una Aurora ambiental editable.")}
      RowNumber{key:"speed";label:qsTr("Velocidad");lo:win.bound(key,"min",0.25);hi:win.bound(key,"max",2);step:0.05;suffix:"×"}
      RowNumber{key:"auroraIntensity";label:qsTr("Luz ambiental");hi:1;step:0.05}
      ToggleRow{key:"pause";label:qsTr("Pausar animación ambiental")}
      Detail{visible:win.has("speed");text:qsTr("Solo Aurora ambiental compatible; en Island se ve al expandirse. Las señales funcionales continúan.")}
     }
     ColumnLayout{Layout.fillWidth:true;visible:win.category===3;spacing:4
      Timer{interval:1000;repeat:true;running:win.visible&&win.category===3;onTriggered:studio.refreshLimits()}
      Detail{visible:studio.adaptation.length>0;text:studio.adaptation; color:"#e4c487"}
      RowNumber{key:"height";label:qsTr("Altura");lo:win.bound(key,"min",0);hi:win.bound(key,"max",0);step:1;suffix:"px";commitOnRelease:true}
      Detail{visible:win.has("height");text:qsTr("Altura nativa: se previsualiza al soltar el deslizador; se restaura al cancelar.")}
      RowNumber{key:"spacing";label:qsTr("Separación");lo:win.bound(key,"min",0);hi:win.bound(key,"max",0);step:2;suffix:"px";commitOnRelease:true}
      RowNumber{key:"margin";label:qsTr("Margen lateral");lo:win.bound(key,"min",0);hi:win.bound(key,"max",0);step:1;suffix:"px";commitOnRelease:true}
      RowNumber{key:"radiusPct";label:qsTr("Redondez");hi:100;step:1;suffix:"%"}
      Detail{visible:win.has("radiusPct");text:qsTr("0 % = recto; 100 % = máxima redondez compatible con el contenido. Se mantienen las esquinas estructurales.")}
      Detail{visible:!win.has("radiusPct")&&!win.has("height")&&!win.has("spacing")&&!win.has("margin");text:qsTr("No hay geometría compatible en este destino.")}
     }
     ColumnLayout{Layout.fillWidth:true;visible:win.category===4;spacing:4
      ToggleRow{key:"blur";label:qsTr("Desenfoque del fondo")}
      ToggleRow{key:"shadow";label:qsTr("Sombra exterior")}
      RowNumber{key:"shadowAlpha";label:qsTr("Intensidad");hi:1;step:0.05}
      RowNumber{key:"shadowSize";label:qsTr("Extensión");hi:win.bound(key,"max",99);step:1;suffix:"px"}
      ColorRow{key:"shadowColor";label:qsTr("Color sombra")}
      Detail{visible:win.has("blur");text:qsTr("El desenfoque es un interruptor del motor local; no modifica el efecto global.")}
      Detail{visible:!win.has("blur")&&!win.has("shadow");text:qsTr("Esta superficie no ofrece materiales independientes comprobados.")}
     }
    }
   }
  }
  Rectangle{Layout.fillWidth:true;Layout.preferredHeight:1;color:"#304157"}
  RowLayout {Layout.fillWidth:true;spacing:6
   Rectangle{Layout.preferredWidth:7;Layout.preferredHeight:7;radius:4;color:studio.dirty?"#f1ce87":win.accent}
   Detail{text:studio.status;font.pixelSize:11;color:studio.dirty?"#f1ce87":win.muted}
  }
  Repeater{model:studio.nativeConflicts;delegate:C.Button{required property var modelData;Layout.fillWidth:true;text:qsTr("Conservar altura externa de %1 (%2 px)").arg(modelData.scope==="top.panel"?qsTr("barra superior"):qsTr("barra inferior")).arg(modelData.height);onClicked:{heightConfirm.entry=modelData;heightConfirm.open()}}}
  RowLayout{Layout.fillWidth:true
   C.Button{text:qsTr("Restaurar todo Aurora Original…");onClicked:resetAllConfirm.open()}
   Item{Layout.fillWidth:true}
   C.Button{text:qsTr("Cancelar");enabled:studio.dirty;onClicked:studio.cancel()}
   C.Button{text:qsTr("Aplicar");enabled:studio.dirty&&!studio.windowConflict.token&&studio.nativeConflicts.length===0;highlighted:true;onClicked:studio.apply()}
  }
 }
}
