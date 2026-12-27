#pragma once
#include <QObject>
#include <QVariantList>
#include <QTimer>
#include <QHash>
class Processes : public QObject {
 Q_OBJECT
 Q_PROPERTY(QVariantList rows READ rows NOTIFY changed)
 Q_PROPERTY(bool ready READ ready NOTIFY changed)
public:
 explicit Processes(QObject *parent=nullptr);
 QVariantList rows() const {return data;}
 bool ready() const {return valid;}
 Q_INVOKABLE void setVisible(bool value);
signals: void changed();
private:
 void sample();
 struct Previous {quint64 ticks,start;};
 QHash<int,Previous> previous;
 quint64 total=0; bool valid=false;
 QVariantList data; QTimer timer;
};
