/* One native desktop confirmation. No command-line approval switch in production.
 * Tests compile a separate binary whose QTest click drives the same real dialog.
 */
#include <QApplication>
#include <QProcess>
#include <QProcessEnvironment>
#include <QDialog>
#include <QLabel>
#include <QVBoxLayout>
#include <QHBoxLayout>
#include <QPushButton>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QTimer>
#include <QRegularExpression>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QKeyEvent>
#include <cstdio>
#ifdef AURVI_QA
#include <QTest>
#endif
#ifndef AURVI_WORKER
#define AURVI_WORKER "/usr/lib/capsule/actions/audio_consent_worker.py"
#endif
// Return/Escape never grants permission. Space on an explicitly focused
// Authorize button or a mouse click is an intentional affirmative action.
class ConsentKeyFilter : public QObject {
    QDialog &box;
public:
    explicit ConsentKeyFilter(QDialog &b):box(b){}
    bool eventFilter(QObject *, QEvent *event) override {
        if(event->type()==QEvent::KeyPress) {
            auto *key=static_cast<QKeyEvent*>(event);
            if(key->key()==Qt::Key_Return||key->key()==Qt::Key_Enter||key->key()==Qt::Key_Escape){box.reject();return true;}
        }
        return false;
    }
};
static QJsonObject line(QProcess &p,int timeout) {
    QElapsedTimer t;t.start();
    while(!p.canReadLine()&&t.elapsed()<timeout&&p.state()!=QProcess::NotRunning)
        p.waitForReadyRead(qMax(1,timeout-int(t.elapsed())));
    const auto b=p.readLine(32769);
    if(b.size()>32768)return {};
    return QJsonDocument::fromJson(b).object();
}
static int emitJson(const QJsonObject&o){auto b=QJsonDocument(o).toJson(QJsonDocument::Compact);fprintf(stdout,"%s\n",b.constData());fflush(stdout);return 0;}
int main(int argc,char **argv) {
    QApplication app(argc,argv);
    const auto args=app.arguments();
    if(args.size()!=4)return emitJson({{"phase","invalid"}});
    const QRegularExpression hex("^[a-f0-9]{64}$"),ophex("^[a-f0-9]{32}$");
    if(!QStringList{"no-sound","app-sound","wrong-output"}.contains(args[1])||!hex.match(args[2]).hasMatch()||
       (!args[3].isEmpty()&&!ophex.match(args[3]).hasMatch()))return emitJson({{"phase","invalid"}});
    QProcess p;
    QProcessEnvironment env;
    for(const QString name:{"HOME","XDG_RUNTIME_DIR","LANG","LC_ALL","WAYLAND_DISPLAY","DISPLAY","DBUS_SESSION_BUS_ADDRESS","XAUTHORITY"})if(qEnvironmentVariableIsSet(name.toUtf8()))env.insert(name,qEnvironmentVariable(name.toUtf8()));
    env.insert("PATH","/usr/bin");env.insert("PYTHONDONTWRITEBYTECODE","1");
    p.setProcessEnvironment(env);p.start("/usr/bin/python",{AURVI_WORKER,args[1],args[2],args[3]});
    if(!p.waitForStarted(2000))return emitJson({{"phase","unavailable"}});
    auto plan=line(p,8000);
    if(plan.value("phase").toString()!="pending"){p.waitForFinished(1000);return emitJson(plan.isEmpty()?QJsonObject{{"phase","unavailable"}}:plan);}
    if(!ophex.match(plan.value("operation").toString()).hasMatch()||!hex.match(plan.value("digest").toString()).hasMatch()){
        p.closeWriteChannel();p.waitForFinished(1000);return emitJson({{"phase","invalid"}});
    }
    QDialog box;
    box.setWindowTitle("Aurvi Mind · Sonido");
    box.setMinimumWidth(365);
    auto layout=new QVBoxLayout(&box);
    auto heading=new QLabel(plan.value("change").toString()+": "+plan.value("target").toString(),&box);
    heading->setTextFormat(Qt::PlainText);heading->setWordWrap(true);layout->addWidget(heading);
    auto scope=new QLabel(plan.value("scope").toString(),&box);
    scope->setWordWrap(true);scope->setTextFormat(Qt::PlainText);layout->addWidget(scope);
    auto buttons=new QHBoxLayout;buttons->addStretch();
    auto yes=new QPushButton("Autorizar",&box);auto no=new QPushButton("Cancelar",&box);
    buttons->addWidget(yes);buttons->addWidget(no);layout->addLayout(buttons);
    yes->setAutoDefault(false);yes->setDefault(false);no->setAutoDefault(true);no->setDefault(true);
    QObject::connect(yes,&QPushButton::clicked,&box,&QDialog::accept);
    QObject::connect(no,&QPushButton::clicked,&box,&QDialog::reject);
    ConsentKeyFilter guard(box);box.installEventFilter(&guard);yes->installEventFilter(&guard);no->installEventFilter(&guard);
    QTimer::singleShot(0,&box,[&](){no->setFocus(Qt::OtherFocusReason);});
    QTimer::singleShot(85000,&box,&QDialog::reject);
#ifdef AURVI_QA
    QTimer::singleShot(120,&box,[&](){QTest::mouseClick(qEnvironmentVariableIsSet("AURVI_QA_CANCEL")?no:yes,Qt::LeftButton);});
#endif
    auto decision=box.exec()==QDialog::Accepted?"approve":"deny";
    QJsonObject req={{"operation",plan.value("operation")},{"digest",plan.value("digest")},{"decision",decision}};
    auto msg=QJsonDocument(req).toJson(QJsonDocument::Compact)+"\n";
    p.write(msg);p.waitForBytesWritten(1000);p.closeWriteChannel();
    auto out=line(p,35000);
    if(out.isEmpty())out={{"phase","uncertain"},{"operation",plan.value("operation")},{"answer","No llegó el recibo; volver a consultar sin repetir."}};
    // Avoid killing an in-flight worker by QProcess destruction after deadline.
    if(p.state()!=QProcess::NotRunning)p.waitForFinished(10000);
    return emitJson(out);
}
