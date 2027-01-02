import Aurvi.Studio 1.0 as Studio
import QtQuick
import Qt5Compat.GraphicalEffects
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami
import QtQuick.Controls as Controls
import org.kde.plasma.private.kicker 0.1 as Kicker

// CAPSULE ORBE CRECIENTE — Fase 1 · v1.1.0 + PROTOTIPO v7 (30 oct 2026)
// PROTOTIPO v5: MENOS AURORA EN REPOSO + FONDO ATENUADO (Luis: si).
// Diagnostico: la paleta no era el problema, era la cantidad a la vez
// (buscador + hilo + velo detras de las fichas + marcos blancos por
// capsula). Cambios SOLO de cantidad, no de paleta:
//  1) Velo aurora detras de las fichas: opacidad 0.88 -> 0.35 y halo
//     de -15 px a -6 px. En reposo susurra; al activar una ficha, esa
//     ficha sigue encendiendo su aurora propia al 0.72.
//  2) Hilo aurora debajo del buscador: opacidad 0.85 -> 0.35.
//  3) Marcos secundarios neutros: capsulaSesion y capsulaRecientes
//     pasan de blanco frio #DCEEF7 a borde neutro blanco 0.10. El
//     UNICO marco blanco frio que queda es el de la losa (marcoBlanco).
//  4) Fondo atenuado: el velo oscuro de fondo (ya existia, neutro,
//     con clic fuera para cerrar) pasa de 0.52 a 0.60, para que el
//     fondo no compita con la aurora.
// SE MANTIENE: buscador con filo aurora (la entrada), ficha activa
// con aurora, baldosa con filo aurora solo al hover, filo tenue de
// la losa 0.30, marco blanco de la losa, y todo lo de v4.
// PROTOTIPO v6 (Luis confirmo: la captura era la v5, y la reduccion no basto).
// Causa real encontrada en codigo: fichas y baldosas usaban el degradado
// aurora como BASE exterior, y el vidrio oscuro interior lo tapaba con
// margen 0 en reposo. Ese tapado deja un filo aurora de 1 px por
// antialiasing en todo el contorno, asi que en vivo TODAS las fichas y
// baldosas se leen con borde aurora aunque ninguna este activa.
// Correccion estructural, no de opacidad: en reposo NO hay degradado
// base en absoluto. La ficha/baldosa inactiva es vidrio oscuro plano
// con borde neutro; el degradado solo existe como rectangulo aparte
// visible: activa (ficha) / tileHover (baldosa), y entonces el interior
// se recoge 1.5 px y asoma el filo. Activa/hover se ven IGUAL que antes.
// Ademas: velo fichas 0.35 -> 0.25 y halo -6 -> 0 (sin halo alrededor
// de la fila, solo asoma por los huecos entre fichas); hilo 0.35 -> 0.25;
// velo de fondo 0.60 -> 0.78, para que la atenuacion del wallpaper sea
// inconfundible en la siguiente captura (si con 0.78 el fondo sigue
// vivido, el velo no esta cubriendo toda la pantalla y habra que medirlo
// con una ventana blanca detras). Se mantiene: buscador aurora, ficha
// activa aurora, baldosa hover aurora, linea aurora 36x3 de la baldosa,
// filo tenue losa 0.30, marco blanco losa, todo v5.
// PROTOTIPO v8 (Luis: avatar fuera de capsula, mas grande, nombre + SO)
// de Recientes). Un solo realce de zona, no por baldosa: la capsula
// Recientes pasa de borde neutro a filo aurora tenue, con EL MISMO
// patron y las MISMAS alfas que la losa (0.30 / 0.30 / 0.26): degradado
// fuera, vidrio oscuro dentro recogido 1 px. Las baldosas dentro
// SIGUEN neutras como en v6 (vidrio plano + borde neutro, aurora solo
// al hover). Asi la zona tiene presencia sin que vuelvan 5 bordes
// aurora compitiendo. Todo lo demas es v6.
// PROTOTIPO v8 (Luis: "me parece bien" a v7, y ahora: avatar fuera de
// capsula, en la misma posicion, mas grande, con nombre y sistema
// operativo). Cambios SOLO en la fila superior:
//  - capsulaSesion DESAPARECE como pildora: ya no hay rectangulo de
//    fondo ni borde de capsula alrededor del avatar. El avatar queda
//    solo, en la misma esquina superior izquierda, primer elemento
//    de la fila, alineado verticalmente con el buscador.
//  - Avatar 48 -> 76 px (el tamano original del bloque de usuario
//    antes del prototipo), con su anillo frio propio, inicial 30 px.
//  - Texto al lado: primera linea el nombre (cuentaNombre, el que ya
//    salia), segunda linea el SISTEMA OPERATIVO leido EN VIVO de
//    /etc/os-release (PRETTY_NAME, en su maquina CachyOS Linux), en
//    lugar del login que salia antes. Si Luis queria la primera linea
//    como login (lezerquera), es un cambio de una linea.
//  - El sistema se lee con un segundo DataSource executable, mismo
//    patron que cuentaSource, con "cat /etc/os-release" y parseo en
//    QML (sin tocar cuenta-capsule.sh, que no va en el paquete y
//    sigue siendo el que da login/nombre/avatar). Fallback: "Linux".
//  - El clic en avatar o texto sigue abriendo Usuarios, como antes.
// Se mantiene todo v7.
// PROTOTIPO v9 (Luis: el diseno le gusta mucho, primera vez mas
// conforme con Orbe; solo: las baldosas de las capsulas y de los
// recientes no deben sobresalir, pero su area debe ser mas
// identificable; el color actual lo dificulta; y NO volver a donde
// sobresalian demasiado).
// Diagnostico honesto: en v6, al quitar el degradado base, pase el
// borde neutro al rectangulo exterior, pero el interior lo tapaba
// con margen 0 en reposo, asi que el borde quedaba ESCONDIDO y la
// baldosa/ficha quedaba del MISMO color exacto que el fondo
// (#0B0E14 al 97% en ambos). Por eso el area no se lee: no hay borde
// ni tono que la delimite, solo icono y texto flotando.
// Correccion v9, SIN volver a aurora, SIN sombra, SIN brillo, SIN
// aumentar el tamano ni el grosor del borde (sigue 1 px, no sobresale):
//  - Interior de ficha y baldosa: de #0B0E14 a un gris oscuro un
//    poco mas claro, #171E2A (23,30,42) al 97%. Un escalon de tono,
//    no un color: la baldosa se lee como area, sin teñirse.
//  - Interior en reposo ya NO tapa el borde: margen 1 px (antes 0),
//    asi el borde neutro exterior SI se ve. Al activar/hover, el
//    margen pasa a 1.5 px y asoma el filo aurora, como antes.
//  - Borde neutro en reposo: 0.10 -> 0.16, sigue gris, solo un poco
//    mas legible sobre oscuro.
//  - Filas de contenido (las de las capsulas al abrir una ficha):
//    fondo blanco 0.035 -> 0.06 y borde neutro 0.10 -> 0.16 cuando
//    NO es la fila actual; la fila actual sigue con su cian de
//    seleccion, sin cambio.
// Se mantiene todo v8 (avatar fuera de capsula 76 px, nombre + SO,
// contorno tenue en Recientes, fichas/baldosas sin aurora en reposo).
// PROTOTIPO v10 (Luis: si, construir asi). Tira 1-a-1 por ficha +
// ultima baldosa dividida en 2x2.
//  - Baldosa 1 (Aplicaciones): primer item de recientesModel
//    (ultima app reciente en su caso).
//  - Baldosa 2 (Archivos): primer item de documentosModel
//    (OnlyDocs, ultimo documento/archivo).
//  - Baldosa 3 (Recientes): segundo item de recientesModel
//    (para no duplicar la 1; si hay menos de 2 recientes, la
//    baldosa queda con un aviso, no duplicada).
//  - Baldosa 4 (Sistema): baldosa fija que recuerda, EN SESION,
//    el ultimo ajuste abierto desde la ficha Sistema (por defecto
//    Configuracion del sistema). Al reiniciar plasmashell vuelve
//    a Configuracion, hasta que abras otro ajuste desde el Orbe.
//    Las listas de Sistema son estaticas, sin historial de uso,
//    asi que el recuerdo es solo en sesion, no persistente.
//  - Baldosa 5 dividida en 2x2, solo icono + etiqueta corta:
//    Calculadora (kcalc), Kate (kate), btop (konsole -e btop),
//    LibreOffice (libreoffice, centro de inicio). Lanzamiento con
//    el mismo DataSource executable que ya usan las acciones de
//    sesion (cerrar primero, luego exec), sin tocar modelos.
//  - Cabecera de la capsula: de RECIENTES a LO ULTIMO.
//  - Altura de la capsula (184), tope de lista (198) y todo v9
//    se mantienen. Si la baldosa 3 duplica a la 1 en vivo, o
//    LibreOffice no esta instalado y su mini no hace nada, Luis
//    lo dira y se ajusta en v11.
// PROTOTIPO v11 (Luis: ok a acelerar la apertura, sin quitar Morph).
// SOLO el nacimiento cambia, nada mas:
//  - Subida: 250 ms -> 160 ms (misma curva OutCubic, misma geometria,
//    mismo movimiento Morph, solo mas rapido).
//  - Barrido: 190 ms -> 120 ms (misma curva InOutSine, misma linea
//    blanca dibujada desde abajo).
//  - Total nacimiento: 440 ms -> 280 ms.
//  - Contenido: ANTES solo entraba durante el barrido (0% durante
//    toda la subida, 100% a los 402 ms). AHORA entra durante la
//    subida: 0% hasta la mitad de la subida (80 ms), 0% -> 60%
//    en la segunda mitad (80-160 ms), 60% -> 100% durante el
//    barrido (160-256 ms). Al terminar el barrido (280 ms) todo
//    esta quieto, como antes. Sin cambio de forma, sin rebote,
//    sin efectos luminosos nuevos.
//  - NO cambia: velo de fichas (220 + 400 ms, fondo), crecimiento
//    con muelle al cambiar el contenido (300 ms), cierre
//    instantaneo, resto de v10 intacto.
// PROTOTIPO v12 — PRUEBA SIN EFECTO DE APARICION (Luis: si).
// Proposito: aislar si la lentitud, el parpadeo del escritorio y
// los degradados en las capsulas mientras crece vienen del efecto
// de nacimiento, o de la ventana/compositor.
// Cambio, SOLO al abrir:
//  - NO hay crecimiento desde el boton, NO hay barrido, NO hay
//    fundidos. El Orbe aparece directo en su sitio final, como un
//    menu normal: losa en geometria final, degradado tenue final
//    (0.30, no vivo 1.0), marco blanco visible desde el primer
//    fotograma, contenido con opacidad 1 desde el primer
//    fotograma, velo de fichas en su valor final 0.25 desde el
//    primer fotograma (sin pausa 220 ms ni fundido 400 ms).
//  - Implementacion: en onVisibleChanged (visible) se detienen
//    animNac y animBarrido, se fija nac=1, barrido=0,
//    barriendo=false, naciendo=false (en ese orden, para que un
//    posible onStopped no deje barriendo en true), y NO se arranca
//    animNac. Ademas, el onStopped de animNac solo arranca el
//    barrido si naciendo sigue siendo true, para que en esta
//    version nunca arranque por accidente.
//  - Cierre: tambien instantaneo en esta prueba. Correccion
//    honesta: cerrar() en v11 NO era instantaneo, arrancaba un
//    retorno de 440 ms encogiendo la losa al boton, con marco
//    blanco oculto desde el inicio y contenido fundiendose. Eso
//    tambien podia parpadear al cerrar, y esta prueba lo quita.
//  - NO cambia: crecimiento con muelle al
//    cambiar el contenido escribiendo (300 ms, eso es despues de
//    abrir, no es la aparicion), resto de v11 intacto (tira LO
//    ULTIMO, mini 2x2, Sistema en sesion, avatar, etc.).
//  - Como comparar: abre y cierra varias veces. Si desaparecen
//    lentitud, parpadeo y degradados, era el efecto, y el
//    nacimiento queda fuera o se rediseña desde cero. Si sigue
//    parpadeando igual, no era la animacion: es la ventana del
//    Dialog con el compositor, y se investiga por ahi.
//  - Para volver a v11 (con Morph rapido): bash revertir.sh +
//    reiniciar solo plasmashell.
// PROTOTIPO v13 — CORRECCION HOVER BALDOSA SISTEMA (Luis: capturas
// con mouse encima: ChatGPT SI muestra borde aurora, Configuracion
// del sistema NO, aunque ambas tienen el mouse encima).
// En codigo v12 la baldosa 4 parecia identica a las 1-3 (tileHover,
// borde neutro en reposo, degradado al hover, MouseArea dentro del
// rectangulo exterior con onEntered/onExited), pero en vivo no
// mostraba el borde. Diferencia real con las 1-3: las 1-3 son
// delegados de ListView, la 4 es un Item fijo directo en RowLayout,
// y su MouseArea vivia DENTRO del rectangulo exterior, por debajo
// del rectangulo interior y su ColumnLayout en orden de pintado.
// Correccion v13, SOLO en la baldosa 4, sin cambiar su aspecto en
// reposo ni en hover (mismo borde aurora, mismo margen 1.5):
//  - MouseArea sube a nivel del Item de la baldosa (hermano del
//    rectangulo exterior, no hijo suyo), con anchors.fill parent
//    (el Item) y z: 10, para que quede por encima de todo lo de
//    la baldosa y ningun hijo le robe el hover.
//  - tileHover ya no depende de onEntered/onExited (un evento que
//    se puede perder si el mouse ya esta encima al abrir, o si
//    otra capa interfiere): ahora es un binding directo a
//    mouseSistema.containsMouse, el estado que Qt actualiza con
//    cada movimiento del mouse.
//  - Las baldosas 1-3 y las mini 2x2 NO se tocan, porque en vivo
//    SI muestran el borde (captura ChatGPT). Si con v13 la 4 ya
//    muestra el borde igual que las demas, era el mecanismo de
//    hover de la baldosa fija, no el degradado ni el color.
// PROTOTIPO v14 — HOVER BALDOSA SISTEMA, SEGUNDO INTENTO (Luis:
// si, funciona al pincharlo).
// Dato clave: el clic SI funciona en la baldosa 4, asi que su
// MouseArea VIVE y no esta tapado del todo: recibe pulsar y
// soltar, pero no muestra el borde al pasar el mouse. El fallo
// es solo del hover, no del mouse en general.
// Por eso la v13 pudo fallar por otro motivo: en v13 cambie el
// mecanismo a tileHover = mouseSistema.containsMouse, un binding
// que referencia a un id definido DESPUES en el mismo Item, y
// ese binding puede romperse al crear el componente y dejar
// tileHover en false para siempre, aunque el MouseArea reciba
// clics (el clic no depende de tileHover).
// Correccion v14, SOLO en la baldosa 4, combinando las dos
// partes que SI funcionan en las demas baldosas:
//  - MouseArea SE QUEDA en nivel del Item, con z: 10, por
//    encima de todo lo de la baldosa (parte de v13 que se
//    mantiene, porque el MouseArea dentro del rectangulo era
//    sospechoso).
//  - tileHover VUELVE a ser una propiedad normal (false al
//    inicio), NO un binding a containsMouse, y se cambia con
//    onEntered/onExited, exactamente como las baldosas 1-3 y
//    las mini, que SI muestran el borde en vivo.
//  - Sin cambio de aspecto en reposo ni en hover (mismo borde
//    aurora, mismo margen 1.5). Si con v14 la 4 ya muestra el
//    borde, era el binding de v13, no la baldosa ni el degradado.
// PROTOTIPO v15 — UNIFICAR BALDOSA SISTEMA CON LAS DEMAS (Luis:
// no se soluciona, y si le aplicas ese efecto a todas las
// baldosas incluidas las 5 capsulas, no se corrige?).
// Respuesta honesta: aplicar el mismo efecto a todas POR SI
// SOLO no corrige, porque la baldosa 4 YA tenia ese efecto en
// v14 y seguia sin reaccionar, mientras las demas SI lo tienen
// y SI reaccionan. El problema no es el efecto en si, es que
// la baldosa 4 era el UNICO caso especial: las 1-3 son
// delegados de ListView, la 4 era un Item fijo directo en
// RowLayout, con codigo parecido pero no identico.
// Correccion v15: eliminar el caso especial. Las 5 capsulas
// de LO ULTIMO ahora usan EXACTAMENTE el mismo codigo de
// baldosa, sin excepcion:
//  - Baldosa 4 pasa a ser tambien un ListView con un delegado
//    identico al de las 1-3 (mismo tileHover, mismo borde,
//    mismo degradado, mismo margen, mismo MouseArea dentro
//    del rectangulo con onEntered/onExited).
//  - Su modelo es un ListModel nuevo, modeloTileSistema, con
//    UN solo elemento (Configuracion al inicio). Cuando se
//    abre un ajuste desde la ficha Sistema, ademas de guardar
//    ultimoSistema*, se actualiza ese elemento con setProperty,
//    para que la baldosa 4 siga recordando el ultimo ajuste
//    en sesion, como antes.
//  - Las 5 fichas de arriba NO se tocan: por diseno solo
//    muestran aurora cuando estan activas, no al pasar el
//    mouse. Aplicarles el hover de las baldosas cambiaria ese
//    diseno aprobado, no arreglaria la baldosa de abajo.
//  - Si con v15 la 4 sigue sin reaccionar, ya no es el codigo:
//    es la posicion 4a en la fila, y el siguiente paso sera
//    intercambiar la 3a y la 4a para ver si el fallo se mueve
//    con la baldosa o se queda en la posicion.
// PROTOTIPO v16 — DIAGNOSTICO, NO FINAL (Luis: no, no se ve).
// v15 tampoco lo arreglo, y en v15 la baldosa 4 YA usa
// EXACTAMENTE el mismo delegado que las 1-3. Asi que ya no
// es el codigo de la baldosa: queda separar dos causas:
//  A) la baldosa Sistema en si (su dato, su icono, su accion),
//  B) la posicion 4a en la fila (algo que tapa justo ese
//     hueco, aunque deje pasar el clic).
// Cambio v16, SOLO DE ORDEN, sin tocar el codigo de ninguna
// baldosa: la baldosa Sistema pasa a la 3a posicion, y la
// baldosa segundo reciente pasa a la 4a posicion. El orden
// visual queda: 1 ultima app, 2 ultimo documento, 3 Sistema,
// 4 segundo reciente, 5 mini 2x2. El orden final volvera a
// ser el de antes cuando se sepa la causa, esta version es
// solo para probar.
// Lectura de la prueba, dime estas dos cosas:
//  - Baldosa Sistema, ahora en 3a, muestra borde al pasar
//    el mouse? Si SI, y la de 4a NO, el fallo es la posicion.
//  - Baldosa segundo reciente, ahora en 4a, muestra borde?
//    Si SI, y la Sistema en 3a NO, el fallo es la baldosa
//    Sistema en si, no donde esta.
// PROTOTIPO v17 — ARREGLO URGENTE DE CARGA (error 165:12).
// Al instalar por fin la v16 corregida, plasmashell dio
// 'main.qml:165:12: Expected token {', y el Orbe dejo de
// cargar. Causa: en la nota de la v12, un parrafo de 5 lineas
// (165-169) quedo SIN '//' al inicio, asi que QML lo leyo
// como codigo, no como comentario. Ese error estuvo escondido
// en v12-v16 porque ninguna de esas versiones llego a
// instalarse (SHA_V10 corrupto en el instalador), y salio a
// la luz justo cuando el instalador corregido por fin instalo
// la v16. Correccion v17, SOLO eso: '//' en esas 5 lineas,
// sin tocar ningun codigo, orden ni hover. El orden
// diagnostico de la v16 se mantiene: Sistema en 3a, segundo
// reciente en 4a, para que la prueba de posicion vs baldosa
// por fin sea valida. Si la v17 tampoco carga, revertir con
// bash revertir.sh en la carpeta v16-corregido (vuelve a v10,
// que si cargaba) y dime el error exacto.
// PROTOTIPO v4: REDISENO DE LAS BALDOSAS (Luis: "puedes hacer un mejor
// trabajo con esas baldosas", y su veredicto del 23 oct: el glifo era
// demasiado pequeno dentro de la baldosa). Cambios solo en la baldosa:
//  - Glifo grande, 56 px (antes 32), flotando sobre el vidrio, sin caja
//    que pintar: la baldosa interior es el mismo vidrio oscuro de la
//    capsula, asi que en reposo solo se ven icono, nombre y linea aurora.
//  - Nombre 14 px negrita (antes 12), subtitulo con description si la
//    hay (11 px gris), y linea aurora de 36x3 px debajo, centrada.
//  - Al pasar el raton, la baldosa suma el filo aurora (mismo patron
//    que las fichas: degradado fuera, vidrio dentro con margen 1.5),
//    sin efectos luminosos, solo el borde.
//  - Altura de baldosa 128 px (antes 96), capsula 184 px (antes 152);
//    el tope de lista baja en consecuencia (198 px en vez de 166).
// PROTOTIPO v3: UN SOLO CAMBIO respecto a la v2: color de la baldosa
// de recientes. La v2 tenia Qt.rgba(255/255, 255/255, 0.035): el 0.035
// quedaba en posicion de AZUL y el alfa por defecto era 1, asi que
// Qt pintaba amarillo opaco (rojo+verde, casi sin azul). Ahora es
// Qt.rgba(255, 255, 255, 0.05): blanco al 5% sobre vidrio oscuro,
// como las filas del mismo archivo. Todo lo demas es identico a la v2.
// PROTOTIPO v2: base = EL ARCHIVO INSTALADO REAL de Luis (SHA
// 02f19aa8...), NO la v9. Se conserva INTEGRA su correccion de
// nacimiento: compactButtonWidth/Height publicados por la compacta y
// geometria con lienzo.width/height (no Screen), que la v9 no tenia.
// Cambios SOLO en este archivo:
//  1) Sesion en capsula aparte arriba a la izquierda (capsulaSesion),
//     alineada con el buscador (64 px), borde frio 1 px, clic a Usuarios.
//  2) Capsula aparte debajo del contenido con hasta 5 baldosas de
//     recientes reales (capsulaRecientes / listaRecientes, modelo
//     recientesModel, lanzamiento con trigger como la lista).
//  3) Tope de lista ajustado: cuando hay recientes, alturaMaxLista
//     baja 166 px (152 de capsula + 14 de separacion) para que el fondo
//     no baje de la linea 0.925 con la capsula nueva debajo.
// NO cambia: boton, 5 fichas en fila, aurora por ficha, velo, busqueda,
// modelos, sesion D-Bus, tiempos, marco frio, ni la geometria de
// nacimiento de la base instalada. El panel sigue siendo compartido
// debajo de la fila; el nacimiento literal desde la x de la capsula
// NO esta aqui, para no romper la lista real.
// PLASMOID NUEVO (com.leza.capsuleorbecreciente). NO toca el Orbe
// vivo, Kickoff, barras, Island, CapsuleGlass ni Zen:
// se instala AL LADO del Orbe vivo y convive con él.
// Reutiliza la base probada de la v1.0.8 (búsqueda KRunner, materiales,
// sesión D-Bus, botón cápsula) y aplica la estructura decidida
// por Luis (espec v2, 24 oct 2026): búsqueda arriba → 5 fichas fijas
// (Aplicaciones, Archivos, Recientes, Sistema, Sesión) → contenido
// que CAMBIA según la ficha y CRECE/ENCOGE con muelle a la altura
// del contenido (tope ~70% de pantalla, luego scroll interno;
// consulta vacía = colapso a búsqueda + fichas).
// FASE 1: búsqueda REAL + Sesión REAL + contenido inicial reutilizado
// de la v1.0.8 en las otras 4 fichas. Los modelos reales por
// categoría (apps por categoría, archivos, recientes con pestañas,
// sistema) son fases posteriores, NO de esta.
// Reglas de teclado: ↑↓ navegar · Intro ejecutar · Alt+1–5 directo ·
// Esc deshace capas (texto → ficha → cerrar).

