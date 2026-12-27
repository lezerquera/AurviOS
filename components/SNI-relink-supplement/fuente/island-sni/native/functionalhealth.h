#pragma once

#include <QCoreApplication>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <cstring>
#include <ctime>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

class FunctionalHealth final : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    Q_INVOKABLE QString monotonicNs() const
    {
        timespec timestamp{};
        if (clock_gettime(CLOCK_MONOTONIC, &timestamp) != 0)
            return {};
        return QString::number(qint64(timestamp.tv_sec) * 1000000000 + timestamp.tv_nsec);
    }

    Q_INVOKABLE void start()
    {
        // QML singletons are per engine. The timer belongs to plasmashell.
        static const bool started = startApplicationTimer();
        Q_UNUSED(started);
    }

private:
    static bool startApplicationTimer()
    {
        QByteArray path = qgetenv("XDG_RUNTIME_DIR");
        if (path.isEmpty())
            path = "/run/user/" + QByteArray::number(getuid());
        path += "/capsule-core/functional-health.sock";

        sockaddr_un receiver{};
        receiver.sun_family = AF_UNIX;
        if (path.size() >= qsizetype(sizeof(receiver.sun_path)))
            return false;
        std::memcpy(receiver.sun_path, path.constData(), size_t(path.size()));

        auto *timer = new QTimer(QCoreApplication::instance());
        timer->setTimerType(Qt::PreciseTimer);
        timer->setInterval(2000);
        QObject::connect(timer, &QTimer::timeout, timer, [receiver] {
            timespec timestamp{};
            if (clock_gettime(CLOCK_MONOTONIC, &timestamp) != 0)
                return;
            const QByteArray sample = QByteArray::number(
                qint64(timestamp.tv_sec) * 1000000000 + timestamp.tv_nsec);
            const int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
            if (fd < 0)
                return;
            // Unbound socket, one attempt. A full or absent receiver drops the sample.
            sendto(fd, sample.constData(), size_t(sample.size()), MSG_DONTWAIT | MSG_NOSIGNAL,
                   reinterpret_cast<const sockaddr *>(&receiver), sizeof(receiver));
            close(fd);
        });
        timer->start();
        return true;
    }
};
