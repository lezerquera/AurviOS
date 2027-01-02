// Private Studio 06: same running Plasma task model and native activation.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as C
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TM

Item {
    id: overflow
    property var nativeApplet: null
    property bool engaged: false
    readonly property var nativeModel: nativeApplet?.tasksModel??null
    readonly property int count: nativeModel?.count??0
    anchors.fill: parent
    z: 10000
    visible: engaged && nativeApplet!==null
    enabled: visible
    onVisibleChanged: if(!visible) popup.visible=false
    function tr(es,en){return Qt.locale().name.startsWith("es")?es:en}
    function activate(row) {
        if(!nativeApplet||row<0||row>=count)return
        popup.visible=false
        nativeApplet.activateTaskAtIndex(row)
    }
    function invoke(row,act,child) {
        if(!nativeModel||row<0||row>=count)return
        const idx=child===undefined?nativeModel.makeModelIndex(row):nativeModel.makeModelIndex(row,child)
        if(!idx.valid)return
        popup.visible=false
        if(act==="activate")nativeModel.requestActivate(idx)
        else if(act==="new")nativeModel.requestNewInstance(idx)
        else if(act==="minimize")nativeModel.requestToggleMinimized(idx)
        else if(act==="close")nativeModel.requestClose(idx)
    }
    PC.Button {
        id: openButton
        objectName: "aurviTaskOverflow"
        anchors.centerIn: parent
        width: Math.min(parent.width,52)
        height: Math.min(parent.height,44)
        text: "⋯"
        font.pixelSize: 19
        Accessible.name: overflow.tr("Aplicaciones y tareas","Applications and tasks")+" ("+overflow.count+")"
        activeFocusOnTab: true
        onClicked: popup.visible=!popup.visible
        C.ToolTip.visible: hovered
        C.ToolTip.text: Accessible.name
    }
    PlasmaCore.Dialog {
        id: popup
        objectName: "aurviTaskOverflowDialog"
        type: PlasmaCore.Dialog.Normal
        location: PlasmaCore.Types.BottomEdge
        visualParent: openButton
        flags: Qt.Popup | Qt.FramelessWindowHint
        hideOnWindowDeactivate: true
        visible: false
        onVisibleChanged: if(visible){requestActivate();Qt.callLater(()=>{if(listRepeater.count>0)listRepeater.itemAt(0)?.primary?.forceActiveFocus()})}
        mainItem: Rectangle {
            id: box
            width: 320
            height: Math.min(440, Math.max(110, header.implicitHeight+subtitle.implicitHeight+rows.implicitHeight+42))
            color:"#101b29"
            radius:12
            border.color:"#4c657a"
            Keys.onEscapePressed: popup.visible=false
            ColumnLayout {
                anchors.fill:parent
                anchors.margins:10
                spacing:5
                Text {id:header;Layout.fillWidth:true;text:overflow.tr("Aplicaciones y tareas","Applications and tasks");font.pixelSize:15;font.bold:true;color:"#e5eff9"}
                Text {id:subtitle;Layout.fillWidth:true;text:overflow.tr("Selecciona una tarea · mismo gestor de Plasma","Select a task · same Plasma manager");font.pixelSize:11;color:"#a7becd";wrapMode:Text.WordWrap}
                C.ScrollView {
                    id:scroll
                    Layout.fillWidth:true
                    Layout.fillHeight:true
                    contentWidth:availableWidth
                    contentHeight:rows.implicitHeight
                    clip:true
                    C.ScrollBar.vertical.policy:C.ScrollBar.AsNeeded
                    ColumnLayout {
                        id:rows
                        width:scroll.availableWidth
                        spacing:3
                        Repeater {
                            id:listRepeater
                            model:popup.visible?overflow.nativeModel:null
                            delegate: ColumnLayout {
                                id:entry
                                required property int index
                                required property var model
                                property alias primary:taskButton
                                property bool groupOpen:false
                                Layout.fillWidth:true
                                spacing:3
                                RowLayout {
                                    Layout.fillWidth:true
                                    spacing:4
                                    C.Button {
                                        id:taskButton
                                        objectName:"aurviOverflowTask-"+entry.index
                                        Layout.fillWidth:true
                                        Layout.preferredHeight:44
                                        leftPadding:8;rightPadding:8
                                        text:(entry.model.display??entry.model.AppName??overflow.tr("Aplicación","Application"))+(entry.model.IsGroupParent?" ("+entry.model.ChildCount+")":"")
                                        activeFocusOnTab:true
                                        Accessible.name:text
                                        function choose(){if(entry.model.IsGroupParent)entry.groupOpen=!entry.groupOpen;else overflow.activate(entry.index)}
                                        onClicked:choose()
                                        Keys.onReturnPressed:choose()
                                        Keys.onEnterPressed:choose()
                                        Keys.onMenuPressed:actions.open()
                                        Keys.onEscapePressed:popup.visible=false
                                        onActiveFocusChanged:if(activeFocus){let f=scroll.contentItem;let y=entry.y; if(y<f.contentY)f.contentY=y;else if(y+height>f.contentY+f.height)f.contentY=Math.max(0,y+height-f.height)}
                                        contentItem:RowLayout {
                                            spacing:7
                                            Kirigami.Icon {Layout.preferredWidth:27;Layout.preferredHeight:27;source:entry.model.decoration}
                                            Text {Layout.fillWidth:true;color:"#e5eff9";text:taskButton.text;font.pixelSize:12
                                                wrapMode:Text.Wrap;verticalAlignment:Text.AlignVCenter;maximumLineCount:2;elide:Text.ElideRight}
                                        }
                                        background:Rectangle{radius:6;color:taskButton.hovered?"#284556":"#19293b";border.width:taskButton.activeFocus?2:1;border.color:taskButton.activeFocus?"#7fdedc":"#3c5268"}
                                        C.ToolTip.visible:hovered;C.ToolTip.text:text
                                    }
                                    C.Button {
                                        id:more
                                        Layout.preferredWidth:42
                                        Layout.preferredHeight:44
                                        text:"⋯"
                                        Accessible.name:overflow.tr("Acciones para ","Actions for ")+taskButton.text
                                        onClicked:actions.open()
                                        Keys.onEscapePressed:popup.visible=false
                                        C.Menu {
                                            id:actions
                                            C.MenuItem {text:overflow.tr("Abrir / activar","Open / activate");onTriggered:taskButton.choose()}
                                            C.MenuItem {text:overflow.tr("Nueva instancia","New instance");enabled:!entry.model.IsStartup;onTriggered:overflow.invoke(entry.index,"new")}
                                            C.MenuItem {text:overflow.tr("Minimizar / restaurar","Minimize / restore");enabled:entry.model.IsWindow&&!entry.model.IsGroupParent;onTriggered:overflow.invoke(entry.index,"minimize")}
                                            C.MenuItem {text:overflow.tr("Cerrar ventana","Close window");enabled:entry.model.IsWindow&&!entry.model.IsGroupParent;onTriggered:overflow.invoke(entry.index,"close")}
                                        }
                                    }
                                }
                                Repeater {
                                    model:entry.groupOpen?entry.model.ChildCount:0
                                    delegate: C.Button {
                                        id:childButton
                                        required property int index
                                        Layout.fillWidth:true
                                        Layout.leftMargin:14
                                        Layout.preferredHeight:42
                                        text:String(overflow.nativeModel.data(overflow.nativeModel.makeModelIndex(entry.index,index),0)||overflow.tr("Ventana","Window"))+" · "+(index+1)
                                        Accessible.name:text
                                        onClicked:overflow.invoke(entry.index,"activate",index)
                                        Keys.onReturnPressed:overflow.invoke(entry.index,"activate",index)
                                        Keys.onEscapePressed:popup.visible=false
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
