import QtQuick
import QtQuick.Controls as Controls
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as Plasma5Support
import "DateDisplay.js" as DateDisplay

KCM.SimpleKCM {
    id: form

    property int cfg_dateFormat
    property bool cfg_use24h
    property var localDateTime: new Date()
    readonly property var previewDate: DateDisplay.calendar(localDateTime, cfg_dateFormat)

    Plasma5Support.DataSource {
        id: clock
        engine: "time"
        connectedSources: ["Local"]
        onDataChanged: {
            const date = data["Local"]?.DateTime
            if (date)
                form.localDateTime = date
        }
        interval: 15000
        intervalAlignment: Plasma5Support.Types.AlignToMinute
    }

    Kirigami.FormLayout {
        Controls.CheckBox {
            Kirigami.FormData.label: i18n("Time:")
            text: i18n("Use 24-hour format")
            checked: form.cfg_use24h
            onToggled: form.cfg_use24h = checked
        }

        Controls.ButtonGroup { id: dateFormats }

        Controls.RadioButton {
            Kirigami.FormData.label: i18n("Date:")
            text: i18n("Calendar with abbreviated month")
            Controls.ButtonGroup.group: dateFormats
            checked: form.cfg_dateFormat === 0
            onClicked: form.cfg_dateFormat = 0
        }

        Controls.RadioButton {
            text: i18n("Day/month")
            Controls.ButtonGroup.group: dateFormats
            checked: form.cfg_dateFormat === 1
            onClicked: form.cfg_dateFormat = 1
        }

        Controls.RadioButton {
            text: i18n("Month/day")
            Controls.ButtonGroup.group: dateFormats
            checked: form.cfg_dateFormat === 2
            onClicked: form.cfg_dateFormat = 2
        }

        Controls.Label {
            Kirigami.FormData.label: i18n("Preview:")
            text: i18n("%1 · %2 %3 %4",
                       DateDisplay.formatTime(form.localDateTime, form.cfg_use24h),
                       form.previewDate.top, form.previewDate.center, form.previewDate.bottom)
        }
    }
}
