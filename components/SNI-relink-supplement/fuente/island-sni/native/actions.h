#pragma once
#include <QObject>
#include <QtQml/qqmlregistration.h>
#include <QDBusMessage>
#include <QDBusConnection>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDBusObjectPath>
#include <QMenu>
#include "dbusmenu/dbusmenuimporter.h"

// Consumes published item endpoints. Never owns or registers a watcher.
class Actions : public QObject {
    Q_OBJECT
    QML_ELEMENT
public:
    using QObject::QObject;
    Q_INVOKABLE void invoke(const QString &endpoint, const QString &method, int x, int y) {
        const auto slash = endpoint.indexOf('/');
        const auto service = slash < 0 ? endpoint : endpoint.left(slash);
        const auto path = slash < 0 ? QStringLiteral("/StatusNotifierItem") : endpoint.mid(slash);
        if (method != QStringLiteral("ContextMenu")) {
            auto call = QDBusMessage::createMethodCall(service, path, "org.kde.StatusNotifierItem", method);
            call << x << y;
            QDBusConnection::sessionBus().asyncCall(call);
            return;
        }
        auto call = QDBusMessage::createMethodCall(service, path, "org.freedesktop.DBus.Properties", "Get");
        call << "org.kde.StatusNotifierItem" << "Menu";
        auto watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [=, this] {
            QDBusPendingReply<QDBusVariant> reply = *watcher;
            watcher->deleteLater();
            const auto menuPath = reply.isError() ? QString() : qvariant_cast<QDBusObjectPath>(reply.value().variant()).path();
            if (menuPath.isEmpty() || menuPath == "/") {
                auto fallback = QDBusMessage::createMethodCall(service, path, "org.kde.StatusNotifierItem", "ContextMenu");
                fallback << x << y;
                QDBusConnection::sessionBus().asyncCall(fallback);
                return;
            }
            auto importer = new DBusMenuImporter(service, menuPath, this);
            connect(importer, &DBusMenuImporter::menuUpdated, importer, [=] {
                auto menu = importer->menu();
                if (!menu) { importer->deleteLater(); return; }
                QObject::disconnect(importer, &DBusMenuImporter::menuUpdated, importer, nullptr);
                QObject::connect(menu, &QMenu::aboutToHide, importer, &QObject::deleteLater);
                menu->popup(QPoint(x, y));
            });
            importer->updateMenu();
        });
    }
};