PlasmoidItem {
    id: root
    Studio.InteractionResolver { id: interaction; consumer: "orbe"; reportLocal: true; reportGeneral: false }
    readonly property var interactionSpec: interaction.spec
    readonly property bool interactionMotionAllowed: Kirigami.Units.longDuration > 1
    Studio.Reader { id: orbStyle; scope:"orbe"; report:true; baseline: ({border:true,width:1.5,strength:1,edge:"Original",tint:"#101b29",fill:237/255,radiusPct:100,p1:"#40ffa6",p2:"#4dd9ff",p3:"#ff66d9"}); limits:({radiusPct:{min:0,max:100}}) }
    Studio.Reader { id: menuStyle; scope:"menu"; report:true; baseline: ({border:true,width:1,strength:1,edge:"#dceef7",tint:"#0b0e14",fill:0.97,radiusPct:"Original",p1:"#4dd8ff",p2:"#a666ff",p3:"#ff66d9"}); limits:({radiusPct:{min:0,max:100}}) }
    function tone(c,a) { let q=Qt.color(c); return Qt.rgba(q.r,q.g,q.b,a) }
    function orb(k,d){return orbStyle.patch[k] ?? d}
    function menu(k,d){return menuStyle.patch[k] ?? d}

    // Dimensiones publicadas por compactRepresentation para el nacimiento.
    property real compactButtonWidth: 220
    property real compactButtonHeight: 72

    toolTipMainText: "Orbe Creciente"
    toolTipSubText: i18n("The menu that grows with your search")

    // ---------- estado ----------
    property string aviso: ""   // diagnóstico visible: si algo falla, se lee aquí
    property string fichaActiva: ""  // "" | aplicaciones | archivos | recientes | sistema | sesion
    property var modeloActual: null  // modelo que pinta listaContenido (se actualiza explícito)
    property string tituloApps: i18n("APPLICATIONS")
    property bool appsDentroDeGrupo: false
    property var appsPilaModelos: []
    property var appsPilaTitulos: []
    property var appsVistaModelo: null  // modelo actual del árbol de Aplicaciones (appsModel o submodelo)

    // Sonda temporal: una captura de geometría por apertura.
    function medirOrbe() {
        function geometria(o) {
            return o ? {
                x: o.x, y: o.y,
                ancho: o.width, alto: o.height
            } : null
        }
        var pantallas = []
        var disponibles = Qt.application.screens
        for (var i = 0; i < disponibles.length; ++i) {
            var s = disponibles[i]
            pantallas.push({
                nombre: s.name,
                x: s.virtualX, y: s.virtualY,
                ancho: s.width, alto: s.height,
                escala: s.devicePixelRatio
            })
        }
        console.warn("ORBE_GEOMETRIA " + JSON.stringify({
            ventana: {
                visible: ventana.visible,
                x: ventana.x, y: ventana.y,
                ancho: ventana.width, alto: ventana.height
            },
            mainItem: geometria(ventana.mainItem),
            mainItemEsLienzo: ventana.mainItem === lienzo,
            lienzo: geometria(lienzo),
            pantallaDelLienzo: {
                nombre: lienzo.Screen.name,
                x: lienzo.Screen.virtualX, y: lienzo.Screen.virtualY,
                ancho: lienzo.Screen.width, alto: lienzo.Screen.height,
                escala: lienzo.Screen.devicePixelRatio
            },
            pantallas: pantallas
        }))
    }

    function abrir() {
        if (!ventana.visible) {
            cerrando = false
            ventana.visible = true
            campo.text = ""
            root.fichaActiva = ""
            root.modeloActual = null
            root.appsDentroDeGrupo = false
            root.appsPilaModelos = []
            root.appsPilaTitulos = []
            root.appsVistaModelo = appsModel
            root.tituloApps = i18n("APPLICATIONS")
            campo.forceActiveFocus()
        }
    }
    property bool cerrando: false
    // v12 PRUEBA SIN EFECTO: cierre instantaneo tambien. Antes
    // cerrar() NO era instantaneo, aunque un comentario lo decia:
    // arrancaba animRetorno (440 ms) que encogia la losa de vuelta
    // al boton, con marco blanco oculto desde el primer fotograma
    // (porque naciendo=true lo oculta) y contenido fundiendose al
    // bajar nac. Eso tambien podia leerse como parpadeo al cerrar.
    // En esta prueba, cerrar() solo oculta la ventana al instante;
    // el handler de onVisibleChanged deja todo en estado final.
    function cerrar() {
        if (!ventana.visible) return
        animNac.stop()
        animBarrido.stop()
        animRetorno.stop()
        lienzo.barriendo = false
        lienzo.naciendo = false
        lienzo.nac = 1
        lienzo.barrido = 0
        ventana.visible = false
    }
    function alternar() {
        if (ventana.visible) cerrar(); else abrir()
    }

    // Si el atajo del shell abre el popup (expanded), lo convertimos en
    // "abrir el Orbe" y cerramos el popup al instante (patrón v1.0.8).
    onExpandedChanged: {
        if (expanded) {
            abrir()
            try { root.expanded = false } catch (e) {}
        }
    }

    property string cuentaLogin: ""
    property string cuentaNombre: ""
    property string cuentaAvatar: ""
    property bool cuentaLive: false
    property int cuentaRevision: 0
    property string cuentaConsulta: ""
    property string sistemaNombre: ""
    property string ultimoSistemaTexto: i18n("System Settings")
    property string ultimoSistemaAccion: "configuracion"
    property string ultimoSistemaIcono: "preferences-system"
    property string sistemaConsulta: ""
    Plasma5Support.DataSource {
        id: sistemaSource
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            sistemaSource.disconnectSource(sourceName)
            if (sourceName !== root.sistemaConsulta) return
            const salida = String(data["stdout"] || "")
            const lineas = salida.split("\n")
            for (let i = 0; i < lineas.length; i++) {
                if (lineas[i].indexOf("PRETTY_NAME=") === 0) {
                    let valor = lineas[i].substring(12)
                    if (valor.length >= 2 && valor.charAt(0) === '"' && valor.charAt(valor.length - 1) === '"')
                        valor = valor.substring(1, valor.length - 1)
                    if (valor) root.sistemaNombre = valor
                    break
                }
            }
            if (!root.sistemaNombre) root.sistemaNombre = "Linux"
        }
    }
    function cargarSistema() {
        sistemaConsulta = "cat /etc/os-release"
        sistemaSource.connectSource(sistemaConsulta)
    }
    Plasma5Support.DataSource {
        id: cuentaSource
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            cuentaSource.disconnectSource(sourceName)
            if (sourceName !== root.cuentaConsulta) return
            const salida = String(data["stdout"] || "").trim()
            const partes = salida.split("|")
            if (partes.length >= 3 && partes[0]) {
                root.cuentaLogin = partes[0]
                root.cuentaNombre = partes[1] || partes[0]
                root.cuentaLive = partes.length >= 4 && partes[3] === "1"
                // Reiniciar la fuente antes de volver a cargarla: un URL local
                // idéntico puede conservar el texture anterior en Qt.
                const avatarNuevo = partes[2]
                root.cuentaAvatar = ""
                root.cuentaRevision++
                Qt.callLater(function() { root.cuentaAvatar = avatarNuevo })
            }
        }
    }
    function cargarCuenta() {
        const path = Qt.resolvedUrl("cuenta-capsule.sh").toString().replace(/^file:\/\//, "")
        cuentaConsulta = "sh " + path
        cuentaSource.connectSource(cuentaConsulta)
    }

    // ---------- modelos (fontanería verificada en la Fase 0, v1.0.8) ----------
    Kicker.RootModel {
        id: rootModel
        autoPopulate: false
        flat: true
        sorted: true
        showAllApps: true
        appletInterface: root
    }

    // Recientes de verdad: el tipo del plugin es RecentUsageModel
    // (con su nombre antiguo no existía y devolvía un objeto nulo).
    Kicker.RecentUsageModel {
        id: recientesModel
        favoritesModel: rootModel.favoritesModel
    }

    // Árbol de Aplicaciones (modo árbol, patrón del applet Kicker).
    // Su propio favoritesModel NO se inicializa a propósito: el grupo
    // «Favoritos» del árbol se sirve con el favoritesModel de
    // siempre (ver abrirGrupoApps), para no registrar dos veces el
    // mismo cliente de favoritos.
    Kicker.RootModel {
        id: appsModel
        autoPopulate: true
        flat: false
        sorted: true
        showAllApps: true
        showAllAppsCategorized: true
        showRecentApps: false
        showRecentDocs: false
        showRecentFolders: false
        appletInterface: root
    }

    // Lugares: el ComputerModel oficial — lugares del usuario +
    // dispositivos, plano, y lanza con el mismo trigger de familia.
    Kicker.ComputerModel {
        id: computerModel
        appletInterface: root
        favoritesModel: rootModel.favoritesModel
    }

    // Documentos: segunda instancia de recientes, solo documentos
    // (shownItems POR NOMBRE, nunca literal entero: Qt 6.12 rechaza
    // el entero con «Invalid property assignment»). RESERVADO para
    // fases posteriores (vista Documentos); en Fase 1 no se pinta.
    Kicker.RecentUsageModel {
        id: documentosModel
        favoritesModel: rootModel.favoritesModel
        shownItems: Kicker.RecentUsageModel.OnlyDocs
    }

    Kicker.RunnerModel {
        id: buscador
        favoritesModel: rootModel.favoritesModel
        mergeResults: true
        runners: ["krunner_services", "krunner_shell", "krunner_command",
            "krunner_calculator", "krunner_calculatorrunner", "krunner_baloosearch",
            "krunner_windows", "krunner_sessions", "krunner_session", "krunner_unitconverter",
            "krunner_converter", "krunner_places", "krunner_recentdocuments",
            "krunner_bookmarks", "krunner_systemsettings", "krunner_webshortcuts"]
    }

    // Contenido estático REAL (no inventado): acciones que existen
    // en KDE. Sistema y Sesión son ListModel con los mismos roles
    // que las filas kicker (display, description, decoration, accion)
    // para que el delegado único las pinte igual.
    ListModel {
        id: modeloSistema
        ListElement { display: "System Settings"; description: "System settings"; decoration: "preferences-system"; accion: "configuracion" }
        ListElement { display: "About this system"; description: "Device information"; decoration: "computer"; accion: "acercade" }
    }
    // v15: modelo de UN elemento para la baldosa 4, para que su
    // delegado sea identico al de las demas baldosas. Se actualiza
    // con setProperty cuando se abre un ajuste desde Sistema.
    ListModel {
        id: modeloTileSistema
        ListElement { display: "System Settings"; description: "System"; decoration: "preferences-system"; accion: "configuracion" }
    }
    ListModel {
        id: modeloSesion
        ListElement { display: "Settings"; description: "System settings"; decoration: "preferences-system"; accion: "configuracion" }
        ListElement { display: "Lock"; description: "Lock the screen"; decoration: "system-lock-screen"; accion: "bloquear" }
        ListElement { display: "Suspend"; description: "Suspend the device"; decoration: "system-suspend"; accion: "suspender" }
        ListElement { display: "Restart"; description: "Restart the system"; decoration: "system-reboot"; accion: "reiniciar" }
        ListElement { display: "Shut down"; description: "Shut down the device"; decoration: "system-shutdown"; accion: "apagar" }
        ListElement { display: "Log out"; description: "Request to log out of the current session"; decoration: "system-log-out"; accion: "salir" }
    }

    // ---------- navegación por fichas ----------
    function modeloDeFicha(ficha) {
        if (ficha === "aplicaciones") return root.appsVistaModelo ? root.appsVistaModelo : appsModel
        if (ficha === "archivos") return computerModel
        if (ficha === "recientes") return recientesModel
        if (ficha === "sistema") return modeloSistema
        if (ficha === "sesion") return modeloSesion
        return null
    }

    function tituloDeFicha(ficha) {
        if (ficha === "aplicaciones") return root.tituloApps
        if (ficha === "archivos") return i18n("PLACES")
        if (ficha === "recientes") return i18n("RECENT")
        if (ficha === "sistema") return i18n("SYSTEM")
        if (ficha === "sesion") return i18n("SESSION")
        return ""
    }

    function elegirFicha(ficha) {
        root.aviso = ""
        if (root.fichaActiva === ficha) {
            // Tocar la ficha activa la cierra → colapso.
            root.fichaActiva = ""
            root.modeloActual = null
        } else {
            root.fichaActiva = ficha
            if (ficha !== "aplicaciones") {
                root.appsDentroDeGrupo = false
                root.appsPilaModelos = []
                root.appsPilaTitulos = []
                root.appsVistaModelo = appsModel
                root.tituloApps = i18n("APPLICATIONS")
            }
            root.modeloActual = root.modeloDeFicha(ficha)
        }
        listaContenido.currentIndex = 0
    }

    // Navegación del árbol de Aplicaciones (reutilizada de v1.0.8):
    // grupo → submodelo (pila para volver); «← Volver» deshace.
    function abrirGrupoApps(indice, nombre) {
        const dueno = root.appsVistaModelo ? root.appsVistaModelo : appsModel
        let sub = null
        try { sub = dueno.modelForRow(indice) } catch (e) { sub = null }
        if (!sub) {
            root.aviso = "Ese grupo no trajo submodelo — haz una captura de esto"
            return
        }
        if (sub === appsModel.favoritesModel)
            sub = rootModel.favoritesModel
        root.appsPilaModelos = root.appsPilaModelos.concat([dueno])
        root.appsPilaTitulos = root.appsPilaTitulos.concat([root.tituloApps])
        root.appsVistaModelo = sub
        root.tituloApps = ("" + nombre).toUpperCase()
        root.appsDentroDeGrupo = true
        root.modeloActual = sub
        listaContenido.currentIndex = 0
    }

    function volverApps() {
        if (root.appsPilaModelos.length > 0) {
            root.appsVistaModelo = root.appsPilaModelos[root.appsPilaModelos.length - 1]
            root.tituloApps = root.appsPilaTitulos[root.appsPilaTitulos.length - 1]
            root.appsPilaModelos = root.appsPilaModelos.slice(0, root.appsPilaModelos.length - 1)
            root.appsPilaTitulos = root.appsPilaTitulos.slice(0, root.appsPilaTitulos.length - 1)
            root.appsDentroDeGrupo = root.appsPilaModelos.length > 0
            root.modeloActual = root.appsVistaModelo
            listaContenido.currentIndex = 0
        } else {
            root.elegirFicha("aplicaciones")
        }
    }

    // Lanzamiento verificado (receta del código de KDE): los modelos kicker
    // lanzan con trigger(indice, "", null) sobre el modelo DUEÑO de la fila,
    // y la llamada devuelve true solo si la fila era lanzable. El Orbe se
    // cierra únicamente con true; con false o excepción se queda abierto y
    // el porqué queda escrito en el aviso de la interfaz.
    function lanzarDesde(modelo, indice) {
        root.aviso = ""
        try {
            if (modelo.trigger(indice, "", null))
                cerrar()
            else
                root.aviso = "Esa fila no se puede lanzar (¿cabecera o separador?) — haz una captura de esto"
        } catch (e) {
            root.aviso = "No pude lanzar eso (" + e.toString().slice(0, 90) + ") — haz una captura de esto"
        }
    }

    // Fila visible actual (para teclado): el delegado de currentIndex
    // expone esGrupo/accionFila/textoFila; si aún no hay delegado,
    // se intenta como fila normal y el aviso explicará el fallo.
    function lanzarActual() {
        const it = listaContenido.currentItem
        if (it)
            root.lanzarFila(listaContenido.currentIndex, it.esGrupo, it.accionFila, it.textoFila)
        else if (listaContenido.count > 0)
            root.lanzarFila(listaContenido.currentIndex, false, "", "")
    }
    // Lanzamiento de la fila visible (resultados o ficha).
    function lanzarFila(indice, esGrupo, accion, nombre) {
        if (accion !== "") {
            root.ejecutarAccion(accion)
            return
        }
        if (campo.text.length > 0) {
            root.lanzarDesde(listaContenido.model, indice)
            return
        }
        if (root.fichaActiva === "aplicaciones" && esGrupo) {
            root.abrirGrupoApps(indice, nombre)
            return
        }
        root.lanzarDesde(listaContenido.model, indice)
    }

    // ---------- ejecutor (sesión y lanzamientos estáticos) ----------
    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            exec.disconnectSource(sourceName)
        }
    }

    function ejecutarAccion(accion) {
        if (accion === "cerrar") {
            cerrar()
            return
        }
        root.accionSesion(accion)
    }

    readonly property var accesosIniciales: [
        { id: "org.kde.kcalc.desktop", nombre: "Calc", icono: "accessories-calculator" },
        { id: "org.kde.kate.desktop", nombre: "Kate", icono: "kate" },
        { id: "btop.desktop", nombre: "btop", icono: "utilities-system-monitor" },
        { id: "libreoffice-startcenter.desktop", nombre: "Office", icono: "libreoffice-writer" }
    ]
    readonly property var accesosConfigurados: [
        Plasmoid.configuration.accesoRapido1, Plasmoid.configuration.accesoRapido2,
        Plasmoid.configuration.accesoRapido3, Plasmoid.configuration.accesoRapido4
    ]
    function guardarAcceso(posicion, id, restaurar) {
        const catalogo = accesoCatalogo.item
        if (!(posicion >= 0 && posicion < 4)
                || (id && !restaurar && (!catalogo || !catalogo.porId[id])))
            return false
        if (posicion === 0) Plasmoid.configuration.accesoRapido1 = id
        if (posicion === 1) Plasmoid.configuration.accesoRapido2 = id
        if (posicion === 2) Plasmoid.configuration.accesoRapido3 = id
        if (posicion === 3) Plasmoid.configuration.accesoRapido4 = id
        editorAccesos.close()
        return true
    }
    function editarAcceso(posicion) {
        editorAccesos.posicion = posicion
        editorAccesos.open()
    }
    function activarAcceso(posicion, id) {
        const catalogo = accesoCatalogo.item
        if (catalogo && catalogo.porId[id]) {
            if (catalogo.lanzar(id))
                cerrar()
            else
                root.aviso = i18n("Could not open this shortcut's application.")
        } else {
            editarAcceso(posicion)
        }
    }
    Loader {
        id: accesoCatalogo
        active: false
        sourceComponent: CatalogoAccesos { interfaz: root }
    }

    function accionSesion(accion) {
        cerrar()
        if (accion === "bloquear")
            exec.connectSource("qdbus6 org.kde.screensaver /ScreenSaver lock")
        else if (accion === "suspender")
            exec.connectSource("loginctl suspend")
        else if (accion === "salir")
            exec.connectSource("qdbus6 org.kde.LogoutPrompt /LogoutPrompt promptLogout")
        else if (accion === "reiniciar")
            exec.connectSource("qdbus6 org.kde.LogoutPrompt /LogoutPrompt promptReboot")
        else if (accion === "apagar")
            exec.connectSource("qdbus6 org.kde.LogoutPrompt /LogoutPrompt promptShutDown")
        else if (accion === "usuarios")
            exec.connectSource("systemsettings kcm_users")
        else if (accion === "configuracion")
            exec.connectSource("systemsettings")
        else if (accion === "acercade")
            exec.connectSource("kinfocenter")
    }

    Component.onCompleted: {
        // Cliente propio de favoritos del PAQUETE NUEVO (patrón del
        // applet Kicker): así el Orbe Creciente guarda y lee SU lista,
        // sin pisar la de Kickoff ni la del Orbe vivo.
        try {
            rootModel.favoritesModel.initForClient("com.leza.capsuleorbecreciente.favorites.instance-" + Plasmoid.id)
        } catch (e) {
            root.aviso = "Favoritos sin inicializar (" + e.toString().slice(0, 90) + ")"
        }
        root.appsVistaModelo = appsModel
    }

    // ---------- representación compacta: el botón del panel ----------
    // CÁPSULA SIN BORDE (2.0.8): el botón del centro vuelve a ser
    // cápsula — pero SIN borde blanco en el dibujo propio del widget.
    // (El marco blanco que se veía alrededor del botón lo impone
    // Panel Colorizer, no este dibujo: para que se vaya hay que
    // marcar el Orbe Creciente en Panel Colorizer → Blacklist
    // widgets, como se explica en el LEEME. Sin ese paso, el botón
    // nuevo seguirá llevando ese marco impuesto.)
    // Contenido legible y sin pixelado (lecciones de la 2.0.5): la
    // C va como PNG prerenderizado a alta resolución (aurora sobre
    // transparente, smooth:true + mipmap:true) y "apsule" va como
    // Text QML real (DejaVu Sans, blanco, negrita) — NUNCA texto
    // dentro de un SVG (eso fue lo que se pixeló en 2.0.5). SIN la
    // línea fina (a este tamaño era ruido de 1 px). La constelación
    // de partículas queda fuera. El clic abre el popup exactamente
    // como antes (root.alternar()).

    compactRepresentation: Item {
        id: botonOrbe
        Layout.minimumWidth: 36
        Layout.minimumHeight: 36
        // Tamaño ajustable en UN número (bajarlo si queda grande):
        //   factorTamano 1.50 -> contenido ≈ altura del panel × 1.50
        property real factorTamano: 1.50
        Binding { target: root; property: "compactButtonWidth"; value: capsula.width }
        Binding { target: root; property: "compactButtonHeight"; value: capsula.height }
        // Ancho que pide al panel: el de la cápsula (contenido +
        // padding), no un ancho fijo arbitrario.
        Layout.preferredWidth: capsula.width

        Item {
            id: capsula
            height: botonOrbe.height * botonOrbe.factorTamano
            width: filaContenido.implicitWidth + 28
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: zonaBoton.pressed ? 0.82 : 1.0
            Canvas {
                anchors.fill: parent
                id: studioOrbCanvas
                Connections { target: orbStyle; function onPatchChanged(){studioOrbCanvas.requestPaint()} }
                onVisibleChanged: if (visible) requestPaint()
                onWidthChanged: if (visible) requestPaint()
                onHeightChanged: if (visible) requestPaint()
                onPaint: {
                    var c = getContext('2d'), w = width, h = height
                    if (w < 2 || h < 2) return
                    var r = Math.min(w / 2, h / 2) * root.orb("radiusPct",100)/100
                    c.globalAlpha = 1
                    c.clearRect(0, 0, w, h)
                    c.beginPath(); c.moveTo(r, 0.5); c.lineTo(w-r, 0.5)
                    c.quadraticCurveTo(w-0.5, 0.5, w-0.5, r); c.lineTo(w-0.5, h-r)
                    c.quadraticCurveTo(w-0.5, h-0.5, w-r, h-0.5); c.lineTo(r, h-0.5)
                    c.quadraticCurveTo(0.5, h-0.5, 0.5, h-r); c.lineTo(0.5, r)
                    c.quadraticCurveTo(0.5, 0.5, r, 0.5); c.closePath()
                    c.save()
                    c.clip()
                    c.fillStyle = root.tone(root.orb("tint","#101b29"), root.orb("fill",237/255))
                    c.fillRect(0, 0, w, h)
                    c.restore()

                    var edgeLW = root.orb("border",true) ? root.orb("width",1.5) : 0
                    var siX = 1.25, siY = 0.90
                    c.beginPath(); c.moveTo(r, siY); c.lineTo(w-r, siY)
                    c.quadraticCurveTo(w-siX, siY, w-siX, r); c.lineTo(w-siX, h-r)
                    c.quadraticCurveTo(w-siX, h-siY, w-r, h-siY); c.lineTo(r, h-siY)
                    c.quadraticCurveTo(siX, h-siY, siX, h-r); c.lineTo(siX, r)
                    c.quadraticCurveTo(siX, siY, r, siY); c.closePath()
                    var edgeGradient = c.createLinearGradient(0, 0, w, 0)
                    edgeGradient.addColorStop(0, root.orb("edge",root.orb("p1","#40ffa6")))
                    edgeGradient.addColorStop(0.5, root.orb("edge",root.orb("p2","#4dd9ff")))
                    edgeGradient.addColorStop(1, root.orb("edge",root.orb("p3","#ff66d9")))
                    c.strokeStyle = edgeGradient
                    c.globalAlpha = 0.65 * root.orb("strength",1)
                    if(edgeLW>0){c.lineWidth = edgeLW; c.stroke()}
                }
            }
            Row {
                id: filaContenido
                visible: false
                anchors.centerIn: parent
                spacing: 2
                Item {
                    height: capsula.height - 16
                    width: height
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: "urviOS"
                    color: "white"
                    font.family: "DejaVu Sans"
                    font.bold: true
                    font.pixelSize: Math.round(capsula.height * 0.40)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Item {
                anchors.centerIn: parent
                width: nombre.x + nombre.implicitWidth
                height: capsula.height
                Image {
                    id: onda
                    anchors.verticalCenter: parent.verticalCenter
                    height: Math.round(capsula.height * 0.62)
                    width: Math.round(height * 574 / 250)
                    source: "../images/aurvios-a-de-luz.svg"
                    sourceSize.width: width * 3
                    smooth: true
                }
                Text {
                    id: nombre
                    x: Math.round(onda.width * 0.53)
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: -Math.round(capsula.height * 0.045)
                    text: "urviOS"
                    font.family: "Noto Sans"
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.round(capsula.height * 0.395)
                    color: "#e4f2ff"
                }
            }
        }
        MouseArea {
            id: zonaBoton
            anchors.fill: capsula
            onClicked: root.alternar()
        }
    }

    // ---------- representación completa (respaldo / ruta del atajo) ----------
    // Lección de la casa: definir SIEMPRE ambas representaciones — sin
    // fullRepresentation, un plasmoid sin ella muestra su compacta vacía.
    // Aquí es una tarjeta funcional: abre la cortina (el Orbe de verdad).
    fullRepresentation: Item {
        Layout.minimumWidth: 300
        Layout.minimumHeight: 120
        Layout.preferredWidth: 300
        Layout.preferredHeight: 120
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: "#07090f"
            border.width: 1.5
            border.color: "#2b4a5e"
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 8
                Text {
                    text: "Orbe Creciente"
                    color: "#EAF7FF"; font.pixelSize: 15; font.bold: true
                    Layout.alignment: Qt.AlignHCenter
                }
                Text {
                    text: i18n("Orbe opens as a curtain, not a popup.")
                    color: "#93a7bc"; font.pixelSize: 11
                    Layout.alignment: Qt.AlignHCenter
                }
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 150
                    Layout.preferredHeight: 30
                    radius: 15
                    color: "#0B0E14"
                    border.width: 1
                    border.color: "#4DD8FF"
                    Text {
                        anchors.centerIn: parent
                        text: i18n("Open Orbe")
                        color: "#EAF7FF"; font.pixelSize: 12
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.abrir()
                    }
                }
            }
        }
    }

    // ---------- la cortina ----------
    PlasmaCore.Dialog {
        id: ventana
        visible: false
        type: PlasmaCore.Dialog.Normal
        location: PlasmaCore.Types.Floating
        flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        backgroundHints: PlasmaCore.Types.NoBackground
        readonly property rect area: Plasmoid.containment.availableScreenRect
        readonly property rect salida: Plasmoid.containment.screenGeometry
        x: salida.x + area.x
        y: salida.y + area.y

        onVisibleChanged: {
            if (visible) {
                root.cerrando = false
                accesoCatalogo.active = true
                root.cargarCuenta()
                root.cargarSistema()
                campo.text = ""
                campo.forceActiveFocus()
                try { ventana.requestActivate() } catch (e) {}
                // v12 PRUEBA SIN EFECTO: sin crecimiento, sin barrido,
                // sin fundidos. El Orbe aparece directo en su sitio
                // final, con velo de fichas en su valor final.
                veloFichas.opacity = 0.25
                secuenciaVelo.stop()
                animNac.stop()
                animBarrido.stop()
                lienzo.nac = 1
                lienzo.barrido = 0
                lienzo.barriendo = false
                lienzo.naciendo = false
                Qt.callLater(root.medirOrbe)
            } else {
                editorAccesos.close()
                secuenciaVelo.stop()
                veloFichas.opacity = 0
                // Cierre instantáneo, sin animación de regreso.
                animNac.stop()
                animBarrido.stop()
                lienzo.naciendo = false
                lienzo.barriendo = false
                lienzo.nac = 1
                lienzo.barrido = 0
            }
        }

        Item {
            id: lienzo
            width: ventana.area.width
            height: ventana.area.height

            Controls.Popup {
                id: editorAccesos
                objectName: "editor-acceso-rapido"
                property int posicion: 0
                parent: lienzo
                anchors.centerIn: parent
                width: Math.min(parent.width - 24, 380)
                height: Math.min(parent.height - 24, 370)
                padding: 14
                modal: true
                focus: true
                closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
                onOpened: {
                    filtroAccesos.clear()
                    filtroAccesos.forceActiveFocus()
                }
                background: Rectangle {
                    color: "#171e2a"; radius: 14
                    border.color: "#6679a2"
                }
                contentItem: ColumnLayout {
                    spacing: 8
                    Text {
                        text: i18n("Edit quick access ") + (editorAccesos.posicion + 1)
                        color: "#eaf7ff"; font.bold: true; font.pixelSize: 15
                    }
                    Controls.TextField {
                        id: filtroAccesos
                        objectName: "filtro-accesos"
                        Layout.fillWidth: true
                        placeholderText: i18n("Search installed applications")
                        Accessible.name: placeholderText
                        Keys.onDownPressed: if (listaAccesos.count > 0) {
                            listaAccesos.currentIndex = 0
                            listaAccesos.forceActiveFocus()
                        }
                    }
                    ListView {
                        id: listaAccesos
                        objectName: "lista-accesos"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: {
                            const filtro = filtroAccesos.text.trim().toLocaleLowerCase()
                            return accesoCatalogo.item ? accesoCatalogo.item.entradas.filter(a =>
                                !filtro || (a.nombre + " " + a.detalle).toLocaleLowerCase().includes(filtro)) : []
                        }
                        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
                        delegate: Controls.ItemDelegate {
                            required property var modelData
                            width: listaAccesos.width - 8
                            text: modelData.nombre
                            icon.name: modelData.icono
                            onClicked: root.guardarAcceso(editorAccesos.posicion, modelData.id, false)
                        }
                        Keys.onReturnPressed: if (currentItem) currentItem.clicked()
                        Keys.onEnterPressed: if (currentItem) currentItem.clicked()
                        Text {
                            anchors.centerIn: parent
                            visible: listaAccesos.count === 0
                            text: accesoCatalogo.item && accesoCatalogo.item.entradas.length
                                  ? i18n("No matches") : i18n("No applications available")
                            color: "#bac9de"
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Controls.Button {
                            text: i18n("Remove")
                            enabled: Boolean(root.accesosConfigurados[editorAccesos.posicion])
                            onClicked: root.guardarAcceso(editorAccesos.posicion, "", false)
                        }
                        Controls.Button {
                            text: i18n("Restore")
                            onClicked: root.guardarAcceso(editorAccesos.posicion, root.accesosIniciales[editorAccesos.posicion].id, true)
                        }
                        Item { Layout.fillWidth: true }
                        Controls.Button { text: i18n("Cancel"); onClicked: editorAccesos.close() }
                    }
                }
            }

            // Nacimiento (2.0.12, Morph solo movimiento, SIN efectos
            // luminosos): al abrir, la losa nace desde el rectángulo
            // del botón (abajo, centrado, tamaño de la cápsula) y
            // sube transformándose hasta su rectángulo final, en
            // 160 ms con OutCubic (v11, antes 250 ms; la curva del prototipo, sin
            // rebote: el muelle OutBack NO se usa para el nacimiento).
            // La subida es TODO JUNTO: interior oscuro + borde aurora
            // VIVO (alfas 1.0) juntos durante toda la subida, sin
            // fundidos parciales en el camino. Al llegar, un barrido
            // rápido (~250 ms) dibuja la línea blanca recorriendo el
            // perímetro desde abajo; ese barrido ES la transición del
            // borde (durante él, las alfas aurora pasan de 1.0 a las
            // tenues finales). El marco blanco NO aparece por opacidad.
            // nac: 0 = botón, 1 = posición final. nacBorde: 0 hasta
            // 0.67 y 0→1 en el último tercio: SOLO ahí aparece el
            // contenido (la queja era del cuerpo y del borde, no del
            // contenido). barrido: 0→1 durante el barrido del borde.
            // En reposo (naciendo=false) cada binding vale exactamente
            // lo mismo que en 2.0.11.
            property real nac: 1
            property real barrido: 0
            property bool naciendo: false
            property bool barriendo: false
            // El contenido entra únicamente cuando la superficie ya está quieta.
            // v11: el contenido entra durante la subida, no solo al final.
            // Sin barrido: 0 hasta la mitad de la subida, 0->0.60 en la
            // segunda mitad. Con barrido: 0.60->1.00 en el primer 80% del
            // barrido. Continuo en la transicion subida->barrido (0.60).
            readonly property real nacBorde: lienzo.barriendo ? Math.min(1, 0.6 + 0.4 * (barrido / 0.80)) : Math.max(0, Math.min(0.6, (nac - 0.5) * 1.2))
            readonly property real btnW: root.compactButtonWidth
            readonly property real btnH: root.compactButtonHeight
            readonly property real btnX: (lienzo.width - btnW) / 2
            readonly property real btnY: lienzo.height - btnH
            readonly property real finX: pila.x - 20
            readonly property real finY: pila.y - 20
            readonly property real finW: pila.width + 40
            readonly property real finH: pila.height + 40
            NumberAnimation on nac {
                id: animNac
                from: 0
                to: 1
                duration: 160
                easing.type: Easing.OutCubic
                onStopped: { if (lienzo.naciendo && lienzo.nac >= 0.999) { lienzo.barriendo = true; animBarrido.start() } }
            }
            NumberAnimation {
                id: animRetorno
                target: lienzo
                property: "nac"
                to: 0
                duration: 440
                easing.type: Easing.InOutCubic
                onStopped: {
                    if (root.cerrando && lienzo.nac <= 0.001) {
                        ventana.visible = false
                        root.cerrando = false
                    }
                }
            }
            NumberAnimation on barrido {
                id: animBarrido
                from: 0
                to: 1
                duration: 120
                easing.type: Easing.InOutSine
                onStopped: { if (lienzo.barrido >= 0.999) { lienzo.barriendo = false; lienzo.naciendo = false } }
            }

            // Tope de la lista: el cuerpo entero (búsqueda + fichas +
            // contenido + aire de la losa) no pasa del 92.5% del alto
            // (PASO VISIBLE hacia alinear el fondo del Orbe con la
            // línea inferior de las ventanas abiertas del usuario:
            // Luis pidió "subelo hasta que al abrir quede en línea
            // con las ventanas"; la línea exacta queda pendiente de
            // una captura con una ventana abierta, así que 0.925 es
            // un paso visible, no la medida exacta: si queda por
            // encima o por debajo de esa línea, se ajusta en el
            // siguiente paso). Más allá del tope, la lista hace
            // scroll interno. Con la columna naciendo al 61.1%,
            // el cuerpo queda un poco más alto que en 2.0.7 (más
            // sitio para la lista, el scroll entra más tarde).
            // Fórmula: Screen.height × 0.925 − arranque − alturaFija.
            readonly property int alturaFija: 64 + 14 + 40 + 14 + 40
            readonly property int alturaMaxLista: Math.max(0, Math.min(Math.max(120, lienzo.height * 0.314 - alturaFija), lienzo.height - 44 - alturaFija - (recientesModel.count > 0 ? 198 : 0)))

            // velo
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(2/255, 3/255, 7/255, 0.78)
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.cerrar()
                }
            }

            // Marco blanco canónico de Capsule (#FFF3FA, 2 px) alrededor
            // de la losa: declarado ANTES que la losa para quedar detrás.
            // Anclado a la losa con margen -2 (2 px mayor por lado) y radio
            // 38 (= 36 + 2, esquinas concéntricas): solo asoma el anillo
            // blanco por fuera del filo aurora de 1 px, que queda intacto.
            // Opaco (sin alfa): el canónico de klassy.outline-active. El
            // marco sigue la altura animada con muelle porque está
            // anclado a la losa, no a la pila. Sin MouseArea: no roba clics.
            // 2.0.12: durante el nacimiento está OCULTO (no aparece por
            // opacidad); su aparición es el barrido que dibuja la línea.
            // Al terminar el barrido, este marco estático toma el relevo
            // (misma línea, mismo sitio) y el Canvas del barrido se oculta.
            Rectangle {
                id: marcoBlanco
                anchors.fill: losa
                anchors.margins: -2
                radius: menuStyle.patch.radiusPct!==undefined ? losa.radius + (losa.radius>0?2:0) : lienzo.naciendo ? losa.radius + 2 : 38
                visible: !lienzo.naciendo
                color: "transparent"
                border.width: root.menu("border",true) ? root.menu("width",1) : 0
                border.pixelAligned: menuStyle.patch.width===undefined
                border.color: root.tone(root.menu("edge","#DCEEF7"),root.menu("strength",1))
                antialiasing: true
            }

            // losa de fondo de la columna (patrón v1.0.8): filo aurora
            // tenue (~0,30 alfa) + cuerpo #0B0E14 al 97%. Su altura
            // sigue a la pila con la misma curva de muelle, para que
            // la losa crezca CON el contenido y no de un salto.
            // Nacimiento (2.0.12): durante naciendo, su geometría
            // interpola desde el botón (ver nac en lienzo); en reposo
            // es pila + 40, idéntica a 2.0.11. El Behavior on height
            // se desactiva durante el nacimiento (enabled) para que
            // el muelle no pelee con la animación de nac; al terminar
            // (tras el barrido) se reactiva y el crecimiento con la
            // búsqueda sigue con su muelle intacto. Durante TODA la
            // subida el borde aurora es vivo (alfas 1.0); solo durante
            // el barrido funde a las tenues finales.
            Rectangle {
                id: losa
                x: lienzo.naciendo ? lienzo.btnX + (lienzo.finX - lienzo.btnX) * lienzo.nac : lienzo.finX
                y: lienzo.naciendo ? lienzo.btnY + (lienzo.finY - lienzo.btnY) * lienzo.nac : lienzo.finY
                width: lienzo.naciendo ? lienzo.btnW + (lienzo.finW - lienzo.btnW) * lienzo.nac : lienzo.finW
                height: lienzo.naciendo ? lienzo.btnH + (lienzo.finH - lienzo.btnH) * lienzo.nac : lienzo.finH
                Behavior on height { enabled: !lienzo.naciendo; NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.15 } }
                radius: menuStyle.patch.radiusPct!==undefined ? Math.min(Math.min(width,height)/2,(lienzo.naciendo ? (Math.min(lienzo.btnW,lienzo.btnH)/2 + (Math.min(lienzo.finW/2,lienzo.finH/2,40+Math.sqrt(800)) - Math.min(lienzo.btnW,lienzo.btnH)/2) * lienzo.nac) : Math.min(lienzo.finW/2,lienzo.finH/2,40+Math.sqrt(800))) * menuStyle.patch.radiusPct/100) : lienzo.naciendo ? (lienzo.btnH / 2 + (36 - lienzo.btnH / 2) * lienzo.nac) : 36
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: (!root.menu("border",true) || root.menu("width",1)<=0) ? "transparent" : lienzo.naciendo ? root.tone(root.menu("p1","#4dd8ff"), lienzo.barriendo ? 1.0 - 0.70 * lienzo.barrido : 1.0) : root.tone(root.menu("p1","#4dd8ff"), 0.30) }
                    GradientStop { position: 0.5; color: (!root.menu("border",true) || root.menu("width",1)<=0) ? "transparent" : lienzo.naciendo ? root.tone(root.menu("p2","#a666ff"), lienzo.barriendo ? 1.0 - 0.70 * lienzo.barrido : 1.0) : root.tone(root.menu("p2","#a666ff"), 0.30) }
                    GradientStop { position: 1.0; color: (!root.menu("border",true) || root.menu("width",1)<=0) ? "transparent" : lienzo.naciendo ? root.tone(root.menu("p3","#ff66d9"), lienzo.barriendo ? 1.0 - 0.74 * lienzo.barrido : 1.0) : root.tone(root.menu("p3","#ff66d9"), 0.26) }
                }
                Rectangle {
                    anchors.fill: parent
                    readonly property real insetWidth: menuStyle.patch.width>0 && menuStyle.patch.width<1 ? menuStyle.patch.width : 1
                    anchors.margins: insetWidth
                    radius: insetWidth!==1 ? Math.max(0,losa.radius-insetWidth) : menuStyle.patch.radiusPct!==undefined ? Math.max(0,losa.radius-1) : lienzo.naciendo ? Math.max(0, losa.radius - 1) : 35
                    color: root.tone(root.menu("tint","#0b0e14"),root.menu("fill",0.97))
                }
            }

            // Barrido del borde (2.0.12): al llegar, la línea blanca
            // se DIBUJA recorriendo el perímetro desde abajo (el punto
            // de nacimiento, donde está el botón) hasta cerrarlo, en
            // ~250 ms. No es un fundido por opacidad: el trazo se
            // revela progresivamente con lineDash (el guion visible
            // crece desde el punto inicial). Al terminar, el marcoBlanco
            // estático toma el relevo (misma línea, mismo sitio) y
            // este Canvas se oculta. No es un efecto luminoso: es la
            // línea blanca del diseño, dibujada, sin halos ni sombras.
            Canvas {
                id: barridoBorde
                Connections { target: menuStyle; function onPatchChanged(){barridoBorde.requestPaint()} }
                anchors.fill: losa
                anchors.margins: -2
                visible: lienzo.barriendo
                property real progreso: lienzo.barrido
                onProgresoChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    var x0 = 1, y0 = 1
                    var w = width - 2, h = height - 2, r = menuStyle.patch.radiusPct!==undefined?Math.max(0.01,Math.min(w/2,h/2,losa.radius+1)):37
                    var P = 2 * (w + h) - 8 * r + 2 * Math.PI * r
                    ctx.beginPath()
                    ctx.moveTo(width / 2, y0 + h)
                    ctx.lineTo(x0 + w - r, y0 + h)
                    ctx.arc(x0 + w - r, y0 + h - r, r, Math.PI / 2, 0, true)
                    ctx.lineTo(x0 + w, y0 + r)
                    ctx.arc(x0 + w - r, y0 + r, r, 0, -Math.PI / 2, true)
                    ctx.lineTo(x0 + r, y0)
                    ctx.arc(x0 + r, y0 + r, r, -Math.PI / 2, -Math.PI, true)
                    ctx.lineTo(x0, y0 + h - r)
                    ctx.arc(x0 + r, y0 + h - r, r, Math.PI, Math.PI / 2, true)
                    ctx.lineTo(width / 2, y0 + h)
                    ctx.closePath()
                    ctx.strokeStyle = root.tone(root.menu("edge","#DCEEF7"),root.menu("strength",1))
                    ctx.lineWidth = root.menu("border",true) ? root.menu("width",1) : 0
                    if (!root.menu("border",true) || root.menu("width",1) <= 0) return
                    ctx.lineJoin = "round"
                    ctx.setLineDash([Math.max(0.001, P * progreso), P + 10])
                    ctx.lineDashOffset = 0
                    ctx.stroke()
                }
            }

            // ===== la pila =====
            Column {
                id: pila
                width: Math.min(Math.max(0, lienzo.width - 48), Math.max(720, Math.min(1150, lienzo.width * 0.44)))
                anchors.horizontalCenter: parent.horizontalCenter
                // Contenido (v11): aparece durante la segunda mitad de
                // la subida (opacidad 0→0.60 con nacBorde) y completa
                // durante el barrido (0.60→1.00), no solo al final.
                opacity: root.cerrando ? Math.max(0, Math.min(1, (lienzo.nac - 0.72) / 0.28)) : (lienzo.naciendo ? lienzo.nacBorde : 1)
                // Columna bajo A LIVING DESKTOP (botón cápsula v1):
                // el arranque cae al 61.1% del alto; el borde VISIBLE
                // queda ≈0.626 (el texto termina ≈0.621: hueco 0.005,
                // pegado sin taparlo). Medido en la captura del
                // usuario: con arranque 0.625 el borde visible
                // quedaba en 0.640 (visible = arranque + 0.015), así
                // que el arranque nuevo 0.611 deja el borde visible
                // en 0.626. El crecimiento sigue hacia abajo desde
                // la búsqueda (anclaje superior).
                y: Math.max(22, Math.min(lienzo.height * 0.611, lienzo.height - height - 22))
                spacing: 14

                // ----- fila superior: sesión en cápsula aparte + búsqueda (prototipo 30 oct) -----
                // Luis eligió esta opción (ni encabezado en Sesión, ni
                // cápsula permanente, ni pie): el bloque de usuario va
                // en la línea superior GLOBAL, visible en todas las
                // fichas; la ficha Sesión conserva sus 6 acciones.
                // Avatar con inicial + texto FIJO (no dinámico): no hay
                // mecanismo QML fiable para la foto del usuario en
                // Plasma 6 sin código nativo; máquina monousuario.
                RowLayout {
                    id: filaSuperior
                    width: parent.width
                    height: 84
                    spacing: 14
                    // PROTOTIPO (30 oct): la sesion sale del bloque plano y va en
                    // una CAPSULA PEGADA APARTE, arriba a la izquierda, alineada
                    // con el buscador. v8: la capsula desaparece, el avatar
                    // queda solo, 76 px, en la misma posicion, con nombre
                    // y sistema operativo al lado. El clic sigue abriendo
                    // Usuarios, como antes.
                    // v8: avatar FUERA de capsula, en la misma posicion
                    // (primer elemento de la fila superior, arriba a la
                    // izquierda). Sin rectangulo de fondo ni borde de
                    // pildora: solo el circulo del avatar, mas grande,
                    // con nombre y sistema operativo al lado, sobre el
                    // vidrio oscuro de la losa (que ya es oscuro al 97%).
                    Item {
                        id: bloqueSesion
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: sesionInterior.width
                        Layout.preferredHeight: 76
                        RowLayout {
                            id: sesionInterior
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            spacing: 12
                            Item {
                                Layout.preferredWidth: 76
                                Layout.preferredHeight: 76
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 38
                                    color: "#141c26"
                                    border.width: 1.3
                                    border.color: "#d2e2ec"
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !fotoCuenta.visible && !marcaCuenta.visible
                                        text: (root.cuentaNombre || root.cuentaLogin || "?").charAt(0).toUpperCase()
                                        color: "#eaf4f9"
                                        font.pixelSize: 30
                                        font.bold: true
                                    }
                                    Image {
                                        id: marcaCuenta
                                        anchors.centerIn: parent
                                        width: 64; height: 48
                                        source: root.cuentaLive ? Qt.resolvedUrl("../images/aurvios-a-de-luz.svg") : ""
                                        visible: root.cuentaLive && status === Image.Ready
                                        fillMode: Image.PreserveAspectFit
                                        sourceSize.width: 144
                                        sourceSize.height: 144
                                        smooth: true
                                    }
                                    Image {
                                        id: fotoCuenta
                                        anchors.fill: parent
                                        anchors.margins: 3
                                        source: root.cuentaAvatar
                                        cache: false
                                        asynchronous: false
                                        visible: !root.cuentaLive && status === Image.Ready
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize: Qt.size(256, 256)
                                        layer.enabled: true
                                        layer.effect: OpacityMask {
                                            maskSource: Rectangle { width: fotoCuenta.width; height: fotoCuenta.height; radius: width / 2 }
                                        }
                                    }
                                }
                            }
                            ColumnLayout {
                                spacing: 1
                                Text {
                                    text: root.cuentaNombre || root.cuentaLogin || i18n("Account")
                                    color: "#EAF7FF"
                                    font.pixelSize: 16
                                    font.bold: true
                                }
                                Text {
                                    text: root.sistemaNombre || "Linux"
                                    color: "#8A93A6"
                                    font.pixelSize: 12
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.ejecutarAccion("usuarios")
                        }
                    }
                Rectangle {
                    id: orbeBar
                    Layout.fillWidth: true
                    Layout.minimumWidth: 300
                    height: 64
                    radius: 32
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#40FFA6" }
                        GradientStop { position: 0.35; color: "#4DD8FF" }
                        GradientStop { position: 0.7; color: "#A666FF" }
                        GradientStop { position: 1.0; color: "#FF66D9" }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1.5
                        radius: 31
                        color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 20
                            spacing: 12

                            Item {
                                id: nucleo
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 42
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 39; height: 39; radius: 19.5
                                    color: "#121a23"
                                    border.width: 1.3
                                    border.color: "#c8dae5"
                                }
                                Image {
                                    anchors.centerIn: parent
                                    width: 34; height: 28
                                    source: Qt.resolvedUrl("../images/aurvios-a-de-luz.svg")
                                    fillMode: Image.PreserveAspectFit
                                    sourceSize.width: 96
                                    sourceSize.height: 96
                                    smooth: true
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    text: i18n("Search apps, files, actions…")
                                    color: "#5f748c"
                                    font.pixelSize: 17
                                    visible: campo.text.length === 0
                                }
                                TextInput {
                                    id: campo
                                    anchors.fill: parent
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: "#EAF7FF"
                                    font.pixelSize: 19
                                    selectByMouse: true
                                    onTextChanged: {
                                        debounce.stop()
                                        debounce.start()
                                    }
                                    Keys.onReturnPressed: {
                                        if (listaContenido.count > 0)
                                            root.lanzarActual()
                                    }
                                    // Esc deshace capas: texto → ficha → cerrar.
                                    Keys.onEscapePressed: {
                                        if (campo.text.length > 0) {
                                            campo.text = ""
                                        } else if (root.fichaActiva !== "") {
                                            root.fichaActiva = ""
                                            root.modeloActual = null
                                        } else {
                                            root.cerrar()
                                        }
                                    }
                                    Keys.onPressed: (event) => {
                                        if (event.key === Qt.Key_Down) {
                                            listaContenido.currentIndex = Math.min(listaContenido.count - 1, listaContenido.currentIndex + 1)
                                            event.accepted = true
                                        } else if (event.key === Qt.Key_Up) {
                                            listaContenido.currentIndex = Math.max(0, listaContenido.currentIndex - 1)
                                            event.accepted = true
                                        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_5 && (event.modifiers & Qt.AltModifier)) {
                                            const n = event.key - Qt.Key_1
                                            if (n < listaContenido.count) {
                                                listaContenido.currentIndex = n
                                                root.lanzarActual()
                                                event.accepted = true
                                            }
                                        }
                                    }
                                }
                                Timer {
                                    id: debounce
                                    interval: 110
                                    repeat: false
                                    onTriggered: {
                                        if (campo.text.length > 0) {
                                            buscador.query = campo.text
                                            // El modelo de resultados se sirve cuando el
                                            // submodelo fusionado exista; si aún no hay
                                            // resultados, la lista queda vacía (como v1.0.8).
                                            root.modeloActual = buscador.count ? buscador.modelForRow(0) : null
                                        } else {
                                            root.modeloActual = root.fichaActiva === "" ? null : root.modeloDeFicha(root.fichaActiva)
                                        }
                                        listaContenido.currentIndex = 0
                                    }
                                }
                            }

                            Text {
                                text: "esc"
                                color: "#7e93a9"
                                font.pixelSize: 12
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: -5
                                    radius: 6
                                    color: "transparent"
                                    border.width: 1
                                    border.color: "#3a4a5e"
                                    z: -1
                                }
                            }
                        }
                    }
                }

                }

                // ----- hilo aurora + pulso al crecer -----
                Item {
                    width: parent.width - 60
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 3
                    Rectangle {
                        anchors.fill: parent
                        radius: 1.5
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#40FFA6" }
                            GradientStop { position: 0.35; color: "#4DD8FF" }
                            GradientStop { position: 0.7; color: "#A666FF" }
                            GradientStop { position: 1.0; color: "#FF66D9" }
                        }
                        opacity: 0.25
                    }
                    Rectangle {
                        id: hiloBrillo
                        anchors.fill: parent
                        radius: 1.5
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#bffbff" }
                            GradientStop { position: 0.5; color: "#e8d8ff" }
                            GradientStop { position: 1.0; color: "#ffd3f2" }
                        }
                        opacity: 0
                    }
                    SequentialAnimation {
                        id: pulso
                        NumberAnimation { target: hiloBrillo; property: "opacity"; to: 0.9; duration: 150; easing.type: Easing.OutCubic }
                        NumberAnimation { target: hiloBrillo; property: "opacity"; to: 0; duration: 300; easing.type: Easing.InOutCubic }
                    }
                }

                // ----- aviso de diagnóstico -----
                Text {
                    width: parent.width
                    text: root.aviso
                    color: "#FF66D9"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    visible: root.aviso.length > 0
                    horizontalAlignment: Text.AlignHCenter
                }

                // ----- velo aurora detrás de las fichas (Fase 2 · v2) -----
                // SHADER EXACTO de las barras (Panel Colorizer /
                // CapsuleAurora): el velo ya no es un degradado con
                // paradas canónicas (eso era la v1) sino el ShaderEffect
                // con aurora.frag.qsb, la misma fase lineal infinita y
                // el mismo hover. Sin magenta: el shader trae verde,
                // cian, violeta y acento dorado, como en el escritorio.
                // Se declara ANTES que la fila (pinta debajo) y POR
                // ENCIMA de la losa. Sin MouseArea y con HoverHandler
                // blocking: false: los clics pasan a las fichas.
                // Banda 10 px mayor que la fila por cada lado; presencia
                // 0.50 (más visible que la v2, sin ser escándalo),
                // nunca bloque plano ni brillo fuerte.
                // El 0.50 vive en el contenedor (como en la v1): el
                // shader renderiza completo dentro de su capa
                // (qt_Opacity 1) y el 0.50 se aplica al componer.
                Item {
                    id: contenedorFichas
                    width: parent.width
                    height: 40
                    Item {
                        id: veloFichas
                        visible: false
                        anchors.fill: parent
                        anchors.margins: 0
                        opacity: 0
                        Item {
                            id: veloAuroraClip
                            anchors.fill: parent
                            clip: true
                            layer.enabled: true
                            layer.effect: OpacityMask {
                                maskSource: Rectangle {
                                    width: veloAuroraClip.width
                                    height: veloAuroraClip.height
                                    radius: 30
                                    color: "white"
                                }
                            }
                            ShaderEffect {
                                anchors.fill: parent
                                property real pointerX: hoverVelo.point.position.x / Math.max(1, contenedorFichas.width)
                                property real pointerY: hoverVelo.point.position.y / Math.max(1, contenedorFichas.height)
                                property vector2d pointer: Qt.vector2d(pointerX, pointerY)
                                property real influence: hoverVelo.hovered ? 1 : 0
                                property real aspect: width / Math.max(1, height)
                                Behavior on influence { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                                Behavior on pointerX { NumberAnimation { duration: 100 } }
                                Behavior on pointerY { NumberAnimation { duration: 100 } }
                                property real phase: 0
                                property real seed: Math.random() * 100
                                fragmentShader: Qt.resolvedUrl("aurora.frag.qsb")
                                NumberAnimation on phase {
                                    from: 0
                                    to: 6283.1853
                                    duration: 2094395
                                    loops: Animation.Infinite
                                    paused: !veloAuroraClip.visible
                                }
                            }
                        }
                        // Hover del patrón CapsuleAurora: el handler vive
                        // en el contenedor de las fichas (la zona envuelta)
                        // y NO bloquea: HoverHandler nunca roba clics, y
                        // sin MouseArea las fichas quedan siempre por encima.
                        HoverHandler {
                            id: hoverVelo
                            parent: contenedorFichas
                            blocking: false
                        }
                    }
                    // Secuencia de aparición: pausa ≈ fin del crecimiento,
                    // fundido 500 ms. IDÉNTICA a la v1: el shader fluye
                    // continuo desde que se crea (fase infinita lineal,
                    // como en las barras); la secuencia solo controla
                    // la aparición, ya no arranca ningún flujo.
                    SequentialAnimation {
                        id: secuenciaVelo
                        PauseAnimation { duration: 220 }
                        NumberAnimation { target: veloFichas; property: "opacity"; to: 0.25; duration: 400; easing.type: Easing.InOutCubic }
                    }

                // ----- 5 fichas fijas (siempre visibles) -----
    RowLayout {
                        id: filaFichas
                        anchors.fill: parent
                        spacing: 8
                        Repeater {
                            model: [
                                { clave: "aplicaciones", etiqueta: i18n("Applications"), icono: "applications-all" },
                                { clave: "archivos", etiqueta: i18n("Files"), icono: "folder" },
                                { clave: "recientes", etiqueta: i18n("Recent"), icono: "document-open-recent" },
                                { clave: "sistema", etiqueta: i18n("System"), icono: "preferences-system" },
                                { clave: "sesion", etiqueta: i18n("Session"), icono: "system-log-out" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool activa: root.fichaActiva === modelData.clave
                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                radius: 20
                                // v6: en reposo NO hay degradado base. Vidrio
                                // oscuro plano + borde neutro; el degradado
                                // solo existe cuando activa (ver abajo), asi
                                // no hay filo aurora por antialiasing.
                                color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                                border.width: activa || (categoryMouse.enabled && (categoryMouse.containsMouse || categoryMouse.pressed)) ? 0 : 1
                                border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 20
                                    visible: activa
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: "#40FFA6" }
                                        GradientStop { position: 0.35; color: "#4DD8FF" }
                                        GradientStop { position: 0.7; color: "#A666FF" }
                                        GradientStop { position: 1.0; color: "#FF66D9" }
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: activa ? 1.5 : 1
                                    radius: 19
                                    // v9: tono un poco mas claro que la losa,
                                    // para que el area de la ficha se lea
                                    // sin color ni borde aurora.
                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                    border.width: 0
                                    // Aurora ORIGINAL, instancia por ficha; la base oscura
                                    // de Muse permanece al 97 % sin sustituciones.
                                    CapsuleAurora {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        topLeftRadius: Math.max(0, parent.radius - 1)
                                        topRightRadius: Math.max(0, parent.radius - 1)
                                        bottomLeftRadius: Math.max(0, parent.radius - 1)
                                        bottomRightRadius: Math.max(0, parent.radius - 1)
                                        pointerTarget: parent
                                        opacity: activa ? 0.72 : 0
                                    }
                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Kirigami.Icon {
                                            Layout.preferredWidth: 18
                                            Layout.preferredHeight: 18
                                            source: modelData.icono
                                        }
                                        Text {
                                            text: modelData.etiqueta
                                            color: activa ? "#EAF7FF" : "#93a7bc"
                                            font.pixelSize: 12
                                            font.bold: activa
                                        }
                                    }
                                }
                                Studio.InteractionRim {
                                    anchors.fill: parent
                                    corner: parent.radius; spec: root.interactionSpec
                                    active: categoryMouse.enabled && (categoryMouse.containsMouse || categoryMouse.pressed); suppressed: activa
                                    pressed: categoryMouse.pressed; motionAllowed: root.interactionMotionAllowed
                                }
                                MouseArea {
                                    id: categoryMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.elegirFicha(modelData.clave)
                                }
                            }
                        }
                    }
                }

                // ----- contenido creciente -----
                // Un solo cuerpo: su altura ES el contenido (con muelle
                // OutBack 300 ms, leve overshoot) y con tope; más allá
                // del tope la lista hace scroll interno. La lista mide
                // su altura natural (sin animar) y el área la revela
                // recortada mientras crece: el crecimiento se VE.
                // Consulta vacía + ninguna ficha = altura 0 (colapso).
                Item {
                    id: areaContenido
                    width: parent.width
                    clip: true
                    visible: height > 0
                    height: cabeceraFicha.visible ? 40 + listaContenido.height : listaContenido.height
                    Behavior on height { NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.15 } }
                    onHeightChanged: { if (!pulso.running) pulso.restart() }

                    Column {
                        width: parent.width
                        spacing: 10

                        // Cabecera de la ficha (solo con ficha activa y
                        // sin búsqueda): título + «← Volver» al bajar
                        // por el árbol de Aplicaciones.
                        RowLayout {
                            id: cabeceraFicha
                            width: parent.width
                            spacing: 12
                            visible: campo.text.length === 0 && root.fichaActiva !== ""
                            Rectangle {
                                Layout.preferredWidth: 96
                                Layout.preferredHeight: 30
                                radius: 15
                                color: Qt.rgba(255, 255, 255, 0.05)
                                border.width: 1
                                border.color: zonaVolver.containsMouse
                                    ? Qt.rgba(77/255, 216/255, 255/255, 0.55)
                                    : Qt.rgba(240/255, 250/255, 255/255, 0.12)
                                visible: root.fichaActiva === "aplicaciones" && root.appsDentroDeGrupo
                                Text {
                                    anchors.centerIn: parent
                                    text: i18n("← Back")
                                    color: "#EAF7FF"
                                    font.pixelSize: 12
                                }
                                MouseArea {
                                    id: zonaVolver
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.volverApps()
                                }
                            }
                            Text {
                                text: root.tituloDeFicha(root.fichaActiva)
                                color: "#7e93a9"
                                font.pixelSize: 11
                                font.letterSpacing: 3
                                Layout.fillWidth: true
                            }
                        }

                        ListView {
                            id: listaContenido
                            width: parent.width
                            // Altura natural (sin animar): 6 filas máx +
                            // aire de cabecera de sección al buscar. El
                            // tope la recorta y entonces hace scroll.
                            height: {
                                if (campo.text.length > 0) {
                                    if (count === 0) return 0
                                    return Math.min(Math.min(count, 6) * 54 + 24, lienzo.alturaMaxLista)
                                }
                                if (root.fichaActiva === "") return 0
                                return Math.min(Math.min(count, 6) * 54, lienzo.alturaMaxLista)
                            }
                            clip: true
                            spacing: 5
                            interactive: contentHeight > height
                            model: root.modeloActual
                            currentIndex: 0
                            keyNavigationEnabled: false
                            onCountChanged: currentIndex = 0

                            // Secciones solo al buscar (el submodelo
                            // fusionado agrupa por runner); en fichas
                            // el rol "group" no existe y la cabecera
                            // colapsa a altura 0 (una sola sección
                            // vacía, invisible).
                            section.property: "group"
                            section.delegate: Item {
                                required property string section
                                width: listaContenido.width
                                height: campo.text.length > 0 ? 24 : 0
                                visible: campo.text.length > 0
                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 18
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 3
                                    text: section
                                    color: "#7e93a9"
                                    font.pixelSize: 10
                                    font.letterSpacing: 2
                                }
                            }

                            delegate: Rectangle {
                                required property int index
                                required property var model

                                readonly property bool esSeparador: model.isSeparator === true
                                readonly property bool esGrupo: model.hasChildren === true
                                readonly property bool esLanzable: !esSeparador && model.disabled !== true
                                readonly property string accionFila: (model.accion !== undefined && model.accion) ? "" + model.accion : ""
                                readonly property string textoFila: {
                                    if (model.display !== undefined && model.display) return accionFila ? i18n(String(model.display)) : String(model.display)
                                    if (model.displayText !== undefined && model.displayText) return "" + model.displayText
                                    if (model.name !== undefined && model.name) return "" + model.name
                                    return ""
                                }

                                width: listaContenido.width
                                height: esSeparador ? 9 : 50
                                radius: esSeparador ? 0 : 25
                                color: esSeparador
                                    ? "transparent"
                                    : listaContenido.currentIndex === index
                                        ? Qt.rgba(77/255, 216/255, 255/255, 0.16)
                                        : Qt.rgba(255, 255, 255, 0.06)
                                border.width: esSeparador ? 0 : 1
                                border.color: listaContenido.currentIndex === index
                                    ? Qt.rgba(77/255, 216/255, 255/255, 0.7)
                                    : Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                opacity: model.disabled === true ? 0.45 : 1

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - 90
                                    height: 1
                                    color: Qt.rgba(240/255, 250/255, 255/255, 0.14)
                                    visible: esSeparador
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 16
                                    spacing: 12
                                    visible: !esSeparador

                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 34
                                        radius: 17
                                        color: Qt.rgba(255, 255, 255, 0.05)
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            width: 23; height: 23
                                            source: {
                                                if (model.decoration !== undefined && model.decoration) return model.decoration
                                                if (model.iconName !== undefined && model.iconName) return model.iconName
                                                return "application-x-executable"
                                            }
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text {
                                            text: textoFila
                                            color: "#EAF7FF"
                                            font.pixelSize: 15
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: (model.description !== undefined && model.description) ? (accionFila ? i18n(String(model.description)) : String(model.description)) : ""
                                            color: "#7e93a9"
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                            visible: text.length > 0
                                        }
                                    }
                                    Text {
                                        text: esGrupo ? "›" : ((campo.text.length > 0 && index < 5) ? ("" + (index + 1)) : "")
                                        color: "#5f748c"
                                        font.pixelSize: esGrupo ? 17 : 12
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: esLanzable
                                    onEntered: if (esLanzable) listaContenido.currentIndex = index
                                    onClicked: {
                                        if (root.fichaActiva === "sistema" && accionFila !== "") {
                                            root.ultimoSistemaTexto = textoFila
                                            root.ultimoSistemaAccion = accionFila
                                            root.ultimoSistemaIcono = (model.decoration !== undefined && model.decoration) ? "" + model.decoration : "preferences-system"
                                            try {
                                                modeloTileSistema.setProperty(0, "display", textoFila)
                                                modeloTileSistema.setProperty(0, "decoration", (model.decoration !== undefined && model.decoration) ? "" + model.decoration : "preferences-system")
                                                modeloTileSistema.setProperty(0, "accion", accionFila)
                                            } catch (e) {}
                                        }
                                        root.lanzarFila(index, esGrupo, accionFila, textoFila)
                                    }
                                }
                            }
                        }
                    }
                }
                // ----- PROTOTIPO (30 oct): capsula aparte con baldosas de recientes -----
                // Debajo del contenido, separada de las 5 fichas. Hasta 5 baldosas:
                // Cada posición es fija: un Loader sólo crea la tarjeta del índice
                // elegido, sin un área que se pueda desplazar. Usa el modelo REAL de
                // recientes (recientesModel) y lanza con su trigger, como la
                // lista. Sin historial se conserva solo la cuadrícula de accesos.
                Rectangle {
                    id: capsulaRecientes
                    width: recientesModel.count > 0 ? parent.width : Math.min(parent.width, 296)
                    height: 184
                    anchors.horizontalCenter: parent.horizontalCenter
                    radius: 24
                    // v7: realce de ZONA, no por baldosa. Filo aurora
                    // tenue, mismo patron y alfas que la losa (0.30).
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(77/255, 216/255, 255/255, 0.30) }
                        GradientStop { position: 0.5; color: Qt.rgba(166/255, 102/255, 255/255, 0.30) }
                        GradientStop { position: 1.0; color: Qt.rgba(255/255, 102/255, 217/255, 0.26) }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: 23
                        color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                    }
                    Column {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 8
                        Text {
                            width: parent.width
                            text: recientesModel.count > 0 ? i18n("THE LATEST") : i18n("QUICK ACCESS")
                            color: "#7e93a9"
                            font.pixelSize: 11
                            font.letterSpacing: 3
                        }
                        RowLayout {
                            id: filaBaldosas
                            width: parent.width
                            height: 128
                            spacing: 12
                            readonly property real anchoBaldosa: recientesModel.count > 0 ? (width - 4 * 12) / 5 : width
                            // --- Baldosa 1: ultima app reciente ---
                            Item {
                                visible: recientesModel.count > 0
                                Layout.preferredWidth: filaBaldosas.anchoBaldosa
                                Layout.preferredHeight: 128
                                Repeater {
                                    id: listaUltimaApp
                                    model: recientesModel
                                    delegate: Loader {
                                        required property int index
                                        required property var model
                                        anchors.fill: parent
                                        active: index === 0
                                        sourceComponent: Item {
                                            property bool tileHover: false
                                            readonly property string descBaldosa: (model.description !== undefined && model.description) ? "" + model.description : ""
                                            readonly property string textoBaldosa: (model.display !== undefined && model.display) ? "" + model.display : ((model.displayText !== undefined && model.displayText) ? "" + model.displayText : ((model.name !== undefined && model.name) ? "" + model.name : ""))
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 18
                                                color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                                                border.width: tileHover || tileMouse.pressed ? 0 : 1
                                                border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: tileHover ? 1.5 : 1
                                                    radius: 17
                                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                                    border.width: 0
                                                    ColumnLayout {
                                                        anchors.centerIn: parent
                                                        width: parent.width - 16
                                                        scale: pressMotion0.value
                                                        Studio.MotionValue {
                                                            id: pressMotion0
                                                            targetValue: root.interactionMotionAllowed && tileMouse.pressed ? Studio.Motion.pressedScale : 1
                                                            role: tileMouse.pressed ? "press" : "release"
                                                            spec: root.interactionSpec; motionAllowed: root.interactionMotionAllowed
                                                        }
                                                        spacing: 5
                                                        Kirigami.Icon {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 56
                                                            Layout.preferredHeight: 56
                                                            source: (model.decoration !== undefined && model.decoration) ? model.decoration : ((model.iconName !== undefined && model.iconName) ? model.iconName : "application-x-executable")
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: textoBaldosa
                                                            color: "#EAF7FF"
                                                            font.pixelSize: 14
                                                            font.bold: true
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: descBaldosa
                                                            color: "#7e93a9"
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            visible: descBaldosa.length > 0
                                                        }
                                                        Rectangle {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 36
                                                            Layout.preferredHeight: 3
                                                            radius: 1.5
                                                            gradient: Gradient {
                                                                orientation: Gradient.Horizontal
                                                                GradientStop { position: 0.0; color: "#40FFA6" }
                                                                GradientStop { position: 0.35; color: "#4DD8FF" }
                                                                GradientStop { position: 0.7; color: "#A666FF" }
                                                                GradientStop { position: 1.0; color: "#FF66D9" }
                                                            }
                                                        }
                                                    }
                                                }
                                                Studio.InteractionRim {
                                                    anchors.fill: parent
                                                    corner: parent.radius; spec: root.interactionSpec
                                                    active: tileMouse.enabled && (tileHover || tileMouse.pressed); suppressed: false
                                                    pressed: tileMouse.pressed; motionAllowed: root.interactionMotionAllowed
                                                }
                                                MouseArea {
                                                    id: tileMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onEntered: tileHover = true
                                                    onExited: tileHover = false
                                                    onClicked: root.lanzarDesde(recientesModel, index)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            // --- Baldosa 2: ultimo documento ---
                            Item {
                                visible: recientesModel.count > 0
                                Layout.preferredWidth: filaBaldosas.anchoBaldosa
                                Layout.preferredHeight: 128
                                Repeater {
                                    id: listaUltimoDoc
                                    model: documentosModel
                                    delegate: Loader {
                                        required property int index
                                        required property var model
                                        anchors.fill: parent
                                        active: index === 0
                                        sourceComponent: Item {
                                            property bool tileHover: false
                                            readonly property string descBaldosa: (model.description !== undefined && model.description) ? "" + model.description : ""
                                            readonly property string textoBaldosa: (model.display !== undefined && model.display) ? "" + model.display : ((model.displayText !== undefined && model.displayText) ? "" + model.displayText : ((model.name !== undefined && model.name) ? "" + model.name : ""))
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 18
                                                color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                                                border.width: tileHover || tileMouse.pressed ? 0 : 1
                                                border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: tileHover ? 1.5 : 1
                                                    radius: 17
                                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                                    border.width: 0
                                                    ColumnLayout {
                                                        anchors.centerIn: parent
                                                        width: parent.width - 16
                                                        scale: pressMotion1.value
                                                        Studio.MotionValue {
                                                            id: pressMotion1
                                                            targetValue: root.interactionMotionAllowed && tileMouse.pressed ? Studio.Motion.pressedScale : 1
                                                            role: tileMouse.pressed ? "press" : "release"
                                                            spec: root.interactionSpec; motionAllowed: root.interactionMotionAllowed
                                                        }
                                                        spacing: 5
                                                        Kirigami.Icon {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 56
                                                            Layout.preferredHeight: 56
                                                            source: (model.decoration !== undefined && model.decoration) ? model.decoration : ((model.iconName !== undefined && model.iconName) ? model.iconName : "application-x-executable")
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: textoBaldosa
                                                            color: "#EAF7FF"
                                                            font.pixelSize: 14
                                                            font.bold: true
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: descBaldosa
                                                            color: "#7e93a9"
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            visible: descBaldosa.length > 0
                                                        }
                                                        Rectangle {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 36
                                                            Layout.preferredHeight: 3
                                                            radius: 1.5
                                                            gradient: Gradient {
                                                                orientation: Gradient.Horizontal
                                                                GradientStop { position: 0.0; color: "#40FFA6" }
                                                                GradientStop { position: 0.35; color: "#4DD8FF" }
                                                                GradientStop { position: 0.7; color: "#A666FF" }
                                                                GradientStop { position: 1.0; color: "#FF66D9" }
                                                            }
                                                        }
                                                    }
                                                }
                                                Studio.InteractionRim {
                                                    anchors.fill: parent
                                                    corner: parent.radius; spec: root.interactionSpec
                                                    active: tileMouse.enabled && (tileHover || tileMouse.pressed); suppressed: false
                                                    pressed: tileMouse.pressed; motionAllowed: root.interactionMotionAllowed
                                                }
                                                MouseArea {
                                                    id: tileMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onEntered: tileHover = true
                                                    onExited: tileHover = false
                                                    onClicked: root.lanzarDesde(documentosModel, index)
                                                }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 18
                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                    border.width: 1
                                    border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                    visible: documentosModel.count === 0
                                    Text {
                                        anchors.centerIn: parent
                                        text: i18n("No document")
                                        color: "#7e93a9"
                                        font.pixelSize: 11
                                    }
                                }
                            }
                            // --- Baldosa 3 DIAGNOSTICO: Sistema (antes 4a) ---
                            Item {
                                visible: recientesModel.count > 0
                                Layout.preferredWidth: filaBaldosas.anchoBaldosa
                                Layout.preferredHeight: 128
                                Repeater {
                                    id: listaTileSistema
                                    model: modeloTileSistema
                                    delegate: Loader {
                                        required property int index
                                        required property var model
                                        anchors.fill: parent
                                        active: index === 0
                                        sourceComponent: Item {
                                            property bool tileHover: false
                                            readonly property string descBaldosa: (model.description !== undefined && model.description) ? i18n(String(model.description)) : ""
                                            readonly property string textoBaldosa: (model.display !== undefined && model.display) ? i18n(String(model.display)) : ((model.displayText !== undefined && model.displayText) ? "" + model.displayText : ((model.name !== undefined && model.name) ? "" + model.name : ""))
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 18
                                                color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                                                border.width: tileHover || tileMouse.pressed ? 0 : 1
                                                border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: tileHover ? 1.5 : 1
                                                    radius: 17
                                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                                    border.width: 0
                                                    ColumnLayout {
                                                        anchors.centerIn: parent
                                                        width: parent.width - 16
                                                        scale: pressMotion2.value
                                                        Studio.MotionValue {
                                                            id: pressMotion2
                                                            targetValue: root.interactionMotionAllowed && tileMouse.pressed ? Studio.Motion.pressedScale : 1
                                                            role: tileMouse.pressed ? "press" : "release"
                                                            spec: root.interactionSpec; motionAllowed: root.interactionMotionAllowed
                                                        }
                                                        spacing: 5
                                                        Kirigami.Icon {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 56
                                                            Layout.preferredHeight: 56
                                                            source: (model.decoration !== undefined && model.decoration) ? model.decoration : ((model.iconName !== undefined && model.iconName) ? model.iconName : "application-x-executable")
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: textoBaldosa
                                                            color: "#EAF7FF"
                                                            font.pixelSize: 14
                                                            font.bold: true
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: descBaldosa
                                                            color: "#7e93a9"
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            visible: descBaldosa.length > 0
                                                        }
                                                        Rectangle {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 36
                                                            Layout.preferredHeight: 3
                                                            radius: 1.5
                                                            gradient: Gradient {
                                                                orientation: Gradient.Horizontal
                                                                GradientStop { position: 0.0; color: "#40FFA6" }
                                                                GradientStop { position: 0.35; color: "#4DD8FF" }
                                                                GradientStop { position: 0.7; color: "#A666FF" }
                                                                GradientStop { position: 1.0; color: "#FF66D9" }
                                                            }
                                                        }
                                                    }
                                                }
                                                Studio.InteractionRim {
                                                    anchors.fill: parent
                                                    corner: parent.radius; spec: root.interactionSpec
                                                    active: tileMouse.enabled && (tileHover || tileMouse.pressed); suppressed: false
                                                    pressed: tileMouse.pressed; motionAllowed: root.interactionMotionAllowed
                                                }
                                                MouseArea {
                                                    id: tileMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onEntered: tileHover = true
                                                    onExited: tileHover = false
                                                    onClicked: root.ejecutarAccion((model.accion !== undefined && model.accion) ? "" + model.accion : "configuracion")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            // --- Baldosa 4 DIAGNOSTICO: segundo reciente (antes 3a) (para no duplicar la 1) ---
                            Item {
                                visible: recientesModel.count > 0
                                Layout.preferredWidth: filaBaldosas.anchoBaldosa
                                Layout.preferredHeight: 128
                                Repeater {
                                    id: listaSegundoReciente
                                    model: recientesModel
                                    delegate: Loader {
                                        required property int index
                                        required property var model
                                        anchors.fill: parent
                                        active: index === 1
                                        sourceComponent: Item {
                                            property bool tileHover: false
                                            readonly property string descBaldosa: (model.description !== undefined && model.description) ? "" + model.description : ""
                                            readonly property string textoBaldosa: (model.display !== undefined && model.display) ? "" + model.display : ((model.displayText !== undefined && model.displayText) ? "" + model.displayText : ((model.name !== undefined && model.name) ? "" + model.name : ""))
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 18
                                                color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                                                border.width: tileHover || tileMouse.pressed ? 0 : 1
                                                border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: tileHover ? 1.5 : 1
                                                    radius: 17
                                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                                    border.width: 0
                                                    ColumnLayout {
                                                        anchors.centerIn: parent
                                                        width: parent.width - 16
                                                        scale: pressMotion3.value
                                                        Studio.MotionValue {
                                                            id: pressMotion3
                                                            targetValue: root.interactionMotionAllowed && tileMouse.pressed ? Studio.Motion.pressedScale : 1
                                                            role: tileMouse.pressed ? "press" : "release"
                                                            spec: root.interactionSpec; motionAllowed: root.interactionMotionAllowed
                                                        }
                                                        spacing: 5
                                                        Kirigami.Icon {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 56
                                                            Layout.preferredHeight: 56
                                                            source: (model.decoration !== undefined && model.decoration) ? model.decoration : ((model.iconName !== undefined && model.iconName) ? model.iconName : "application-x-executable")
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: textoBaldosa
                                                            color: "#EAF7FF"
                                                            font.pixelSize: 14
                                                            font.bold: true
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.fillWidth: true
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: descBaldosa
                                                            color: "#7e93a9"
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            visible: descBaldosa.length > 0
                                                        }
                                                        Rectangle {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 36
                                                            Layout.preferredHeight: 3
                                                            radius: 1.5
                                                            gradient: Gradient {
                                                                orientation: Gradient.Horizontal
                                                                GradientStop { position: 0.0; color: "#40FFA6" }
                                                                GradientStop { position: 0.35; color: "#4DD8FF" }
                                                                GradientStop { position: 0.7; color: "#A666FF" }
                                                                GradientStop { position: 1.0; color: "#FF66D9" }
                                                            }
                                                        }
                                                    }
                                                }
                                                Studio.InteractionRim {
                                                    anchors.fill: parent
                                                    corner: parent.radius; spec: root.interactionSpec
                                                    active: tileMouse.enabled && (tileHover || tileMouse.pressed); suppressed: false
                                                    pressed: tileMouse.pressed; motionAllowed: root.interactionMotionAllowed
                                                }
                                                MouseArea {
                                                    id: tileMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onEntered: tileHover = true
                                                    onExited: tileHover = false
                                                    onClicked: root.lanzarDesde(recientesModel, index)
                                                }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 18
                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                    border.width: 1
                                    border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                    visible: recientesModel.count <= 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: i18n("No second recent item")
                                        color: "#7e93a9"
                                        font.pixelSize: 11
                                    }
                                }
                            }
                            // --- Baldosa 5 dividida en 2x2 mini ---
                            Item {
                                Layout.preferredWidth: filaBaldosas.anchoBaldosa
                                Layout.preferredHeight: 128
                                GridLayout {
                                    anchors.fill: parent
                                    columns: 2
                                    rows: 2
                                    columnSpacing: 8
                                    rowSpacing: 8
                                    Repeater {
                                        model: root.accesosIniciales.length
                                        delegate: Item {
                                            id: miniAcceso
                                            required property int index
                                            readonly property string appId: root.accesosConfigurados[index] || ""
                                            readonly property var ficha: accesoCatalogo.item && appId
                                                                          ? accesoCatalogo.item.porId[appId] : null
                                            readonly property bool predeterminado: appId === root.accesosIniciales[index].id
                                            readonly property string etiqueta: ficha
                                                ? (predeterminado ? root.accesosIniciales[index].nombre : ficha.nombre)
                                                : (predeterminado && index === 3 ? i18n("Office · assign") : i18n("Assign"))
                                            activeFocusOnTab: true
                                            Accessible.role: Accessible.Button
                                            Accessible.name: etiqueta
                                            Accessible.description: i18n("Shift+F10 to edit the shortcut")
                                            Accessible.onPressAction: root.activarAcceso(index, appId)
                                            Keys.onReturnPressed: root.activarAcceso(index, appId)
                                            Keys.onEnterPressed: root.activarAcceso(index, appId)
                                            Keys.onSpacePressed: root.activarAcceso(index, appId)
                                            Keys.onPressed: function(event) {
                                                if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) {
                                                    event.accepted = true
                                                    root.editarAcceso(index)
                                                }
                                            }
                                            Layout.preferredWidth: (filaBaldosas.anchoBaldosa - 8) / 2
                                            Layout.preferredHeight: (128 - 8) / 2
                                            property bool miniHover: false
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 12
                                                color: Qt.rgba(11/255, 14/255, 20/255, 0.97)
                                                border.width: miniHover || miniMouse.pressed || miniAcceso.activeFocus ? 0 : 1
                                                border.color: Qt.rgba(240/255, 250/255, 255/255, 0.16)
                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: 12
                                                    visible: miniAcceso.activeFocus
                                                    gradient: Gradient {
                                                        GradientStop { position: 0.0; color: "#40FFA6" }
                                                        GradientStop { position: 0.35; color: "#4DD8FF" }
                                                        GradientStop { position: 0.7; color: "#A666FF" }
                                                        GradientStop { position: 1.0; color: "#FF66D9" }
                                                    }
                                                }
                                                Rectangle {
                                                    anchors.fill: parent
                                                    anchors.margins: miniHover || miniAcceso.activeFocus ? 1.5 : 1
                                                    radius: 11
                                                    color: Qt.rgba(23/255, 30/255, 42/255, 0.97)
                                                    border.width: 0
                                                    ColumnLayout {
                                                        anchors.centerIn: parent
                                                        spacing: 2
                                                        scale: pressMotion4.value
                                                        Studio.MotionValue {
                                                            id: pressMotion4
                                                            targetValue: root.interactionMotionAllowed && miniMouse.pressed ? Studio.Motion.pressedScale : 1
                                                            role: miniMouse.pressed ? "press" : "release"
                                                            spec: root.interactionSpec; motionAllowed: root.interactionMotionAllowed
                                                        }
                                                        Kirigami.Icon {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            Layout.preferredWidth: 28
                                                            Layout.preferredHeight: 28
                                                            source: miniAcceso.ficha ? (miniAcceso.predeterminado ? root.accesosIniciales[miniAcceso.index].icono : miniAcceso.ficha.icono) : "list-add"
                                                        }
                                                        Text {
                                                            Layout.alignment: Qt.AlignHCenter
                                                            text: miniAcceso.etiqueta
                                                            Layout.maximumWidth: Math.max(12, miniAcceso.width - 8)
                                                            elide: Text.ElideRight
                                                            color: "#EAF7FF"
                                                            font.pixelSize: 9
                                                            font.bold: true
                                                        }
                                                    }
                                                }
                                                Studio.InteractionRim {
                                                    anchors.fill: parent
                                                    corner: parent.radius; spec: root.interactionSpec
                                                    active: miniMouse.enabled && (miniHover || miniMouse.pressed); suppressed: miniAcceso.activeFocus
                                                    pressed: miniMouse.pressed; motionAllowed: root.interactionMotionAllowed
                                                }
                                                MouseArea {
                                                    id: miniMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onEntered: miniHover = true
                                                    onExited: miniHover = false
                                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                    onClicked: function(mouse) {
                                                        if (mouse.button === Qt.RightButton)
                                                            root.editarAcceso(miniAcceso.index)
                                                        else
                                                            root.activarAcceso(miniAcceso.index, miniAcceso.appId)
                                                    }
                                                    onPressAndHold: function(mouse) {
                                                        if (mouse.button === Qt.LeftButton)
                                                            root.editarAcceso(miniAcceso.index)
                                                    }
                                                    Controls.ToolTip.visible: containsMouse && !editorAccesos.visible
                                                    Controls.ToolTip.text: miniAcceso.ficha ? i18n("Right-click to edit") : i18n("Choose an application")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
