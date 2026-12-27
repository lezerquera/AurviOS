import org.kde.plasma.configuration 2.0

ConfigModel {
    ConfigCategory { name: i18n("Aurora"); icon: "preferences-desktop-theme"; source: "configCapsuleHome.qml" }
    ConfigCategory { name: i18n("Contornos"); icon: "draw-rectangle"; source: "configCapsuleElements.qml" }
    ConfigCategory { name: i18n("Disposición"); icon: "view-grid"; source: "configCapsuleLayout.qml" }
    ConfigCategory { name: i18n("Avanzado"); icon: "color-management"; source: "configAppearance.qml" }
}
