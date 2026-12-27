import QtQuick
Item {
 id: root
 property string iconName: ""
 property string fallback: "capsule"
 property color ink: "white"
 property bool logo: false
 Image {
  id: themed
  anchors.fill: parent
  source: root.logo && capsuleLogo.toString() !== "" ? capsuleLogo : (availableThemeIcons.indexOf(root.iconName) >= 0 ? "image://theme/"+root.iconName : "")
  sourceSize: Qt.size(96,96)
  fillMode: Image.PreserveAspectFit
  visible: status === Image.Ready
 }
 Glyph { anchors.fill: parent; name:root.fallback; ink:root.ink; visible:!themed.visible }
}
