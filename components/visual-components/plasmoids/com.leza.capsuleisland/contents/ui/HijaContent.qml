import QtQuick
import "HijaContent.js" as Content

// Pure content. No lifecycle, surface ownership, timers, commands or producer.
Item {
    id: view
    property var value: ({})
    property bool compact: false
    property bool headerOnly: false
    property bool messageFirstHeader: false
    property bool showSource: true
    property bool showTitle: true
    property bool showSummary: true
    readonly property var model: Content.project(value)
    readonly property bool titleTruncated: messageFirstHeader && headerOnly ? primaryHeading.truncated : heading.truncated
    readonly property bool hasContent: column.implicitHeight > 0
    readonly property real fullContentHeight: column.implicitHeight
    implicitHeight: messageFirstHeader && headerOnly ? primaryHeader.implicitHeight : column.implicitHeight
    Column {
        id: primaryHeader
        visible: view.messageFirstHeader && view.headerOnly
        width: parent.width; spacing: 3
        Text {
            id: primaryHeading; objectName: 'messageFirstTitle'
            width: parent.width; text: view.model.title; textFormat: Text.PlainText
            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            font.pixelSize: 14; font.weight: Font.DemiBold; color: '#EAF7FF'
        }
        Text {
            objectName: 'messageFirstSource'
            width: parent.width; height: 13
            text: view.model.source; textFormat: Text.PlainText; elide: Text.ElideRight
            font.pixelSize: 11; color: '#ADBDCA'
        }
    }
    Column {
        id: column
        visible: !(view.messageFirstHeader && view.headerOnly)
        width: parent.width
        spacing: view.compact ? 3 : 6
        Row {
            width: parent.width
            height: visible ? 13 : 0
            visible: view.showSource && (!!view.model.source || !!view.model.label)
            spacing: 6
            Text {
                objectName: 'sourceLabel'
                width: Math.max(0,parent.width-status.implicitWidth-(status.visible ? parent.spacing : 0))
                text: view.model.source; textFormat: Text.PlainText; elide: Text.ElideRight
                font.pixelSize: 11; color: '#ADBDCA'
            }
            Text {
                id: status; objectName: 'statusLabel'
                visible: !!view.model.label
                text: view.model.mark+' '+view.model.label; textFormat: Text.PlainText
                font.pixelSize: 11; color: view.model.color
            }
        }
        Text {
            objectName: 'originLabel'
            visible: !view.headerOnly && !view.compact && !!text && text !== view.model.source
            width: parent.width; text: view.model.origin; textFormat: Text.PlainText; wrapMode: Text.Wrap
            font.pixelSize: 11; color: '#ADBDCA'
        }
        Text {
            id: heading; objectName: 'contentTitle'
            visible: view.showTitle && !!text
            width: parent.width; text: view.model.title; textFormat: Text.PlainText
            wrapMode: Text.Wrap; maximumLineCount: view.headerOnly ? 2 : 2147483647
            elide: view.headerOnly ? Text.ElideRight : Text.ElideNone
            font.pixelSize: view.compact ? 14 : 15; font.weight: Font.DemiBold; color: '#EAF7FF'
        }
        Rectangle {
            objectName: 'progressTrack'
            visible: !view.headerOnly && view.model.working && (!view.compact || view.model.fraction !== null)
            width: parent.width; height: 3; radius: 1.5; color: '#26313E'
            Rectangle {
                objectName: 'progressFill'
                width: parent.width * (view.model.fraction === null ? 0 : view.model.fraction)
                height: parent.height; radius: parent.radius; visible: view.model.fraction !== null
                color: '#7DCBCB'
            }
            // Unknown progress is labelled as a stage, not drawn as a fictitious percentage.
        }
        Column {
            objectName: 'metricRow'
            width: parent.width
            visible: !view.headerOnly && view.model.kind === 'metric'
            spacing: 6
            Text { width:parent.width; wrapMode:Text.WrapAnywhere; text: view.model.metric ? String(view.model.metric.value) : ''; font.pixelSize: 26; font.weight: Font.DemiBold; color:'#EAF7FF'; textFormat:Text.PlainText }
            Text { width:parent.width; wrapMode:Text.Wrap; text:view.model.metric ? view.model.metric.unit : ''; font.pixelSize:12; color:'#ADBDCA'; textFormat:Text.PlainText }
        }
        Text {
            objectName: 'metricContext'; visible: !view.headerOnly && view.model.kind==='metric' && !!text
            width:parent.width; text:view.model.metric ? view.model.metric.context : ''; font.pixelSize:11; color:'#ADBDCA'; wrapMode:Text.Wrap; textFormat:Text.PlainText
        }
        Text {
            objectName: 'contentSummary'
            visible: !view.headerOnly && view.showSummary && !!text
            width: parent.width; text: view.model.summary; textFormat: Text.PlainText; wrapMode: Text.Wrap
            font.pixelSize: 13; color: '#D1DDE7'
            lineHeightMode: view.compact ? Text.FixedHeight : Text.ProportionalHeight
            lineHeight: view.compact ? 18 : 1.2
        }
    }
}
