import QtQuick
import org.kde.plasma.configuration

ConfigModel {
    ConfigCategory {
        name: i18n("Date and time")
        icon: "preferences-system-time"
        source: "configDateTime.qml"
    }
    ConfigCategory {
        name: i18n("Geographic location")
        icon: "find-location"
        source: "configLocation.qml"
    }
}
