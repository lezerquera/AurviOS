// SPDX-License-Identifier: GPL-3.0-or-later
#include <QCoreApplication>
#include <QQmlEngine>
#include <QQmlComponent>
#include <QUrl>
#include <QFileInfo>
#include <QVariant>
#include <KLocalizedQmlContext>
#include <KLocalizedString>
#include <iostream>
#include <memory>
int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    if (argc != 4) return 2;
    const QString lang = QString::fromLocal8Bit(argv[1]);
    if (lang != "en" && lang != "es") return 2;
    KLocalizedString::setLanguages({lang});
    KLocalizedString::addDomainLocaleDir("plasma_applet_com.leza.capsuleai",QString::fromLocal8Bit(argv[2]));
    QQmlEngine engine;
    KLocalization::setupLocalizedContext(&engine);
    engine.setProperty("probeLanguage",lang);
    QQmlComponent component(&engine,QUrl::fromLocalFile(QFileInfo(QString::fromLocal8Bit(argv[3])).absoluteFilePath()));
    std::unique_ptr<QObject> object(component.create());
    if (!object) { for (auto &e:component.errors()) std::cerr << e.toString().toStdString() << '\n'; return 1; }
    QVariant result;
    if (!QMetaObject::invokeMethod(object.get(),"run",Q_RETURN_ARG(QVariant,result),Q_ARG(QVariant,QVariant(lang)))) return 1;
    std::cout << result.toString().toStdString() << '\n';
    return result.toString()==("PASS CATALOG="+lang+" 8 assertions")?0:1;
}
