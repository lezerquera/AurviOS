import QtQuick
import Aurvi.Studio 1.0 as Studio
import "InteractionTokens.js" as T
Item {
    id:resolver
    visible:false
    property string consumer:"mind"
    property bool reportLocal:false
    property bool reportGeneral:false
    readonly property var spec:T.resolve(general.patch,overrideReader.patch,generalMotion.patch,overrideMotion.patch)
    function duration(baseMs){return T.duration(baseMs,spec.speed)}
    Studio.Reader {id:general;scope:"interaction.general";baseline:({style:"aurora"});report:resolver.reportGeneral&&resolver.reportLocal}
    Studio.Reader {id:overrideReader;scope:"interaction."+resolver.consumer;baseline:({style:"inherit"});report:resolver.reportLocal}
    Studio.Reader {id:generalMotion;scope:"motion.interaction.general";baseline:({rimOpacity:1,speed:1});report:resolver.reportGeneral&&resolver.reportLocal}
    Studio.Reader {id:overrideMotion;scope:"motion.interaction."+resolver.consumer;baseline:({rimOpacity:1,speed:1});report:resolver.reportLocal}
}
