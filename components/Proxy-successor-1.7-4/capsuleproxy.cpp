// New, independent AurviOS private QA candidate, not corresponding source of V10.
// Uses public Qt Widgets APIs and the observable desktop visual contract.
#include <QApplication>
#include <QProxyStyle>
#include <QStyleFactory>
#include <QStylePlugin>
#include <QStyleOption>
#include <QPainter>
#include <QLinearGradient>
#include <QAbstractItemView>
#include <QPalette>
#include <QHash>
#include <QWidget>
#include <QPointer>
#include <QCoreApplication>
#include <QEvent>

namespace {
enum class Surface { None, Location, Places };
Surface surface(const QWidget *w) {
    if (!w || QCoreApplication::applicationName().compare(QStringLiteral("dolphin"), Qt::CaseInsensitive) != 0) return Surface::None;
    if (w->inherits("KUrlNavigator")) return Surface::Location;
    if (w->inherits("KFilePlacesView") || w->inherits("PlacesPanel")) return Surface::Places;
    return Surface::None;
}
QColor mixed(const QColor &a, const QColor &b, qreal t) {
    return QColor::fromRgbF(a.redF()*(1-t)+b.redF()*t,a.greenF()*(1-t)+b.greenF()*t,a.blueF()*(1-t)+b.blueF()*t,1);
}
QLinearGradient ribbon(const QPalette &pal, Surface s) {
    const QColor base=pal.color(QPalette::Window);
    const bool dark=base.lightnessF()<0.5;
    QLinearGradient g(s==Surface::Location?QPointF(0,0.5):QPointF(0.5,0),s==Surface::Location?QPointF(1,0.5):QPointF(0.5,1));
    g.setCoordinateMode(QGradient::ObjectBoundingMode);
    if(dark) {
        if(s==Surface::Location) { g.setColorAt(0,mixed(base,QColor("#426451"),0.44));g.setColorAt(1,mixed(base,QColor("#705070"),0.38)); }
        else {
            // Match the observed dark ribbon's stops, retaining palette adaptation.
            g.setColorAt(0,mixed(base,QColor("#1c5033"),0.55));
            g.setColorAt(0.33,mixed(base,QColor("#155171"),0.55));
            g.setColorAt(0.66,mixed(base,QColor("#361f6e"),0.50));
            g.setColorAt(1,mixed(base,QColor("#521650"),0.50));
        }
    } else {
        g.setColorAt(0,mixed(base,QColor("#7fc2a8"),0.18));g.setColorAt(0.5,mixed(base,QColor("#8db7e0"),0.14));g.setColorAt(1,mixed(base,QColor("#cda8df"),0.22));
    }
    return g;
}
class AuroraProxy final:public QProxyStyle {
    struct Original {QPalette palette; bool autoFill; bool styled; bool opaque;};
    QHash<QWidget*,Original> original;
    void remember(QWidget *w) {
        if(!w || original.contains(w))return;
        original.insert(w,{w->palette(),w->autoFillBackground(),w->testAttribute(Qt::WA_StyledBackground),w->testAttribute(Qt::WA_OpaquePaintEvent)});
        connect(w,&QObject::destroyed,this,[this,w]{original.remove(w);});
    }
    void restore(QWidget *w){auto it=original.find(w);if(it==original.end())return;const auto saved=it.value();original.erase(it);w->setAttribute(Qt::WA_StyledBackground,saved.styled);w->setAutoFillBackground(saved.autoFill);w->setAttribute(Qt::WA_OpaquePaintEvent,saved.opaque);w->setPalette(saved.palette);}
public:
    explicit AuroraProxy(QStyle *base):QProxyStyle(base){setObjectName(QStringLiteral("capsuleproxy"));}
    bool eventFilter(QObject *o,QEvent *e) override {
        // A scroll bar can change the viewport independently of the parent.
        // Queue decoration invalidation only for geometry/visibility changes.
        if(e->type()==QEvent::Resize||e->type()==QEvent::Move||e->type()==QEvent::Show||e->type()==QEvent::Hide){
            if(auto *vp=qobject_cast<QWidget*>(o)){
                if(auto *view=qobject_cast<QAbstractItemView*>(vp->parentWidget())){
                    if(view->viewport()==vp && surface(view)==Surface::Places)view->update();
                }
            }
        }
        return QProxyStyle::eventFilter(o,e);
    }
    void polish(QWidget *w) override {
        QProxyStyle::polish(w);const auto kind=surface(w);if(kind==Surface::None)return;
        remember(w);w->setAttribute(Qt::WA_StyledBackground,true);w->setAutoFillBackground(false);
        if(auto *view=qobject_cast<QAbstractItemView*>(w)){
            auto *vp=view->viewport();
            if(vp){
                remember(vp);
                if(kind==Surface::Places){
                    // One rounded backing on the view. A second opaque viewport
                    // fill conceals corners and prevents the parent's paint region.
                    vp->setAutoFillBackground(false);
                    vp->setAttribute(Qt::WA_OpaquePaintEvent,false);
                    vp->installEventFilter(this);
                } else {
                    auto pal=vp->palette();const QBrush brush(ribbon(w->palette(),kind));
                    pal.setBrush(QPalette::Base,brush);pal.setBrush(QPalette::Window,brush);
                    vp->setPalette(pal);vp->setAutoFillBackground(true);
                }
            }
        }
    }
    void unpolish(QWidget *w) override {
        if(w)w->removeEventFilter(this);
        if(auto *view=qobject_cast<QAbstractItemView*>(w)) { if(auto *vp=view->viewport()){vp->removeEventFilter(this);restore(vp);} }
        restore(w);
        QProxyStyle::unpolish(w);
    }
    void drawPrimitive(PrimitiveElement element,const QStyleOption *o,QPainter *p,const QWidget *w=nullptr) const override {
        const auto kind=surface(w);
        const bool location=kind==Surface::Location && (element==PE_Widget || element==PE_PanelLineEdit || element==PE_FrameLineEdit || element==PE_Frame);
        const bool places=kind==Surface::Places && element==PE_Widget;
        if(!o || !p || (!location && !places) || o->rect.isEmpty()) {QProxyStyle::drawPrimitive(element,o,p,w);return;}
        p->save();p->setRenderHint(QPainter::Antialiasing,true);
        QRect bounds=o->rect;
        if(places){
            if(const auto *view=qobject_cast<const QAbstractItemView*>(w)){
                if(const auto *vp=view->viewport())
                    bounds=bounds.intersected(QRect(vp->mapTo(w,QPoint()),vp->size()));
            }
        }
        if(bounds.width()<=2||bounds.height()<=2){p->restore();return;}
        const QRectF rect=QRectF(bounds).adjusted(0.6,0.6,-0.6,-0.6);
        const bool dark=o->palette.color(QPalette::Window).lightnessF()<0.5;
        p->setBrush(ribbon(o->palette,kind));p->setPen(QPen(location?(dark?QColor("#46b6d9"):QColor("#3b88a9")):(dark?QColor("#8c959a"):QColor("#8297a6")),1));
        const qreal radius=location?qMin<qreal>(18,rect.height()/2):14;
        p->drawRoundedRect(rect,radius,radius);p->restore();
    }
};
}
class CapsuleStylePlugin final:public QStylePlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QStyleFactoryInterface" FILE "style.json")
public:
    QStyle *create(const QString &key) override {
        if(key.compare(QStringLiteral("capsuleproxy"),Qt::CaseInsensitive)!=0)return nullptr;
        auto *base=QStyleFactory::create(QStringLiteral("kvantum"));if(!base)return nullptr;
        return new AuroraProxy(base);
    }
};
#include "capsuleproxy.moc"
