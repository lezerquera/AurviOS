#include "telemetry.h"
#include "processes.h"
#include "control.h"
#include "corestatus.h"
#include "labflags.h"
#include <QEvent>
#include <QElapsedTimer>
#include <atomic>
#include <thread>
#include <chrono>
#include <functional>
#include <QGuiApplication>
#include <QTranslator>
#include <QLocale>
#include <QFileInfo>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QQuickImageProvider>
#include <QIcon>
#include <QFileInfo>
#include <QPainterPath>
#include <QRegion>
#include <QTimer>
#include <QDebug>
#include <QUrl>
#ifdef CAPSULE_KWIN_BLUR
#include <KWindowEffects>
#endif
class ThemeProvider : public QQuickImageProvider {
public:
    ThemeProvider() : QQuickImageProvider(QQuickImageProvider::Pixmap) {}
    QPixmap requestPixmap(const QString &id, QSize *size, const QSize &requestedSize) override {
        const QSize target = requestedSize.isValid() ? requestedSize : QSize(96,96);
        QPixmap pix = QIcon::fromTheme(id).pixmap(target);
        if (size) *size = pix.size();
        return pix;
    }
};
class WindowLifecycle : public QObject {
public:
    std::function<void()> update;
    bool eventFilter(QObject *object, QEvent *event) override {
        if(event->type()==QEvent::Expose || event->type()==QEvent::WindowStateChange || event->type()==QEvent::Show || event->type()==QEvent::Hide)
            QTimer::singleShot(0,this,[this]{if(update)update();});
        return QObject::eventFilter(object,event);
    }
};
int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    QTranslator ownTranslations;
    if (ownTranslations.load(QLocale(), QStringLiteral("aurvios-vigia"), QStringLiteral("_"), QStringLiteral(":/i18n")))
        app.installTranslator(&ownTranslations);
    QQuickWindow::setDefaultAlphaBuffer(true);
    app.setApplicationName("Capsule Vigía");
    app.setOrganizationName("Capsule OS");
    app.setApplicationVersion(QStringLiteral(CAPSULE_APP_VERSION));
    app.setDesktopFileName(QStringLiteral("org.capsuleos.Vigia"));
    app.setApplicationDisplayName(QStringLiteral("Aurvi Vigía"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("capsule-vigia-ui")));
    Telemetry telemetry;
    Processes processes;
    Control control;
    CoreStatus core;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("telemetry", &telemetry);
    engine.rootContext()->setContextProperty("labNoAurora", lab::off("CAPSULE_VIGIA_NO_AURORA"));
    engine.rootContext()->setContextProperty("labNoViews", lab::off("CAPSULE_VIGIA_NO_VIEWS"));
    engine.rootContext()->setContextProperty("coreStatus", &core);
    engine.rootContext()->setContextProperty("processes", &processes);
    engine.rootContext()->setContextProperty("monitorControl", &control);
    engine.addImageProvider(QStringLiteral("theme"), new ThemeProvider);
    QStringList icons;
    for (const auto &name : {"capsule", "zen-browser", "plasma", "kwin", "security-high"})
        if (QIcon::hasThemeIcon(QString::fromLatin1(name))) icons << QString::fromLatin1(name);
    QString logo = qEnvironmentVariable("CAPSULE_VIGIA_LOGO");
    if (logo.isEmpty()) logo = qEnvironmentVariable("CAPSULE_MONITOR_LOGO");
    const QUrl logoUrl = !logo.isEmpty() && QFileInfo(logo).isFile() ? QUrl::fromLocalFile(QFileInfo(logo).absoluteFilePath()) : QUrl();
    engine.rootContext()->setContextProperty(QStringLiteral("capsuleLogo"), logoUrl);
    engine.rootContext()->setContextProperty(QStringLiteral("availableThemeIcons"), icons);
    qInfo() << "Capsule Vigía: icon theme:" << QIcon::themeName() << "resolved:" << icons << "logo:" << logoUrl;
    engine.load(QUrl(QStringLiteral("qrc:/qml/Main.qml")));
    if (engine.rootObjects().isEmpty()) return 1;
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!window) return 1;
    WindowLifecycle lifecycle;
    lifecycle.update=[&]{
        const bool active=window->isVisible() && window->visibility()!=QWindow::Minimized && window->isExposed() && !window->property("minimizeRequested").toBool();
        if(window->property("runtimeActive").toBool()!=active){window->setProperty("runtimeActive",active);if(lab::trace())qInfo()<<"lab window active"<<active<<"exposed"<<window->isExposed()<<"visibility"<<window->visibility();}
        telemetry.setVisible(active);
        processes.setVisible(active && window->property("selected").toString()==QStringLiteral("Procesos") && !lab::off("CAPSULE_VIGIA_NO_PROCESSES") && !lab::off("CAPSULE_VIGIA_NO_VIEWS"));
        core.setVisible(active && !lab::off("CAPSULE_VIGIA_NO_CORE"));
    };
    window->installEventFilter(&lifecycle);
    QObject::connect(window,&QWindow::visibilityChanged,&lifecycle,lifecycle.update);
    QTimer lifecycleTimer; lifecycleTimer.setInterval(500); QObject::connect(&lifecycleTimer,&QTimer::timeout,&lifecycle,lifecycle.update); lifecycleTimer.start();
    lifecycle.update();
    // Diagnostic watchdog never restarts or kills the application. One warning per stall.
    using Clock=std::chrono::steady_clock;
    auto stamp=[](){return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch()).count();};
    std::atomic<long long> heartbeat{static_cast<long long>(stamp())}; std::atomic<bool> stop{false};
    QTimer pulse; pulse.setInterval(500); QObject::connect(&pulse,&QTimer::timeout,&app,[&]{heartbeat.store(stamp());}); pulse.start();
    std::thread watchdog([&]{bool reported=false;while(!stop.load()){std::this_thread::sleep_for(std::chrono::milliseconds(500));const auto lag=stamp()-heartbeat.load();if(lag>5000&&!reported){qWarning()<<"VIGIA LAB: main event loop heartbeat delayed (ms)"<<lag;reported=true;}else if(lag<1500&&reported){qWarning()<<"VIGIA LAB: main event loop recovered";reported=false;}}});

