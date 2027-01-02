pragma ComponentBehavior: Bound

import Aurvi.Studio 1.0 as Studio
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager
import org.kde.notification

import "code/utils.js" as Utils
import "code/globals.js" as Globals
import "code/enum.js" as Enum
import "code/version.js" as VersionUtil
import "./components/" as Components

PlasmoidItem {
    id: main
    property int panelLayoutCount: panelLayout?.children.length || 0
    property int trayGridViewCount: trayGridView?.count || 0
    property var panelPosition: {
        var location;
        var screen = main.screen;
        switch (Plasmoid.location) {
        case PlasmaCore.Types.TopEdge:
            location = "top";
            break;
        case PlasmaCore.Types.BottomEdge:
            location = "bottom";
            break;
        case PlasmaCore.Types.LeftEdge:
            location = "left";
            break;
        case PlasmaCore.Types.RightEdge:
            location = "right";
            break;
        }
        return {
            screen,
            location
        };
    }
    property bool horizontal: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
    property bool editMode: Plasmoid.containment.corona?.editMode ?? false
    property bool onDesktop: Plasmoid.location === PlasmaCore.Types.Floating
    property bool isWayland: Qt.platform.pluginName.includes("wayland")
    property string iconName: (onDesktop || !runningLatest) ? "error" : "icon"
    property string icon: Qt.resolvedUrl("../icons/" + iconName + ".svg").toString().replace("file://", "")
    property bool hideWidget: Plasmoid.configuration.hideWidget
    property bool fixedSidePaddingEnabled: isEnabled && panelBgItem !== null && panelBgItem.cfg.padding.enabled
    property bool floatingDialogs: main.isEnabled ? cfg.nativePanel.floatingDialogs : false
    property bool floatingDialogsAllowOverride: main.isEnabled ? cfg.nativePanel.floatingDialogsAllowOverride : false
    property bool fillAreaOnDeFloat: main.isEnabled ? cfg.nativePanel.fillAreaOnDeFloat : false
    property bool isEnabled: Plasmoid.configuration.isEnabled
    property bool wasEnabled: true
    property bool nativePanelBackgroundEnabled: (isEnabled ? cfg.nativePanel.background.enabled : true) || doPanelClickFix
    property real nativePanelBackgroundOpacity: isEnabled ? cfg.nativePanel.background.opacity : 1.0
    property bool nativePanelBackgroundShadowEnabled: isEnabled ? cfg.nativePanel.background.shadow : true
    property bool configureFromAllWidgets: Plasmoid.configuration.configureFromAllWidgets
    property var panelWidgets: []
    // keep track of these to allow others to follow their color
    property Components.CustomBackground panelBgItem
    property Components.CustomBackground trayWidgetBgItem
    property Components.RectangularGrid editingGridItem: null
    property Components.ConfiguringIndicator configuringIndicatorItem: null
    property string lastPreset
    property var presetContent: ""
    property bool animatePropertyChanges: Plasmoid.configuration.animatePropertyChanges
    property int animationDuration: Plasmoid.configuration.animationDuration
    property int animationEasingType: Easing.OutCubic
    property bool islandSeparatorPairing: Plasmoid.configuration.islandSeparatorPairing
    property string islandSeparatorWidget: Plasmoid.configuration.islandSeparatorWidget
    property bool blacklistIslandSeparator: Plasmoid.configuration.blacklistIslandSeparator
    property bool islandsEnabled: Plasmoid.configuration.islandsEnabled
    property var panelState: {
        "fullscreenWindow": tasksModel.fullscreenExists,
        "maximized": tasksModel.maximizedExists,
        "touchingWindow": panelElement && panelElement.touchingWindow,
        "activeWindow": tasksModel.activeExists,
        "visibleWindows": tasksModel.visibleExists,
        "floating": panelElement && panelElement.floatingness > 0,
        "activity": activityInfo.currentActivity
    }
    property var widgetsDoingBlur: ({})
    property var trayItemsDoingBlur: ({})

    property var anyWidgetDoingBlur: {
        return Object.values(widgetsDoingBlur).some(state => state);
    }
    property var anyTrayItemDoingBlur: {
        return Object.values(trayItemsDoingBlur).some(state => state);
    }

    // custom background disabled or blacklisted widgets
    property var noBgTracker: new Set()
    // hidden widgets Plasmoid.status === PlasmaCore.Types.HiddenStatus
    property var hiddenTracker: new Set()

    property bool doPanelClickFix: false
    property bool doPanelLengthFix: false

    property var baseCfg: {
        let globalSettings;
        try {
            globalSettings = JSON.parse(Plasmoid.configuration.globalSettings);
        } catch (e) {
            console.error(e, e.stack);
            globalSettings = Globals.defaultConfig;
        }

        Utils.fixGlobalSettingsV3(globalSettings);
        const config = Utils.mergeConfigs(Globals.defaultConfig, globalSettings);
        const configStr = JSON.stringify(config);
        if (Plasmoid.configuration.globalSettings !== configStr) {
            Plasmoid.configuration.globalSettings = configStr;
            Plasmoid.configuration.writeConfig();
        }
        return config;
    }
    // Geometry budget from real logical screen, visible non-spacer preferred widths and native margins.
    readonly property var studioChildren: (panelLayout?.children ?? []).filter(c=>c.applet&&c.visible&&!(Globals.spacerWidgets.includes(c.applet.Plasmoid?.pluginName)))
    readonly property real studioOccupied: studioChildren.reduce((sum,c)=>sum+Math.max(0,c.applet.Layout?.minimumWidth??0,c.applet.aurviQuickNaturalWidth!==undefined?c.applet.aurviQuickNaturalWidth:c.applet.Layout?.preferredWidth>0?c.applet.Layout.preferredWidth:c.width),0)
    readonly property real studioScreenWidth: Plasmoid.containment.screenGeometry.width
    readonly property real studioShellPadding: panelLayoutContainer?.parent?.parent?.parent?.fixedLeftFloatingPadding ?? 0
    readonly property real studioSpaceBudget: Math.max(0,studioScreenWidth-studioOccupied-2*studioShellPadding)
    readonly property int studioGaps: Math.max(1,studioChildren.length-1)
    readonly property int originalSpacing: baseCfg.widgets.normal.spacing
    readonly property int originalMargin: baseCfg.panel.normal.padding.side.left
    readonly property int spacingMax: Math.max(originalSpacing,2*Math.floor(Math.max(0,studioSpaceBudget-(fixedSidePaddingEnabled?2*(panelStudio.patch.margin??originalMargin):0))/(2*studioGaps)))
    readonly property int safeStudioSpacing: Math.min(widgetStudio.patch.spacing??originalSpacing,spacingMax)
    readonly property int marginMax: Math.max(originalMargin,Math.min(99,Math.floor(Math.max(0,studioSpaceBudget-studioGaps*(widgetStudio.patch.spacing??originalSpacing))/2)))
    readonly property int safeStudioMargin: Math.min(panelStudio.patch.margin??originalMargin,marginMax)
    readonly property bool symmetricMargin: fixedSidePaddingEnabled && panelPosition.location==="top" && baseCfg.panel.normal.padding.side.left===baseCfg.panel.normal.padding.side.right
    property int studioNativeOrigin: -1
    readonly property string nativeKey: panelPosition.location+":"+Plasmoid.containment.id
    readonly property bool nativeHeightAvailable: horizontal&&panelView!==null&&Number.isFinite(panelView.thickness)&&studioChildren.length>0
    readonly property int heightMin: Math.max(1,Math.ceil(studioChildren.reduce((n,c)=>Math.max(n,c.applet.Layout?.minimumHeight??0),0)+2*studioShellPadding/2))
    // Fit guard: reserve current normal gaps; allow only growth that fits natural horizontal budget.
    readonly property int heightMax: Math.max(panelView?.thickness??0,studioNativeOrigin>0?studioNativeOrigin:panelView?.thickness??0,Math.floor((studioNativeOrigin>0?studioNativeOrigin:panelView?.thickness??0)+Math.max(0,studioSpaceBudget-studioGaps*(widgetStudio.patch.spacing??originalSpacing)-(symmetricMargin?2*(panelStudio.patch.margin??originalMargin):0))/(2*Math.max(1,studioChildren.length))))
    property bool studioNativeConflict: false
    function applyStudioHeight() {
        if(!nativeHeightAvailable)return
        const now=Math.round(panelView.thickness)
        studioNativeOrigin=panelStudio.nativeBase(nativeKey,now)
        if(panelStudio.nativeConflict(nativeKey,now)) {
            studioNativeConflict=true
            return
        }
        studioNativeConflict=false
        const has=panelStudio.patch.height!==undefined
        if(!has&&!panelStudio.hasNative(nativeKey)){studioNativeOrigin=now;return}
        const target=has ? Math.round(panelStudio.patch.height) : studioNativeOrigin
        if(has&&(!Number.isFinite(target)||target<Math.min(studioNativeOrigin,heightMin)||target>heightMax))return
        if(!panelStudio.prepareNative(nativeKey,now,target)) {
            studioNativeConflict=panelStudio.nativeConflict(nativeKey,Math.round(panelView.thickness))
            return
        }
        if(Math.round(panelView.thickness)!==now){studioNativeConflict=true;return}
        if(now!==target)panelView.thickness=target
        if(Math.round(panelView.thickness)===target){
            if(!panelStudio.completeNative(nativeKey,target))return
            if(!has&&!panelStudio.committedHeight())panelStudio.releaseNativeIf(nativeKey,target)
        }
    }
    Connections { target:main.panelView;ignoreUnknownSignals:true
        function onThicknessChanged(){Qt.callLater(main.applyStudioHeight)}
    }

    property bool studioBlurDisabled: false
    function applyStudioBlur(){
        if(!panelView||!panelElement)return;
        // Empty QRegion in KWindowEffects means the whole window, NOT disabled.
        // Only disable this panel window when no other surface requires blur.
        const onlyModulesOff=widgetStudio.patch.blur===false
            && !main.anyTrayItemDoingBlur && !(main.panelBgItem?.cfgEnabled && main.panelBgItem?.blurBehind);
        if(onlyModulesOff){
            if(widgetStudio.localBlur(panelView,false,undefined))studioBlurDisabled=true;
        } else if(studioBlurDisabled){
            // Re-enabling the regions via the original binding lets PanelView transform the mask to its actual window coordinates.
            studioBlurDisabled=false;
        }
    }
    onBlurMaskChanged:Qt.callLater(applyStudioBlur)
    Connections {target:main.panelElement;ignoreUnknownSignals:true;function onPanelMaskChanged(){Qt.callLater(main.applyStudioBlur)}}
    function panelLimits(k){
        const o={};
        if(k==="widgets"){
            o.radiusPct={min:0,max:100};o.spacing={min:0,max:spacingMax};
            const maxChildH=studioChildren.reduce((n,c)=>Math.max(n,c.height),0);
            // The existing shadow renderer supports 99, but the panel window clips beyond its vertical clearance.
            o.shadowSize={min:0,max:Math.min(99,Math.max(baseCfg.widgets.normal.shadow.background.size,Math.floor(Math.max(0,panelHeight-maxChildH)/2)))};
            o.shadowAlpha={min:0,max:1};
            o.speed={min:0.25,max:2};o.auroraIntensity={min:0,max:1};
        }
        if(k==="panel"){
            if(symmetricMargin)o.margin={min:0,max:marginMax};
            if(nativeHeightAvailable&&studioNativeOrigin>0)o.height={min:Math.min(studioNativeOrigin,heightMin),max:heightMax};
        }
        return o;
    }
    function panelBase(k) {
        const n=baseCfg[k].normal;
        if (k==="panel" && baseCfg.nativePanel.background.enabled) {
            const result={};
            // A deliberately hidden native backing is not a capsule surface. Do
            // not advertise opacity for it: raising it exposes the theme's strip.
            if(Number.isFinite(baseCfg.nativePanel.background.opacity) && baseCfg.nativePanel.background.opacity>0)
                result.fill=baseCfg.nativePanel.background.opacity;
            if(symmetricMargin)result.margin=originalMargin;
            if(nativeHeightAvailable&&studioNativeOrigin>0)result.height=studioNativeOrigin;
            return result;
        }
        if (!n.enabled) return ({});
        let b={};
        if(n.border.enabled || n.borderSecondary.enabled) {
            b.border=n.border.enabled; b.width=n.border.width; b.strength=n.border.color.alpha;
            b.edge=n.border.color.sourceType===0?n.border.color.custom:"Original";
        }
        if(n.backgroundColor.enabled){
            b.tint=k==="widgets"?"Original":n.backgroundColor.sourceType===0?n.backgroundColor.custom:"Original";
            b.fill=k==="widgets"?"Mixto":n.backgroundColor.alpha;
        }
        if(k==="widgets"){
            b.radiusPct="Mixto";b.spacing=originalSpacing;
            if(main.panelColorizer!==null&&main.blurMask!==null)b.blur=n.blurBehind;
            b.shadow=n.shadow.background.enabled;b.shadowSize=n.shadow.background.size;
            b.shadowAlpha=n.shadow.background.color.alpha;
            b.shadowColor=n.shadow.background.color.sourceType===0?n.shadow.background.color.custom:"Original";
            b.speed=1;b.auroraIntensity=1;b.pause=false;
        }
        return b;
    }
    Studio.Reader { id: widgetStudio; scope:main.panelPosition.location+".widgets"; baseline:main.panelBase("widgets"); limits:main.panelLimits("widgets"); measured:({spacing:main.panelLayout?.columnSpacing??-1,spacingTarget:main.effectiveColumnSpacing,spacingRequested:widgetStudio.patch.spacing??main.originalSpacing,quickBudget:main.topAdaptivePlan?.quickWidth??-1,quickNatural:main.topAdaptivePlan?.natural??-1,quickFeasible:main.topAdaptivePlan?.feasible??true,bottomFeasible:main.bottomAdaptivePlan?.feasible??true,bottomCompact:!!(main.bottomAdaptivePlan?.compactV||main.bottomAdaptivePlan?.compactH),bottomOverflow:!!main.bottomAdaptivePlan?.overflow,bottomUltra:!!main.bottomAdaptivePlan?.ultraH}); report:Object.keys(baseline).length>0; onPatchChanged:Qt.callLater(main.applyStudioBlur); onStateReceived:Qt.callLater(main.applyStudioBlur) }
    Studio.Reader { id: trayStudio; scope:main.panelPosition.location+".trayWidgets"; baseline:main.panelBase("trayWidgets"); report:Object.keys(baseline).length>0 }
    Studio.Reader { id: panelStudio; scope:main.panelPosition.location+".panel"; baseline:main.panelBase("panel"); limits:main.panelLimits("panel"); measured:({height:main.panelView?.thickness??-1,margin:main.panelLayoutContainer?.anchors.leftMargin??-1,heightRequested:panelStudio.patch.height??-1,marginRequested:panelStudio.patch.margin??-1,nativeConflict:main.studioNativeConflict,nativeKey:main.nativeKey}); report:Object.keys(baseline).length>0; onStateReceived:Qt.callLater(main.applyStudioHeight); onPatchChanged:Qt.callLater(main.applyStudioHeight) }
    function overlaySurface(n,p) {
        const has=k=>p[k]!==undefined;
        if(has("border")){n.border.enabled=p.border;n.borderSecondary.enabled=p.border&&n.borderSecondary.enabled}
        const ratio=n.border.color.alpha>0 ? n.borderSecondary.color.alpha/n.border.color.alpha : 0.45;
        for(let b of [n.border,n.borderSecondary]){
            if(has("width")) b.width=p.width;
            if(has("strength")) b.color.alpha=p.strength*(b===n.borderSecondary?ratio:1);
            if(has("edge")){b.color.sourceType=0;b.color.custom=p.edge;b.color.animation.enabled=false}
        }
        // An explicit width describes one decorative contour. Do not add the
        // secondary/duplicate stroke on top, or switch rendering at width=1.
        // Preserve the original/default decoration exactly when no width is set.
        if(has("width") && Number.isFinite(p.width) && p.width>0 && p.width<=2) {
            n.border.studioPrecisionWidth=true;
            n.border.customSides=false;
            n.borderSecondary.enabled=false;
        }
        if(has("fill"))n.backgroundColor.alpha=p.fill;
        if(has("tint")){n.backgroundColor.sourceType=0;n.backgroundColor.custom=p.tint;n.backgroundColor.animation.enabled=false}
        if(has("blur"))n.blurBehind=p.blur;
        if(has("shadow"))n.shadow.background.enabled=p.shadow;
        if(has("shadowSize"))n.shadow.background.size=p.shadowSize;
        if(has("shadowAlpha"))n.shadow.background.color.alpha=p.shadowAlpha;
        if(has("shadowColor")){n.shadow.background.color.sourceType=0;n.shadow.background.color.custom=p.shadowColor;n.shadow.background.color.animation.enabled=false;}
    }
    readonly property var studioWidgetsPatch: widgetStudio.patch
    readonly property var studioTrayPatch: trayStudio.patch
    function studioEffective(n,p) {
        if(!n || !p || !Object.keys(p).length || !n.enabled) return n;
        const result=JSON.parse(JSON.stringify(n));
        overlaySurface(result,p);
        return result;
    }
    property var cfg: {
        const c=JSON.parse(JSON.stringify(baseCfg));
        if(c.nativePanel.background.enabled) {
            // Ignore legacy profile values for concealed/unsupported native backing.
            if(baseCfg.nativePanel.background.opacity>0 && panelStudio.patch.fill!==undefined)
                c.nativePanel.background.opacity=panelStudio.patch.fill;
        } else overlaySurface(c.panel.normal,panelStudio.patch);
        return c;
    }
    property var presetAutoloading: {
        try {
            return JSON.parse(Plasmoid.configuration.presetAutoloading);
        } catch (e) {
            console.error(e, e.stack);
            return {};
        }
    }
    property var configurationOverrides: {
        let globalOverrides = {};
        try {
            globalOverrides = JSON.parse(Plasmoid.configuration.configurationOverrides);
        } catch (e) {
            console.error(e, e.stack);
        }
        if (!("overrides" in globalOverrides)) {
            globalOverrides.overrides = {};
        }
        Utils.fixConfigurationOverridesV3(globalOverrides.overrides);
        globalOverrides = Utils.mergeConfigs(Globals.defaultConfig.configurationOverrides, globalOverrides);
        const configStr = JSON.stringify(globalOverrides);
        if (Plasmoid.configuration.configurationOverrides !== configStr) {
            Plasmoid.configuration.configurationOverrides = configStr;
            Plasmoid.configuration.writeConfig();
        }
        return globalOverrides;
    }
    property var forceForegroundColor: {
        try {
            return JSON.parse(Plasmoid.configuration.forceForegroundColor);
        } catch (e) {
            console.error(e, e.stack);
            return {};
        }
    }
    property var panelSettings: cfg.panel
    property var widgetSettings: cfg.widgets
    property var trayWidgetSettings: cfg.trayWidgets
    property var stockPanelSettings: cfg.stockPanelSettings
    property var widgetsSpacing: {
        if(widgetStudio.patch.spacing!==undefined) return islandWidgetTypes.length?Utils.makeEven(safeStudioSpacing):safeStudioSpacing;
        if (islandWidgetTypes.length) {
            return Utils.makeEven(widgetSettings?.normal?.spacing ?? 4);
        } else {
            return widgetSettings?.normal?.spacing ?? 4;
        }
    }

    // CenteredPanel's native plan uses preferred widths and its two adjacent spacers.
    // Compute Quick's budget before that plan, without feeding back its assigned width.
    readonly property var topQuickApplet: studioChildren.find(c=>c.applet?.aurviQuickNaturalWidth!==undefined)?.applet??null
    readonly property var topAdaptivePlan: {
        if(!main.isEnabled||main.editMode||!main.horizontal||panelPosition.location!=="top"||
           (Plasmoid.containment.Plasmoid?.pluginName??Plasmoid.containment.pluginName)!=="org.capsule.centeredpanel"||!topQuickApplet)return null;
        const items=panelLayout?.children.filter(c=>c.applet&&c.visible)??[];
        const id=c=>c.applet.Plasmoid?.pluginName;
        const middle=items.findIndex(c=>id(c)==="com.leza.capsuleisland");
        if(middle<1||middle+1>=items.length||id(items[middle-1])!=="org.kde.plasma.panelspacer"||id(items[middle+1])!=="org.kde.plasma.panelspacer")return null;
        let left=0,right=0,island=0;
        for(let i=0;i<items.length;i++){
            if(i===middle-1||i===middle+1)continue;
            const a=items[i].applet;
            const h=a.Layout;
            if(a===topQuickApplet){if(i<middle)return null;continue}
            if(!h||!Number.isFinite(h.minimumWidth)||items[i].isPlaceholder)return null;
            const w=Math.ceil(h.preferredWidth>0?h.preferredWidth:Math.max(h.minimumWidth,items[i].availHeight??0));
            if(!Number.isFinite(w)||w<=0)return null;
            if(i===middle)island=w;else if(i<middle)left+=w;else right+=w;
        }
        const margin=fixedSidePaddingEnabled?safeStudioMargin:0;
        const half=(studioScreenWidth-2*studioShellPadding-2*margin)/2;
        if(!Number.isFinite(half)||half<=0)return null;
        const natural=topQuickApplet.aurviQuickNaturalWidth,min=topQuickApplet.aurviQuickMinimumWidth;
        const nl=middle,nr=items.length-middle-1;
        const roomLeft=half-island/2-left-2;
        const roomRight=half-island/2-right-2;
        const desired=Math.max(0,Math.floor(main.widgetsSpacing));
        const fullGap=Math.floor(Math.min(roomLeft/nl,(roomRight-natural)/nr));
        const minGap=Math.floor(Math.min(roomLeft/nl,(roomRight-min)/nr));
        // Consume the flexible spacer first, then reduce discretionary inter-module
        // spacing if that retains every action; otherwise reserve a full-size overflow.
        const gap=Math.max(0,Math.min(desired,fullGap>=0?fullGap:minGap));
        const cap=Math.max(min,Math.min(natural,Math.floor(roomRight-gap*nr)));
        return {quickWidth:cap,natural:natural,min:min,spacing:gap,requested:desired,
                feasible:roomLeft>=0&&roomRight>=min,roomLeft:roomLeft,roomRight:roomRight,island:island};
    }
    Binding {
        target: main.topQuickApplet
        property: "aurviQuickBudget"
        when: main.topQuickApplet!==null
        value: main.topAdaptivePlan?.quickWidth??-1
        restoreMode: Binding.RestoreBindingOrValue
    }
    readonly property var bottomTaskApplet: studioChildren.find(c=>c.applet.Plasmoid?.pluginName==="org.kde.plasma.icontasks")?.applet??null
    readonly property var bottomVisualizer: studioChildren.find(c=>c.applet.Plasmoid?.pluginName==="org.capsule.audio.visualizer")?.applet??null
    readonly property var bottomHub: studioChildren.find(c=>c.applet.Plasmoid?.pluginName==="com.leza.capsulehub.next")?.applet??null
    // Source of truth: model count, logical panel height and natural widths.
    // Do not feed the task manager's assigned width/height back to the plan.
    function computeBottomPlan(availableScreen) {
        if(!main.isEnabled||main.editMode||!main.horizontal||panelPosition.location!=="bottom"||
           (Plasmoid.containment.Plasmoid?.pluginName??Plasmoid.containment.pluginName)!=="org.capsule.orbeelasticpanel"||
           !bottomTaskApplet||!bottomVisualizer||!bottomHub||bottomVisualizer.aurviBottomCompact===undefined||bottomHub.aurviBottomUltra===undefined)return null;
        const items=studioChildren, names=items.map(c=>c.applet.Plasmoid?.pluginName);
        if(names.join(",")!=="org.capsule.audio.visualizer,org.kde.plasma.icontasks,com.leza.capsulepager,com.leza.capsuleorbecreciente,com.leza.capsulehub.next,com.leza.capsuleai")return null;
        if(bottomTaskApplet.Plasmoid?.configuration?.maxStripes!==1||bottomVisualizer.Plasmoid?.configuration?.expanding||bottomVisualizer.Plasmoid?.configuration?.circleMode)return null;
        const pref=i=>items[i].applet.Layout?.preferredWidth;
        const count=bottomTaskApplet.tasksModel?.count;
        const pager=pref(2),centre=pref(3),mind=pref(5),screen=studioScreenWidth;
        const length=bottomVisualizer.Plasmoid?.configuration?.length;
        const tile=Math.max(40,Number(main.panelView?.thickness??59)-8);
        const t=Math.max(1,count*tile),min=Math.max(1,count*40);
        if(!Number.isFinite(count)||[t,pager,centre,mind,length,screen].some(x=>!Number.isFinite(x)||x<=0))return null;
        const fullVis=Math.max(1,Math.round(length*(0.52+0.48*Math.max(0,Math.min(1,(screen-1280)/360)))))+24;
        const compactVis=Math.min(46,fullVis-24)+24;
        const fullHub=Math.round(382+226*Math.max(0,Math.min(1,(screen-1280)/470)));
        const margin=panelSettings?.normal?.margin;
        const a=margin?.enabled?margin.side?.left:0,b=margin?.enabled?margin.side?.right:0;
        if(!Number.isFinite(a)||!Number.isFinite(b))return null;
        const extent=(availableScreen-2*studioShellPadding-centre-1)/2;
        const requested=Math.max(0,main.widgetsSpacing);
        const overflowWidth=52;
        let best=null;
        // First preserve a native row at >=40px/task; only then use the real-model overflow.
        // Choose at least four px spacing where possible before saving optional detail.
        for(const overflow of [false,true]) {
            for(const cv of [false,true]) for(const hubMode of [0,1,2]) {
                if(screen<=1100&&!cv||screen<=1100&&hubMode===0)continue;
                const v=cv?compactVis:fullVis, h=hubMode===0?fullHub:hubMode===1?248:96;
                const mint=overflow?overflowWidth:min;
                const maxGap=Math.floor(Math.min(requested,(extent-a-v-pager-mint)/4,(extent-b-h-mind)/3));
                if(maxGap<0)continue;
                const available=Math.floor(extent-a-v-pager-4*maxGap);
                const tw=overflow?overflowWidth:Math.min(t,available);
                if(tw<mint)continue;
                const c={compactV:cv,compactH:hubMode>0,ultraH:hubMode===2,overflow:overflow,taskCap:overflow?overflowWidth:tw<t?tw:-1,taskNatural:t,minimumTask:min,taskCount:count,feasible:true,extent:extent,available:available,spacing:maxGap,length:Math.ceil(2*Math.max(v+tw+pager+a+4*maxGap,h+mind+b+3*maxGap)+centre)};
                const score=[Math.min(4,maxGap),-hubMode,cv?-1:0,Math.min(t,tw),maxGap];
                function better(x,y){for(let i=0;i<x.length;i++){if(x[i]!==y[i])return x[i]>y[i]}return false}
                if(!best||better(score,best.score))best={c,score};
            }
            if(best)return best.c;
        }
        return {compactV:true,compactH:true,ultraH:true,overflow:true,taskCap:52,taskNatural:t,minimumTask:min,taskCount:count,feasible:false,extent:extent,available:0,spacing:0,length:0};
    }
    // Two-phase size negotiation: request the independently computed native dock
    // length, but only expand real content when the shell has actually supplied it.
    // Both are logical pixels; the native root length excludes shell padding.
    readonly property var bottomRequestedPlan: computeBottomPlan(studioScreenWidth)
    readonly property var bottomAdaptivePlan: computeBottomPlan(Math.min(studioScreenWidth,main.panelWidth>0?main.panelWidth:studioScreenWidth))
    Binding {
        target:main.panelLayoutContainer?.parent??null
        property:"Layout.preferredWidth"
        when:!!main.bottomRequestedPlan?.feasible&&main.panelLayoutContainer?.parent!==null
        value:main.bottomRequestedPlan?.length??0
        restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target: main.bottomVisualizer; property:"aurviBottomCompact"
        when: main.bottomVisualizer!==null&&main.bottomVisualizer.aurviBottomCompact!==undefined
        value: main.bottomAdaptivePlan?.compactV??false; restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target: main.bottomHub; property:"aurviBottomCompact"
        when: main.bottomHub!==null&&main.bottomHub.aurviBottomCompact!==undefined
        value: main.bottomAdaptivePlan?.compactH??false; restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target: main.bottomHub; property:"aurviBottomUltra"
        when: main.bottomHub!==null&&main.bottomHub.aurviBottomUltra!==undefined
        value: main.bottomAdaptivePlan?.ultraH??false; restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target:main.bottomTaskApplet;property:"Layout.maximumWidth"
        when:main.bottomTaskApplet!==null&&(main.bottomAdaptivePlan?.taskCap??-1)>0
        value:main.bottomAdaptivePlan?.taskCap??0;restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target:main.bottomTaskApplet;property:"Layout.minimumWidth"
        when:main.bottomTaskApplet!==null&&!!main.bottomAdaptivePlan?.overflow
        value:52;restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target:main.bottomTaskApplet;property:"opacity"
        when:main.bottomTaskApplet!==null&&!!main.bottomAdaptivePlan?.overflow
        value:0;restoreMode:Binding.RestoreBindingOrValue
    }
    Binding {
        target:main.bottomTaskApplet;property:"enabled"
        when:main.bottomTaskApplet!==null&&!!main.bottomAdaptivePlan?.overflow
        value:false;restoreMode:Binding.RestoreBindingOrValue
    }
    Components.TaskOverflow {
        parent:main.bottomTaskApplet?.parent??main
        nativeApplet:main.bottomTaskApplet
        engaged:!!main.bottomAdaptivePlan?.overflow
    }
    // On cold start/window changes the native shell can retain an older length.
    // Observe measured right edge and plan, not only changes of task count.
    readonly property string bottomPlanKey:bottomAdaptivePlan?JSON.stringify(bottomAdaptivePlan):""
    readonly property bool bottomExtentViolation: {
        if(!bottomAdaptivePlan?.feasible||!main.panelLayout||main.editMode)return false;
        const list=main.panelLayout.children.filter(c=>c.applet&&c.visible);
        const edge=list.reduce((m,c)=>Math.max(m,c.x+c.width),0);
        const pos=main.panelLayout.mapToItem(main.panelElement,0,0);return edge>main.panelLayout.width+1||pos.x+edge>main.panelWidth+1;
    }
    property int bottomReflowAttempts:0
    onBottomPlanKeyChanged:{bottomReflowAttempts=0;bottomReflow.restart()}
    onBottomExtentViolationChanged:{if(bottomExtentViolation){bottomReflowAttempts=0;bottomReflow.restart()}}
    Timer {
        id:bottomReflow;interval:80;repeat:false
        onTriggered:{
            if(!main.bottomExtentViolation||main.doPanelLengthFix||main.bottomReflowAttempts>=3)return;
            main.bottomReflowAttempts++;
            main.doPanelLengthFix=true;
            Utils.delay(60,()=>{main.doPanelLengthFix=false;main.reconfigure();if(main.bottomExtentViolation)bottomReflow.restart()},main);
        }
    }
    readonly property real effectiveColumnSpacing: topAdaptivePlan ? topAdaptivePlan.spacing : bottomAdaptivePlan ? bottomAdaptivePlan.spacing : orbeColumnSpacing
    property var islandWidgetTypes: []
    // The native Orbe layout already centers against the output. Adapt only
    // the existing gap if the natural widths need a smaller symmetric budget.
    readonly property real orbeColumnSpacing: {
        const normal = main.widgetsSpacing;
        if (!main.isEnabled || main.editMode || !main.horizontal
                || Plasmoid.location !== PlasmaCore.Types.BottomEdge
                || (Plasmoid.containment.Plasmoid?.pluginName ?? Plasmoid.containment.pluginName) !== "org.capsule.orbeelasticpanel"
                || !Number.isFinite(normal) || normal < 4)
            return normal;
        const shell = main.panelLayoutContainer?.parent?.parent?.parent;
        const pad = shell?.fixedLeftFloatingPadding;
        const screenWidth = Plasmoid.containment.screenGeometry.width;
        if (!Number.isFinite(pad) || pad < 0 || pad !== shell.fixedRightFloatingPadding
                || !Number.isFinite(screenWidth) || screenWidth <= 0)
            return normal;
        const margin = main.panelSettings?.normal?.margin;
        const leftMargin = margin?.enabled ? margin.side?.left : 0;
        const rightMargin = margin?.enabled ? margin.side?.right : 0;
        if (![leftMargin, rightMargin].every(value => Number.isFinite(value) && value >= 0))
            return normal;
        const items = main.panelLayout?.children.filter(child => child.applet && child.visible) ?? [];
        const safe = ["org.kde.plasma.icontasks", "org.capsule.audio.visualizer",
            "com.leza.capsulepager", "com.leza.capsulehub.next",
            "com.leza.capsuleorbecreciente", "com.leza.capsuleai"];
        let centre = -1, left = 0, right = 0, nLeft = 0, nRight = 0;
        for (const child of items) {
            const applet = child.applet, plugin = applet.Plasmoid?.pluginName;
            if (!safe.includes(plugin) || applet.isPlaceholder)
                return normal;
            const hints = applet.Layout;
            if (!hints || !Number.isFinite(hints.minimumWidth) || hints.minimumWidth < 0
                    || !Number.isFinite(hints.preferredWidth) || hints.preferredWidth <= 0
                    || !(hints.maximumWidth >= hints.minimumWidth))
                return normal;
            const w = Math.max(hints.minimumWidth, Math.min(hints.preferredWidth, hints.maximumWidth));
            if (plugin === "com.leza.capsuleorbecreciente") {
                if (centre >= 0) return normal;
                centre = w;
            } else if (centre < 0) {
                left += w;
                ++nLeft;
            } else {
                right += w;
                ++nRight;
            }
        }
        if (centre <= 0 || nLeft === 0 || nRight === 0)
            return normal;
        const extent = (screenWidth - 2 * pad - centre - 1) / 2;
        const gap = Math.floor(Math.min(normal,
            (extent - leftMargin - left) / (nLeft + 1),
            (extent - rightMargin - right) / (nRight + 1)));
        return gap >= 0 ? gap : normal;
    }

    property var widgetTypes: []
    property var forceRecolorList: Utils.clearOldWidgetConfig(forceForegroundColor?.widgets ?? [])
    property int forceRecolorInterval: forceForegroundColor?.reloadInterval ?? 0
    property int forceRecolorCount: forceRecolorList.length
    property bool requiresRefresh: forceRecolorList.some(w => w.reload)
    property var panelColorizer: null
    property var blurMask: panelColorizer?.mask ?? null
    property var floatingness: panelElement?.floatingness ?? 0
    property bool panelIsFloating: (panelElement?.floating ?? false) && (floatingness !== 0)
    property var panelWidth: panelElement?.width ?? 0
    property var panelHeight: panelElement?.height ?? 0
    property bool debug: Plasmoid.configuration.enableDebug
    property var plasmaVersion: new VersionUtil.Version("999.999.999") // to assume latest
    property var editModeGridCfg: JSON.parse(Plasmoid.configuration.editModeGridSettings)
    property bool showEditingGrid: (editModeGridCfg?.enabled ?? false) && Plasmoid.userConfiguring
    property bool logSystemTrayIconChanges: Plasmoid.configuration.logSystemTrayIconChanges
    property bool systemTrayIconsReplacementEnabled: Plasmoid.configuration.systemTrayIconsReplacementEnabled
    property var systemTrayIconUserReplacements: {
        let replacements = [];
        try {
            replacements = JSON.parse(Plasmoid.configuration.systemTrayIconUserReplacements);
        } catch (e) {
            console.error(e.message, "\n", e.stack);
        }
        return replacements;
    }
    // Used by Utils.pointToPixel()
    // https://invent.kde.org/plasma/plasma-workspace/-/blob/d5ca4251661b5adfdb9b87a4c932ed6971376cbe/applets/digital-clock/DigitalClock.qml#L133
    property real pixelsPerInch: Screen.pixelDensity * 25.4
    signal recolorCountChanged
    signal refreshNeeded
    signal updateIslands
    signal updateMasks

    property Timer updateIslandsTimer: Timer {
        interval: 50
        onTriggered: {
            const o = Utils.updateIslandWidgetTypes(main.panelLayout, main.noBgTracker, main.hiddenTracker, main.islandSeparatorWidget, main.islandsEnabled, main.islandSeparatorPairing);
            main.islandWidgetTypes = o.islandTypes;
            main.widgetTypes = o.widgetTypes;
        }
    }

    Connections {
        target: main
        function onUpdateIslands() {
            main.updateIslandsTimer.restart();
        }
    }

    onIslandSeparatorPairingChanged: updateIslands()
    onIslandSeparatorWidgetChanged: updateIslands()
    onIslandsEnabledChanged: updateIslands()

    property var switchPresets: JSON.parse(Plasmoid.configuration.switchPresets)
    property var panelView: null
    onPanelViewChanged: { Qt.callLater(main.applyStudioHeight);Qt.callLater(main.applyStudioBlur) }
    onNativeHeightAvailableChanged: Qt.callLater(main.applyStudioHeight)

    property var cfg_hiddenWidgets: Plasmoid.configuration.hiddenWidgets
    property var hiddenWidgets: {
        try {
            return JSON.parse(cfg_hiddenWidgets);
        } catch (e) {
            console.error(e, e.stack);
            return {
                widgets: []
            };
        }
    }

    // Native Capsule policy. Legacy Colorizer blacklist is not consulted.
    // Existing exceptions are migrated once into these two independent lists.
    property var capsuleVisualExclusions: {
        try { return JSON.parse(Plasmoid.configuration.capsuleVisualExclusions).widgets; }
        catch (e) { return []; }
    }
    property var capsuleBorderExclusions: {
        try { return JSON.parse(Plasmoid.configuration.capsuleBorderExclusions).widgets; }
        catch (e) { return []; }
    }

    function applyStockPanelSettings() {
        let script = Utils.setPanelModeScript(Plasmoid.containment.id, stockPanelSettings);
        dbusEvaluateScript.arguments = [script.toString().replace(/\n/g, ' ').trim()];
        dbusEvaluateScript.call(() => {
            Utils.delay(250, () => {
                reconfigure();
            }, main);
        });
        updatePanelVisibility();
    }

    function updatePanelVisibility() {
        if (!panelView)
            return;
        if (editMode || !isEnabled) {
            panelView.visible = true;
            return;
        }
        if (stockPanelSettings.visible.enabled) {
            panelView.visible = stockPanelSettings.visible.value;
            return;
        }
        if (cfg.nativePanel.hideWhenNoWidgetsAreVisible ?? false) {
            panelView.visible = widgetTypes.some(w => !w.hidden);
            return;
        }
        panelView.visible = true;
    }

    readonly property var stockPanelSettingsDeps: ({
            stockPanelSettings,
            isEnabled,
            editMode,
            hideWhenNoWidgetsAreVisible: main.cfg.nativePanel.hideWhenNoWidgetsAreVisible ?? false,
            hasVisibleWidgets: widgetTypes.some(w => !w.hidden)
        })

    onStockPanelSettingsDepsChanged: Qt.callLater(applyStockPanelSettings)
    onIsEnabledChanged: Qt.callLater(applyStockPanelSettings)

    onForceRecolorCountChanged: {
        // console.error("onForceRecolorCountChanged ->", forceRecolorCount)
        recolorCountChanged();
    }

    // HACK: temporary enable panel mask on geometry change
    // to fix broken clickable area
    // https://github.com/luisbocanegra/plasma-panel-colorizer/issues/100
    // maybe also related to https://bugs.kde.org/show_bug.cgi?id=489086

    function runPanelClickFix() {
        doPanelClickFix = true;
        doPanelClickFix = false;
    }

    onPanelWidthChanged: {
        Qt.callLater(main.applyStudioBlur)
        runPanelClickFix();
        updateMasks();
    }

    onPanelHeightChanged: {
        Qt.callLater(main.applyStudioBlur)
        runPanelClickFix();
        updateMasks();
    }

    onFloatingnessChanged: {
        updateMasks();
        // fixes the mask getting stuck a couple of pixels off for some reason
        if ((main.floatingness === 1 || main.floatingness === 0) && !editMode) {
            Utils.delay(10, () => {
                updateMasks();
            // TODO this forces hidden panels to be always visible and is unclear
            // if it actually helps
            // activatePlasmoidCycle();
            }, main);
        }
    }

    property Component repaintDebugComponent: Components.RepaintDebug {}

    property Component colorEffectComponent: Components.ColorEffect {}

    property Component backgroundComponent: Components.CustomBackground {
        main: main
    }

    // Search the actual gridLayout of the panel
    property Item panelLayout: {
        let candidate = main.parent;
        while (candidate) {
            if (candidate instanceof GridLayout) {
                return candidate;
            }
            candidate = candidate.parent;
        }
        return null;
    }

    // Use KDE's existing compact menu on a narrow top panel. Bind only the
    // transient representation; leave the user's compactView preference alone.
    readonly property var compactMenuApplet: {
        const screenWidth = Plasmoid.containment.screenGeometry.width;
        if (!main.isEnabled || main.editMode || !(screenWidth > 0 && screenWidth < 1540)
                || Plasmoid.location !== PlasmaCore.Types.TopEdge)
            return null;
        return main.panelLayout?.children.find(c => c.applet?.Plasmoid?.pluginName === "org.kde.plasma.appmenu")?.applet ?? null;
    }
    Binding {
        target: main.compactMenuApplet
        property: "preferredRepresentation"
        value: main.compactMenuApplet?.compactRepresentation
        when: main.compactMenuApplet !== null
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: main.compactMenuApplet?.Plasmoid ?? null
        property: "view"
        value: true
        when: main.compactMenuApplet !== null
        restoreMode: Binding.RestoreBindingOrValue
    }

    property Item panelLayoutContainer: {
        if (!panelLayout)
            return null;
        return panelLayout.parent;
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.leftMargin"
        value: main.symmetricMargin && panelStudio.patch.margin!==undefined ? main.safeStudioMargin : main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.left : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.rightMargin"
        value: main.symmetricMargin && panelStudio.patch.margin!==undefined ? main.safeStudioMargin : main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.right : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.topMargin"
        value: main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.top : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelLayoutContainer
        property: "anchors.bottomMargin"
        value: main.fixedSidePaddingEnabled ? main.panelBgItem.cfg.padding.side.bottom : 0
        when: main.fixedSidePaddingEnabled
        delayed: true
    }

    Binding {
        target: main.panelElement
        property: "panelMask"
        value: main.blurMask
        when: (main.panelColorizer !== null && main.blurMask && main.panelColorizer?.hasRegions && (main.panelBgItem.cfg.blurBehind || main.anyWidgetDoingBlur || main.anyTrayItemDoingBlur))
    }

    Binding {
        target: main.panelElement
        property: "topShadowMargin"
        value: main.panelView !== null ? -main.panelView.height - 8 : 0
        when: (!main.nativePanelBackgroundShadowEnabled && main.panelView !== null)
    }

    Binding {
        target: main.panelElement
        property: "bottomShadowMargin"
        value: main.panelView !== null ? -main.panelView.height - 8 : 0
        when: (!main.nativePanelBackgroundShadowEnabled && main.panelView !== null)
    }

    // The panel doesn't like having its spacings set to 0
    // while adding/dragging widgets in edit mode, so temporary restore them
    Binding {
        target: main.panelLayout
        property: "columnSpacing"
        value: main.effectiveColumnSpacing
        when: !main.editMode
    }

    Binding {
        target: main.panelLayout
        property: "rowSpacing"
        value: main.widgetsSpacing
        when: !main.editMode
    }

    property QtObject panelBg: {
        if (!panelLayoutContainer)
            return null;
        return panelLayoutContainer.parent;
    }

    property GridView trayGridView: {
        if (!panelLayout?.children)
            return null;
        for (let i in panelLayout.children) {
            const child = panelLayout.children[i];
            // name may not be available while gragging into the panel and
            // other situations
            if (!child.applet?.plasmoid?.pluginName)
                continue;
            const name = child.applet.Plasmoid.pluginName;
            if (name === "org.kde.plasma.systemtray") {
                return Utils.findTrayGridView(child);
            }
        }
        return null;
    }

    property QtObject trayExpandArrow: {
        if (trayGridView?.parent) {
            return Utils.findTrayExpandArrow(trayGridView.parent);
        }
        return null;
    }

    Binding {
        target: main.trayExpandArrow
        property: "iconSize"
        value: (main.horizontal ? main.trayGridView?.cellWidth : main.trayGridView?.cellHeight) ?? 0
        when: main.trayGridView !== null && (main.trayWidgetSettings.wideTrayArrow ?? false)
        delayed: true
    }

    // Search for the element containing the panel background
    property var panelElement: {
        let candidate = main.parent;
        while (candidate) {
            if (candidate.hasOwnProperty("floating")) {
                return candidate;
            }
            candidate = candidate.parent;
        }
        return null;
    }

    property var containmentItem: Plasmoid.containment

    onPanelElementChanged: {
        Utils.panelOpacity(panelElement, isEnabled, nativePanelBackgroundOpacity);
    }

    property Component gridComponent: Components.RectangularGrid {
        id: gridComponent
        property var gridConfig: main.editModeGridCfg
        backgroundColor: gridConfig.background.color
        backgroundOpacity: gridConfig.background.alpha

        minorLineColor: gridConfig.minorLine.color
        minorLineOpacity: gridConfig.minorLine.alpha

        majorLineColor: gridConfig.majorLine.color
        majorLineOpacity: gridConfig.majorLine.alpha

        spacing: gridConfig.spacing
        majorLineEvery: gridConfig.majorLineEvery
    }

    property Component configuringIndicatorComponent: Components.ConfiguringIndicator {}

    onNativePanelBackgroundOpacityChanged: {
        Utils.panelOpacity(panelElement, isEnabled, nativePanelBackgroundOpacity);
    }

    Behavior on nativePanelBackgroundOpacity {
        enabled: main.animatePropertyChanges
        NumberAnimation {
            duration: main.animationDuration
            easing.type: main.animationEasingType
        }
    }

    onNativePanelBackgroundEnabledChanged: {
        Utils.toggleTransparency(containmentItem, nativePanelBackgroundEnabled);
        Utils.panelOpacity(panelElement, isEnabled, nativePanelBackgroundOpacity);
    }

    onFloatingDialogsChanged: {
        setFloatingApplets();
    }

    onFloatingDialogsAllowOverrideChanged: {
        setFloatingApplets();
    }

    // inspired by https://invent.kde.org/plasma/plasma-desktop/-/merge_requests/1912
    function setFloatingApplets() {
        if (!containmentItem)
            return;
        // Plasma 6.4 now has a floating applets option, but we are overriding it,
        // so let's require the user to enable it before forcing one state of the other
        if (main.plasmaVersion.isGreaterThan("6.3.5") && !floatingDialogsAllowOverride) {
            return;
        }
        if (floatingDialogs) {
            containmentItem.Plasmoid.containmentDisplayHints |= PlasmaCore.Types.ContainmentPrefersFloatingApplets;
        } else {
            containmentItem.Plasmoid.containmentDisplayHints &= ~PlasmaCore.Types.ContainmentPrefersFloatingApplets;
        }
    }

    onContainmentItemChanged: {
        Utils.toggleTransparency(containmentItem, nativePanelBackgroundEnabled);
        setFloatingApplets();
        if (!containmentItem)
            return;
        containmentItem.Plasmoid.onContainmentDisplayHintsChanged.connect(setFloatingApplets);
    }

    // HACK: change panelLayout spacing on startup to trigger a length reload
    // BUG: https://bugs.kde.org/show_bug.cgi?id=489086
    // https://github.com/luisbocanegra/plasma-panel-colorizer/issues/100

    onPanelLayoutChanged: {
        if (!panelLayout)
            return;
        panelFixTimer.restart();
    }

    Timer {
        id: panelFixTimer
        repeat: false
        interval: 2000
        onTriggered: {
            main.doPanelLengthFix = true;
            Utils.delay(200, () => {
                main.doPanelLengthFix = false;
                main.reconfigure();
            }, main);
        }
    }

    Binding {
        target: main.panelLayout
        property: "columnSpacing"
        value: 0
        when: main.doPanelLengthFix
    }

    Binding {
        target: main.panelLayout
        property: "rowSpacing"
        value: 0
        when: main.doPanelLengthFix
    }

    onPanelLayoutCountChanged: {
        // console.log("onPanelLayoutCountChanged")
        Qt.callLater(initAll);
        // re-apply customizations after the widget stops being dragged around
        if (!panelLayout?.children.length) {
            return;
        }
        for (var i = 0; i < panelLayout.children.length; i++) {
            var item = panelLayout.children[i];
            if (!item || (!item.hasOwnProperty("draggingChanged")))
                return;
            item.draggingChanged.disconnect(initAll);
            item.draggingChanged.connect(initAll);
        }
    }

    function initAll() {
        if (!panelLayout || panelLayoutCount === 0)
            return;
        updateTray();
        Utils.showWidgets(panelLayout, backgroundComponent, Plasmoid);
        updateCurrentWidgets();
        showPanelBg(panelBg);
        updateIslands();
    }

    onEditModeChanged: {
        if (editMode)
            return;
        Qt.callLater(updatePlasmoidStatus);
        Qt.callLater(initAll);
    }

    onTrayGridViewCountChanged: {
        if (trayGridViewCount === 0)
            return;
        Qt.callLater(updateTray);
    }

    function switchPreset() {
        const nextPresetDir = Utils.getPresetName(panelState, presetAutoloading);
        if (nextPresetDir && nextPresetDir !== lastPreset)
            applyPreset(nextPresetDir);
    }

    function applyPreset(presetDir) {
        if (!presetDir || presetDir === lastPreset)
            return;
        console.log("Reading preset:", presetDir);
        runCommand.exec("cat '" + presetDir + "/settings.json'");
        lastPreset = presetDir;
    }

    onPanelStateChanged: {
        if (!isEnabled)
            return;
        switchPreset();
    }

    onPresetAutoloadingChanged: {
        if (!isEnabled)
            return;
        switchPreset();
    }

    Binding {
        target: main.trayGridView
        property: "cellWidth"
        value: main.trayWidgetSettings.customCellSize
        when: (main.trayWidgetSettings.customCellSizeEnabled ?? false) && main.horizontal
    }

    Binding {
        target: main.trayGridView
        property: "cellHeight"
        value: main.trayWidgetSettings.customCellSize
        when: (main.trayWidgetSettings.customCellSizeEnabled ?? false) && !main.horizontal
    }

    function updateTray() {
        if (trayGridView && trayGridViewCount !== 0) {
            Utils.showTrayAreas(trayGridView, backgroundComponent);
        }
        updateCurrentWidgets();
    }

    DBusMethodCall {
        id: dbusKWinReconfigure
        service: "org.kde.KWin"
        objectPath: "/KWin"
        iface: service
        method: "reconfigure"
        arguments: []
        signature: null
        inSignature: null
    }

    DBusMethodCall {
        id: dbusEvaluateScript
        service: "org.kde.plasmashell"
        objectPath: "/PlasmaShell"
        iface: "org.kde.PlasmaShell"
        method: "evaluateScript"
        arguments: []
        signature: null
        inSignature: null
        useGdbus: true
    }

    function reconfigure() {
        // sometimes windows won't update when the panel visibility or height
        // (and maybe other properties) changes, this is more noticeable with
        // krohnkite tiling extension so we make the panel visible by
        // activating the widget for a moment which in turn activates the panel
        // and org.kde.KWin.reconfigure triggers the resize we need
        // TODO figure out how the desktop edit mode informs the new available size
        if (isWayland) {
            // X11 doesn't seem to need it and also will flicker the panel/screen
            dbusKWinReconfigure.call();
        }
    }

    function activatePlasmoidCycle() {
        Plasmoid.activated();
        Plasmoid.activated();
    }

    // https://github.com/olib14/pinpanel/blob/2d126f0f3ac3e35a725f05b0060a3dd5c924cbe7/package/contents/ui/main.qml#L58 ♥
    Item {
        onWindowChanged: window => {
            main.panelView = window;
        }
    }

    onShowEditingGridChanged: {
        if (showEditingGrid) {
            editingGridItem = gridComponent.createObject(main.panelView, {
                "z": -999
            });
        } else if (!showEditingGrid && editingGridItem !== null) {
            editingGridItem.destroy();
            editingGridItem = null;
        }
    }

    Plasmoid.onUserConfiguringChanged: {
        if (Plasmoid.userConfiguring && configuringIndicatorItem == null) {
            configuringIndicatorItem = configuringIndicatorComponent.createObject(main.panelBg, {
                "z": 999
            });
        } else if (!Plasmoid.userConfiguring && configuringIndicatorItem !== null) {
            configuringIndicatorItem.destroy();
            configuringIndicatorItem = null;
        }
    }

    function updateCurrentWidgets() {
        panelWidgets = [];
        panelWidgets = Utils.findWidgets(panelLayout, panelWidgets);
        if (trayGridView) {
            panelWidgets = Utils.findWidgetsTray(trayGridView, panelWidgets);
            panelWidgets = Utils.findWidgetsTray(trayGridView.parent, panelWidgets);
        }
        Plasmoid.configuration.panelWidgets = JSON.stringify(panelWidgets, null, null);
        Plasmoid.configuration.writeConfig();
    }

    PlasmaCore.Action {
        id: configureAction
        text: Plasmoid.internalAction("configure").text
        objectName: "panelColorizerConfigureAction"
        icon.name: "configure"
        onTriggered: Plasmoid.internalAction("configure").trigger()
    }

    onConfigureFromAllWidgetsChanged: {
        updateContextualActions(configureFromAllWidgets);
    }

    function updateContextualActions(enabled) {
        Plasmoid.containment.contextualActions = Plasmoid.containment.contextualActions.filter(item => {
            if (item && item.objectName === "panelColorizerConfigureAction") {
                return false;
            }
            return true;
        });
        if (enabled) {
            Plasmoid.containment.contextualActions.push(configureAction);
        }
    }

    function showPanelBg(panelBg) {
        if (!panelBg || Utils.getBgManaged(panelBg)) {
            return;
        }
        panelBgItem = backgroundComponent.createObject(panelBg, {
            "z": -1,
            "target": panelBg,
            "itemType": Enums.ItemType.PanelBgItem
        });
    }

    Component.onCompleted: {
        updatePlasmoidStatus();
        runCommand.exec("plasmashell --version");
        let pluginFound = false;
        try {
            panelColorizer = Qt.createQmlObject("import org.kde.plasma.panelcolorizer 1.0; PanelColorizer { id: panelColorizer }", main);
            console.log("QML Plugin org.kde.plasma.panelcolorizer loaded");
            pluginFound = true;
        } catch (err) {
            console.warn("QML Plugin org.kde.plasma.panelcolorizer not found. Custom blur background will not work.");
        }
        if (pluginFound && typeof panelColorizer.watchMetadata === "function"
                && panelColorizer.watchMetadata(main.metadataUrl)) {
            main.metadataWatcher = panelColorizer;
            main.acceptVersion(panelColorizer.metadataVersion);
        }
        main.metadataCheckReady = true;
        if (Plasmoid.configuration.pluginFound !== pluginFound) {
            Plasmoid.configuration.pluginFound = pluginFound;
            Plasmoid.configuration.writeConfig();
        }
        Qt.callLater(applyStockPanelSettings);
        Utils.delay(500, () => {
            updateContextualActions(configureFromAllWidgets);
        }, main);
    }

    TasksModel {
        id: tasksModel
        screenGeometry: Plasmoid.containment.screenGeometry
        filterByActive: main.presetAutoloading.filterByActive ?? false
        filterByScreen: main.presetAutoloading.filterByScreen ?? true
        trackLastActive: main.presetAutoloading.trackLastActive ?? false
    }

    RunCommand {
        id: runCommand
    }

    Connections {
        target: runCommand
        function onExited(cmd, exitCode, exitStatus, stdout, stderr, liveUpdate) {
            if (exitCode !== 0) {
                console.error(cmd, exitCode, exitStatus, stdout, stderr);
                return;
            }
            stdout = stdout.trim();
            if (cmd.startsWith("cat")) {
                try {
                    main.presetContent = JSON.parse(stdout);
                } catch (e) {
                    console.error(`Error reading preset (${cmd}): ${e}`);
                    return;
                }
                Utils.loadPreset(main.presetContent, Plasmoid.configuration, Globals.ignoredConfigs, Globals.defaultConfig, true);
                Plasmoid.configuration.lastPreset = main.lastPreset;
                Plasmoid.configuration.writeConfig();
            }
            if (cmd === "plasmashell --version") {
                const parts = stdout.split(" ");
                if (parts.length < 2)
                    return;
                main.plasmaVersion = new VersionUtil.Version(parts[1]);
            }
        }
    }

    Timer {
        running: main.requiresRefresh
        repeat: true
        interval: main.forceRecolorInterval
        onTriggered: {
            main.refreshNeeded();
        }
    }

    activationTogglesExpanded: false
    onExpandedChanged: {
        if (Plasmoid.configuration.widgetClickMode !== Enum.WidgetClickModes.ShowPopup) {
            main.expanded = false;
        }
    }

    function widgetClickAction() {
        switch (Plasmoid.configuration.widgetClickMode) {
        case (Enum.WidgetClickModes.TogglePanelColorizer):
            console.log("Toggle Pane Colorizer");
            Plasmoid.configuration.isEnabled = !Plasmoid.configuration.isEnabled;
            Plasmoid.configuration.writeConfig();
            break;
        case (Enum.WidgetClickModes.SwitchPresets):
            console.log("Switch presets");
            Plasmoid.configuration.switchPresetsIndex = (Plasmoid.configuration.switchPresetsIndex + 1) % main.switchPresets.length;
            console.log(Plasmoid.configuration.switchPresetsIndex);
            Plasmoid.configuration.writeConfig();
            main.applyPreset(main.switchPresets[Plasmoid.configuration.switchPresetsIndex]);
            break;
        case (Enum.WidgetClickModes.ShowPopup):
            console.log("Popup");
            main.expanded = !main.expanded;
            break;
        }
    }

    preferredRepresentation: compactRepresentation

    compactRepresentation: CompactRepresentation {
        icon: main.icon
        onWidgetClicked: {
            main.widgetClickAction();
        }
    }

    // toolTipMainText: onDesktop ? "" :
    toolTipSubText: {
        let text = "";
        if (onDesktop) {
            text = `<font color="${Kirigami.Theme.neutralTextColor}">` + i18n("This widget must be placed in a panel to work!") + "</font>";
        } else if (Plasmoid.configuration.isEnabled) {
            const name = Plasmoid.configuration.lastPreset.split("/");
            if (name.length) {
                text = i18n("Last preset loaded:") + " " + name[name.length - 1];
            }
        }
        return text;
    }
    toolTipTextFormat: Text.RichText

    function updatePlasmoidStatus() {
        Plasmoid.status = (editMode || !hideWidget || !runningLatest) ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus;
    }

    onHideWidgetChanged: updatePlasmoidStatus()

    property PlasmaCore.Action hideWidgetAction: PlasmaCore.Action {
        text: i18n("Hide widget (visible in panel Edit Mode)")
        checkable: true
        icon.name: "visibility-symbolic"
        checked: Plasmoid.configuration.hideWidget
        onTriggered: {
            Plasmoid.configuration.hideWidget = checked;
            Plasmoid.configuration.writeConfig();
        }
    }

    Plasmoid.contextualActions: [hideWidgetAction]

    property var localVersion: new VersionUtil.Version("999.999.999") // to assume latest
    readonly property url metadataUrl: Qt.resolvedUrl("../../metadata.json")
    property string metadataFile: metadataUrl.toString().substring(7)
    property var metadataWatcher: null
    property bool metadataCheckReady: false
    function acceptVersion(version) {
        if (!version)
            return;
        main.localVersion = new VersionUtil.Version(version);
        main.runningLatest = main.localVersion.isEqual(Plasmoid.metaData.version);
    }
    Connections {
        target: main.metadataWatcher
        function onMetadataVersionChanged() {
            main.acceptVersion(main.metadataWatcher.metadataVersion);
        }
    }
    property string localVersionCmd: `cat '${metadataFile}' | grep \\"Version | sed 's/.* //;s/[",]//g'`
    property bool runningLatest: true
    RunCommand {
        id: versionChecker
        onExited: (cmd, exitCode, exitStatus, stdout, stderr) => {
            if (exitCode !== 0) {
                console.error(cmd, exitCode, exitStatus, stdout, stderr);
                return;
            }
            main.acceptVersion(stdout.trim());
        }
    }
    Timer {
        running: main.metadataCheckReady
            && (!main.metadataWatcher || !main.metadataWatcher.metadataCovered)
        interval: 5000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            // If inotify coverage disappears later, retry attachment on the
            // existing fallback ticks. Do not launch a shell on recovery.
            if (!main.metadataWatcher || !main.metadataWatcher.retryMetadata())
                versionChecker.exec(main.localVersionCmd);
        }
    }

    property Component popupView: Components.PopupView {
        main: main
    }
    property Component desktopView: Components.DesktopView {
        main: main
    }

    fullRepresentation: onDesktop ? desktopView : popupView

    DBusServiceModel {
        id: serviceModel
        enabled: Plasmoid.configuration.enableDBusService
    }

    DBusSignalMonitor {
        enabled: Plasmoid.configuration.enableDBusService
        service: Plasmoid.metaData.pluginId + ".c" + Plasmoid.containment.id + ".w" + Plasmoid.id
        path: "preset"
        method: "property_changed"
        onSignalReceived: message => {
            if (message) {
                const [path, ...value] = message.split(" ");
                Utils.editProperty(main.baseCfg, path, value.join(" "));
                Plasmoid.configuration.globalSettings = JSON.stringify(main.baseCfg);
            }
        }
        instanceId: Plasmoid.id
    }

    DBusSignalMonitor {
        enabled: Plasmoid.configuration.enableDBusService
        service: Plasmoid.metaData.pluginId + ".c" + Plasmoid.containment.id + ".w" + Plasmoid.id
        path: "preset"
        method: "preset_changed"
        onSignalReceived: message => {
            if (message) {
                main.applyPreset(message);
            }
        }
        instanceId: Plasmoid.id
    }
    TaskManager.ActivityInfo {
        id: activityInfo
        readonly property string nullUuid: "00000000-0000-0000-0000-000000000000"
    }

    Plasmoid.onActivated: {
        main.widgetClickAction();
    }

    // Disable panel colorizer when the widget is about to be removed
    // using containment because:
    // Component.onDestroyed is fired too late
    // Plasmoid.destroyedChanged is also fired when the panel is removed
    Connections {
        target: Plasmoid.containment
        function onAppletAboutToBeRemoved(applet) {
            if (Plasmoid.id === applet.id) {
                main.wasEnabled = main.isEnabled;
                Plasmoid.configuration.isEnabled = false;
                main.updatePanelVisibility();
                main.updateContextualActions(false);
                widgetRemovedNotification.sendEvent();
            }
        }

        function onAppletAdded(applet) {
            if (Plasmoid.id === applet.id) {
                Plasmoid.configuration.isEnabled = main.wasEnabled;
                main.updatePanelVisibility();
                main.updateContextualActions(main.configureFromAllWidgets);
                widgetRemovedNotification.close();
            }
        }
    }

    Notification {
        id: widgetRemovedNotification
        componentName: "plasma_workspace"
        eventId: "notification"
        title: Plasmoid.metaData.name
        text: i18n("A Plasmashell restart is required to remove all the modifications made by %1. Run systemctl restart --user plasma-plasmashell or log out and log back in.", Plasmoid.metaData.name)
        flags: Notification.Persistent
        iconName: main.icon
    }
}