#ifdef CAPSULE_KWIN_BLUR
    auto refresh = [window]() {
        if (!window->isVisible()) return;
        const bool available = KWindowEffects::isEffectAvailable(KWindowEffects::BlurBehind);
        if (available) {
            QPainterPath path;
            path.addRoundedRect(QRectF(2,2,window->width()-4,window->height()-4),20,20);
            KWindowEffects::enableBlurBehind(window,true,QRegion(path.toFillPolygon().toPolygon()));
        }
        if (window->property("compositorGlass").toBool() != available)
            window->setProperty("compositorGlass",available);
    };
    QTimer resizeTimer;
    resizeTimer.setSingleShot(true);
    resizeTimer.setInterval(120);
    QObject::connect(&resizeTimer,&QTimer::timeout,window,refresh);
    QObject::connect(window,&QWindow::widthChanged,&resizeTimer,[&resizeTimer](){resizeTimer.start();});
    QObject::connect(window,&QWindow::heightChanged,&resizeTimer,[&resizeTimer](){resizeTimer.start();});
    QObject::connect(window,&QWindow::visibleChanged,&resizeTimer,[&resizeTimer](){resizeTimer.start();});
    refresh();
    QTimer::singleShot(700,window,[window,refresh](){refresh();qInfo()<<"Capsule Vigía: blur available/requested:"<<window->property("compositorGlass").toBool();});
#else
    qInfo() << "Capsule Vigía: KF6WindowSystem unavailable; opaque fallback";
#endif
    const int result=app.exec();stop.store(true);watchdog.join();return result;
}
