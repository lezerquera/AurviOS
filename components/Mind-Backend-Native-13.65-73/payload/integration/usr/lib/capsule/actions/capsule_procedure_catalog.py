"""Fixed local health procedures on top of existing Actions; no resident or polling."""
from aurvios_messages import _ as _aurvi_tr
import ipaddress
import math
import re
import time

from capsule_actions import ActionRequest, _dispatch_local, dispatch_observation

PROCEDURES=('performance','storage','security','stability','connectivity')
FINDING_IDS=frozenset(('pressure','cpu_wait','io_wait','memory_wait','ram','processes',
                       'filesystem','capacity','allocation','update_cache','service_failures',
                       'system_scope','user_scope','link','interfaces','recovery'))
FINDING_STATES=frozenset(('observed','warning','unknown','not_observed','available','unavailable',
                          'partial','connected','disconnected','persisting','improved'))
COVERAGE=frozenset(('complete','partial','unknown'))
READ_OPTIONS={
    'performance':{'pressure-detail':_aurvi_tr('Cuantificar CPU de procesos de tu sesión'),
                   'storage-window':_aurvi_tr('Revisar la actividad de almacenamiento'),
                   'memory-headroom':_aurvi_tr('Comprobar margen de memoria e intercambio'),
                   'memory-resident':_aurvi_tr('Ver memoria residente por proceso'),
                   'verify-io':_aurvi_tr('Comprobar la siguiente ventana de E/S')},
    'storage':{'space-breakdown':_aurvi_tr('Explorar el espacio del sistema, con límites')},
    'security':{'review-updates':_aurvi_tr('Ver vigencia y alcance de las actualizaciones')},
    'stability':{'inspect-failed-services':_aurvi_tr('Separar fallos del sistema y de tu sesión')},
    'connectivity':{'recheck-link':_aurvi_tr('Volver a comprobar el enlace local')},
}
_UI_OPTIONS={
    'performance':{'open-vigia':_aurvi_tr('Abrir Aurvi Vigía')},
    'security':{'system-update':_aurvi_tr('Revisar el procedimiento de actualización integral')},
}
_REQUEST=re.compile(r'[a-zA-Z0-9-]{1,120}\Z')
_TITLES={
    'rss':_aurvi_tr('Memoria residente de la sesión'), 'link_type':_aurvi_tr('Tipo de enlace observado'),
    'memory_evolution':_aurvi_tr('Evolución registrada por Vigía'),'memory_correlation':_aurvi_tr('Correlación con procesos'),
    'pressure':_aurvi_tr('Presión medida'),'cpu_wait':_aurvi_tr('Espera de CPU'),'io_wait':_aurvi_tr('Espera de E/S'),
    'memory_wait':_aurvi_tr('Espera de memoria'),'ram':_aurvi_tr('Memoria en uso'),'processes':_aurvi_tr('Procesos de esta sesión'),
    'filesystem':_aurvi_tr('Almacenamiento del sistema'),'capacity':_aurvi_tr('Espacio disponible'),'allocation':_aurvi_tr('Uso por carpetas'),
    'update_cache':_aurvi_tr('Revisión de actualizaciones'),'service_failures':_aurvi_tr('Servicios fallidos observados'),
    'system_scope':_aurvi_tr('Servicios del sistema'),'user_scope':_aurvi_tr('Servicios de tu sesión'),
    'link':_aurvi_tr('Enlace local'),'interfaces':_aurvi_tr('Interfaces activas'),'recovery':_aurvi_tr('Comprobación de recuperación'),
    'io_window':_aurvi_tr('Intervalo de E/S'),'io_device':_aurvi_tr('Actividad en dispositivos'),
    'io_process':_aurvi_tr('Actividad en procesos de tu sesión'),'io_coverage':_aurvi_tr('Alcance de la lectura'),
    'ram_headroom':_aurvi_tr('Memoria disponible'), 'swap_used':_aurvi_tr('Intercambio ocupado'),
    'io_impact':_aurvi_tr('Impacto y avance'), 'io_evolution':_aurvi_tr('Evolución de la espera según Vigía'), 'io_operation':_aurvi_tr('Avance de una copia observada'), 'link_route':_aurvi_tr('Salida de red IPv4'),
}
_WAIT_STATES={'high':'warning','low':'observed','intermediate':'observed'}


def _num(value, upper=100):
    return type(value) in (int,float) and 0<=value<=upper and math.isfinite(value)


def _map(value):
    return value if isinstance(value, dict) else {}


def _list(value):
    return value if isinstance(value, (list,tuple)) else ()


def _entry(ident,state,*,measured=None,unit=None,value=None):
    out={'id':ident,'title':_TITLES[ident],'state':state}
    if measured is not None:
        out.update(measured=measured,unit=unit)
    if value:
        out['value']=value
    return out


def _action(name,params,request,deadline,dispatcher):
    # Underlying handlers already have bounded commands. Request deadline is
    # checked between them; the existing CLI process also imposes its own ceiling.
    read=dispatcher if dispatcher is not None else (dispatch_observation if name in (
        'system.resources','system.memory','system.processes','system.disk','system.services.failed',
        'system.resources.verify') else _dispatch_local)
    if time.monotonic()>=deadline:
        return {}, {}
    try:
        result=read(ActionRequest(name,params,request,'procedure-local',deadline)).to_dict()
    except (OSError,RuntimeError,ValueError,AttributeError):
        return {}, {}
    if result.get('status')!='SUCCESS':
        return {}, {}
    return _map(result.get('data')),_map(result.get('source'))


def _out(proc,request,phase,coverage,answer,findings,options,**extra):
    return {'ok':phase not in ('invalid','unavailable','not_available'),
            'status':'NOT_AVAILABLE' if phase in ('invalid','unavailable','not_available') else 'SUCCESS',
            'action':'system.procedure','request_id':request,'answer':answer,
            'data':{'phase':phase,'procedure':proc,'coverage':coverage,'findings':findings,'options':options,**extra}}


def _opt(proc, key, *, available=True, reason=''):
    if key in READ_OPTIONS[proc]:
        label=READ_OPTIONS[proc][key]
        kind='investigate'
    else:
        label=_UI_OPTIONS[proc][key]
        kind='existing_route'
    return {'id':key,'label':label,'kind':kind,'available':available,'reason':reason}


def _bounded_storage_evidence(snapshot):
    """Existing Senses counters, same window. No active sampling or attribution."""
    try:
        from capsule_resource_context import diagnostic_io_window
    except ImportError:
        return None, (), (), False
    width, detail = diagnostic_io_window(snapshot, _map(snapshot.get('io_detail')))
    io = _map(_map(snapshot.get('signals')).get('io'))
    if width is None or not _num(io.get('interval_pct')) or io.get('state') not in _WAIT_STATES:
        return None, (), (), False
    device_lines, process_lines = [], []
    for raw in _list(detail.get('devices'))[:3]:
        v = _map(raw); name = v.get('device')
        if (isinstance(name, str) and re.fullmatch(r'[a-zA-Z0-9_.-]{1,32}', name)
                and _num(v.get('mean_queue'), 10000) and
                all(_num(v.get(k), 2**40) for k in ('read_mib', 'write_mib'))):
            busy = _aurvi_tr(' Ocupación: {p0:.0f} %.').format(p0=v['busy_pct']) if _num(v.get('busy_pct')) else ''
            device_lines.append(_aurvi_tr('{p0}: {p1:.1f} MiB leídos, {p2:.1f} MiB escritos; cola media {p3:.2f}.').format(p0=name, p1=v['read_mib'], p2=v['write_mib'], p3=v['mean_queue'])+busy)
    for raw in _list(detail.get('processes'))[:4]:
        v = _map(raw); name = v.get('name')
        if (isinstance(name, str) and re.fullmatch(r'[\w.+ -]{1,48}', name) and
                all(_num(v.get(k), 2**40) for k in ('read_mib', 'write_mib'))):
            process_lines.append(_aurvi_tr('{p0}: {p1:.1f} MiB leídos, {p2:.1f} MiB de escritura contabilizada.').format(p0=name, p1=v['read_mib'], p2=v['write_mib']))
    return width, device_lines, process_lines, detail


def _io_trajectory(projected, now):
    """Interpret the qualified Vigía projection, not a second detector."""
    record = _map(projected)
    stamp = record.get('observed_at')
    if (record.get('subject') != 'pressure:io' or record.get('boot_matches') is not True
            or not _num(stamp, 10**10) or not 0 <= now-stamp <= 900):
        return []
    points = []
    for point in _list(record.get('samples'))[-4:]:
        point = _map(point)
        at, family, state = point.get('at'), point.get('family'), point.get('state')
        if (not _num(at, 10**10) or not stamp-86400 <= at <= stamp
                or (points and at <= points[-1]['at'])):
            continue
        if family == 'unknown' or state == 'unknown':
            points.append({'at':at, 'kind':'gap', 'label':_aurvi_tr('sin cobertura')})
        elif (family == 'io' and state in ('alert', 'ok') and _num(point.get('pct'))
              and _num(point.get('seconds'), 55) and point['seconds'] >= 20
              and point.get('basis') in ('some', 'full')):
            kind = 'high' if state == 'alert' else 'low'
            label = _aurvi_tr('espera alta') if kind == 'high' else _aurvi_tr('observación sin alerta')
            points.append({'at':at, 'kind':kind, 'label':label})
    if not points:
        return []
    latest = points[-1]['kind']
    covered = record.get('coverage') == 'observed_window'
    temporal = _map(record.get('temporal'))
    at = temporal.get('observed_at')
    qualified = _num(at, 10**10) and 0 <= now-at <= 900 and at <= stamp
    labels = []
    if covered and latest == 'high' and record.get('state') == 'alert':
        if qualified and temporal.get('continuity') == 'sustained':
            labels.append(_aurvi_tr('Vigía calificó la espera como sostenida en el tramo cubierto.'))
        if record.get('recurrent') is True:
            labels.append(_aurvi_tr('Vigía reconoció una recaída o recurrencia; no implica espera continua entre episodios.'))
    if (covered and latest == 'low' and record.get('state') == 'ok'
            and record.get('recovery') == 'confirmed'):
        labels.append(_aurvi_tr('Vigía confirmó la recuperación de ese episodio; no atribuye su causa.'))
    if not labels:
        labels.append(_aurvi_tr('El historial no confirma persistencia, recaída ni recuperación.'))
    item = _entry('io_evolution','observed' if covered and latest != 'gap' else 'partial',
                  value=' '.join(labels))
    item['detail'] = [_aurvi_tr('Últimas observaciones guardadas: ')+ ' → '.join(p['label'] for p in points)+'.',
                      _aurvi_tr('Este historial es distinto de la ventana reciente de Senses; no prueba impacto en el escritorio.')]
    if any(p['kind'] == 'gap' for p in points):
        item['detail'].append(_aurvi_tr('Una brecha no equivale a recuperación ni acredita continuidad.'))
    return [item]


def _aligned_desktop_gap(pulse, boot, end, width, clocks):
    """A covered plasmashell response gap overlaps a Senses interval, not a cause."""
    pulse, clocks = _map(pulse), _map(clocks)
    if (pulse.get('subject') != 'health:pulse' or pulse.get('boot_matches') is not True
            or pulse.get('state') != 'alert' or pulse.get('coverage') != 'observed_window'
            or not _num(end, 10**10) or not _num(width, 55) or width < 20):
        return False
    points = _list(pulse.get('samples'))
    last = _map(points[-1]) if points else {}
    if (last.get('family'),last.get('origin'),last.get('state'),last.get('coverage'),last.get('continuous')) != (
            'pulse','functional_health','alert','response_gap',True):
        return False
    detail = _map(pulse.get('local_health'))
    active = _map(detail.get('active'))
    producer = active.get('producer')
    if (active.get('continuous') is not True or _map(detail.get('cursor')).get('boot') != boot
            or active.get('boot') != boot or detail.get('coverage_reason') != 'response_gap'
            or not isinstance(producer,list) or len(producer)!=2
            or not all(type(n) is int and n>0 for n in producer)
            or producer != detail.get('producer')):
        return False
    wall, mono, boot_now = (clocks.get(k) for k in ('wall','mono','boot'))
    observed_wall, begin_wall = detail.get('observed_wall'), active.get('wall')
    ticks = (detail.get('observed_ns'),active.get('monotonic_ns'))
    published = pulse.get('observed_at')
    point_at = last.get('at')
    if (not all(_num(x, 10**10) for x in (wall, mono, boot_now, observed_wall, begin_wall, published, point_at))
            or not all(type(t) is int and 0 < t < 10**19 for t in ticks)
            or not 0 <= wall-published <= 90 or not 0 <= published-point_at <= 5
            or not 0 <= point_at-observed_wall <= 90 or not 0 <= boot_now-end <= 90):
        return False
    observed, begin = (t/10**9 for t in ticks)
    if not 0 <= mono-observed <= 90 or not 0 <= observed-begin <= 900:
        return False
    # A suspend, wall-clock step, or mismatched snapshot invalidates the join.
    if any(abs((wall-w)-(mono-m)) > .25 for w,m in ((observed_wall,observed),(begin_wall,begin))):
        return False
    offset = boot_now-mono
    return min(end,observed+offset)-max(end-width,begin+offset) >= 1


def _local_clocks():
    try:
        return {'wall':time.time(),'mono':time.monotonic(),'boot':time.clock_gettime(time.CLOCK_BOOTTIME)}
    except (AttributeError, OSError):
        return {}


def _storage_window(call, observe_copy=None, *, pulse=None, clocks=None):
    snapshot, _ = call('system.resources', {})
    width, devices, processes, counters = _bounded_storage_evidence(snapshot)
    io = _map(_map(snapshot.get('signals')).get('io'))
    identity = {k:snapshot.get(k) for k in ('boot','epoch','observed_boottime')}
    valid = width is not None and _valid_baseline(identity)
    findings, window = [], {'focus':'storage'}
    if valid:
        window['window'] = identity
        blocked = (_aurvi_tr('al menos una tarea esperó, con cola corroborada')
                   if io.get('basis') == 'io_some_and_device_queue'
                   else _aurvi_tr('todas las tareas no ociosas estuvieron detenidas por E/S'))
        findings.append(_entry('io_window','warning' if io['state']=='high' else 'observed',
                               measured=round(io['interval_pct'],2),unit='percent',
                               value=_aurvi_tr('En {p0:.0f} segundos, {p1} durante el {p2:.2f} % del intervalo.').format(p0=width, p1=blocked, p2=io['interval_pct'])))
    for k, rows in (('io_device',devices if valid else ()),('io_process',processes if valid else ())):
        item = _entry(k,'observed' if rows else 'unknown')
        if rows:
            item['detail'] = list(rows)
        findings.append(item)
    coverage = _aurvi_tr('No dispongo de contadores comparables por dispositivo y proceso en este intervalo.')
    if valid and counters:
        domains = (_aurvi_tr('dispositivo y proceso') if devices and processes else
                   _aurvi_tr('dispositivo; sin procesos comparables de tu sesión') if devices else
                   _aurvi_tr('proceso; sin dispositivos comparables') if processes else _aurvi_tr('ninguno con actividad registrada'))
        coverage=_aurvi_tr('Contadores útiles: {p0}. Los procesos visibles y los dispositivos se midieron en paralelo. No puedo vincular un proceso con un disco.').format(p0=domains)
        if counters.get('truncated') is True:
            coverage += _aurvi_tr(' La lista de procesos está recortada.')
        denied=counters.get('denied')
        if type(denied) is int and 0 < denied < 100000:
            coverage += _aurvi_tr(' Lecturas de procesos denegadas: {p0}.').format(p0=denied)
    findings.append(_entry('io_coverage','partial' if valid else 'unknown',value=coverage))
    desktop_gap = valid and io['state']=='high' and _aligned_desktop_gap(
        pulse, identity['boot'], identity['observed_boottime'], width, clocks)
    if desktop_gap:
        episode,revision=(_map(pulse).get(k) for k in ('episode','revision'))
        if (isinstance(episode,str) and re.fullmatch(r'vigia:health:pulse:[0-9]{1,12}',episode) and
                isinstance(revision,str) and re.fullmatch(r'vigia-transition:[0-9]{1,16}',revision)):
            window['focus']='storage-impact'
            window['vigia_target']={'subject':'health:pulse','episode':episode,'revision':revision,
                                    'checked_at':pulse['observed_at']}
    if valid:
        impact = (_aurvi_tr('Vigía registró una interrupción del pulso de plasmashell que coincidió con la espera alta. No demuestra que la E/S provocara el fallo ni que se congelara todo el escritorio.')
                  if desktop_gap else
                  _aurvi_tr('No se acreditó impacto en el escritorio en esta ventana. La espera por sí sola no demuestra un bloqueo ni una avería.'))
        findings.append(_entry('io_impact','warning' if desktop_gap else 'unknown',value=impact))
    operation=_map(observe_copy(counters)) if valid and observe_copy else {}
    status=operation.get('status')
    if status in ('advancing','no_advance'):
        pos,total,delta=(operation[k] for k in ('position_bytes','source_bytes','delta_bytes'))
        row=_entry('io_operation','observed',
            value=(_aurvi_tr('Copia local, PID {p0}: destino en {p1:.2f} de {p2:.2f} MiB. Avanzó {p3:.2f} MiB en {p4:.2f} s.').format(p0=operation['pid'], p1=pos / 1048576, p2=total / 1048576, p3=delta / 1048576, p4=operation['seconds'])
                   if delta else _aurvi_tr('Copia local, PID {p0}: el destino no avanzó en {p1:.2f} s.').format(p0=operation['pid'], p1=operation['seconds'])))
        device=operation.get('destination_device')
        row['detail']=[(_aurvi_tr('El destino se vincula en el sistema de archivos al dispositivo ')+device+'.'
                        if device else _aurvi_tr('El destino no se pudo vincular a un dispositivo de bloques único.')),
                       _aurvi_tr('Las posiciones no prueban finalización, datos persistidos ni que esta copia causó la presión.')]
        findings.append(row)
    else:
        explanation={'ambiguous':_aurvi_tr('Pude ver más de una copia; no elegí una como responsable.'),
                     'changed':_aurvi_tr('La copia o sus descriptores cambiaron entre lecturas; no se verificó avance.')}.get(status,
                     _aurvi_tr('La lectura acotada de esta sesión no identificó una copia regular inequívoca.'))
        findings.append(_entry('io_operation','unknown',value=explanation))
    if not valid:
        answer=_aurvi_tr('Aún no hay una ventana válida de Senses. No se puede atribuir la espera ni confirmar que haya pasado.')
    elif desktop_gap:
        advance = (_aurvi_tr('La copia avanzó durante la comprobación. ') if status=='advancing' else
                   _aurvi_tr('La copia no avanzó en la comprobación breve; eso no demuestra un bloqueo. ') if status=='no_advance' else
                   _aurvi_tr('No pude comprobar una copia concreta. '))
        answer=(_aurvi_tr('Vigía registró una interrupción del pulso de plasmashell durante la espera alta. ')+advance+
                _aurvi_tr('Investiga el hallazgo del pulso en Vigía antes de decidir qué hacer. No identifiqué la causa.'))
    elif status=='advancing':
        answer=(_aurvi_tr('La copia avanzó: la posición del destino aumentó {p0:.2f} MiB en {p1:.2f} s. ').format(p0=operation['delta_bytes'] / 1048576, p1=operation['seconds'])
                + (_aurvi_tr('Senses registró espera alta. ') if io['state']=='high' else _aurvi_tr('La ventana reciente no muestra espera alta. '))
                + _aurvi_tr('Si el equipo responde y no hay un aviso crítico, deja que siga y vuelve a medir si continúa la lentitud. No identifiqué la causa.'))
    elif status=='no_advance':
        answer=_aurvi_tr('No vi avance en esta comprobación breve. Eso no demuestra un bloqueo. Vuelve a medir si la tarea sigue sin responder.')
    elif io['state']=='high':
        answer=_aurvi_tr('Senses registró espera alta: {p0:.2f} % en {p1:.0f} s. ').format(p0=io['interval_pct'], p1=width)
        if devices:
            answer+=_aurvi_tr('Hay actividad de disco para acotar la investigación, pero no una causa demostrada. ')
        if processes:
            answer+=_aurvi_tr('Si reconoces una tarea que sigue avanzando, déjala terminar y comprueba la siguiente ventana.')
        elif devices:
            answer+=_aurvi_tr('Si el equipo sigue lento, comprueba si la espera persiste; esta lectura no justifica cerrar aplicaciones.')
        else:
            answer+=_aurvi_tr('Faltan datos para señalar un disco o proceso. Contrasta la siguiente ventana antes de intervenir.')
    else:
        answer=_aurvi_tr('La ventana reciente no muestra espera alta. Esto no confirma la causa ni el cierre del episodio anterior.')
    if valid and not desktop_gap and status not in ('advancing','no_advance'):
        answer+=_aurvi_tr(' No pude verificar el avance de una copia concreta.')
    opts = [_opt('performance','storage-window'), _opt('performance','verify-io',available=valid,
              reason='' if valid else _aurvi_tr('Hace falta una ventana de referencia válida.')), _opt('performance','open-vigia')]
    if desktop_gap:
        opts.insert(0,opts.pop())
    return answer,findings,opts,('partial' if valid else 'unknown'),window


_MEMORY_LABELS = {
    'recent':_aurvi_tr('Observación reciente'), 'sustained':_aurvi_tr('Condición sostenida'),
    'stable':_aurvi_tr('Condición estable en la ventana calificada'),
    'recovering':_aurvi_tr('En recuperación, todavía sin cierre'), 'insufficient':_aurvi_tr('Continuidad sin confirmar'),
}
_MEMORY_STATES = {'alert':_aurvi_tr('señal de memoria'),'ok':_aurvi_tr('sin señal'),'unknown':_aurvi_tr('intervalo sin cobertura')}
_MEMORY_CORRELATION = {
    'ASSOCIATED_GROWTH':_aurvi_tr('El aumento de RAM coincide con crecimiento observado en procesos muestreados.'),
    'ISOLATED_GROWTH':_aurvi_tr('Se observó crecimiento en procesos, sin aumento de RAM coincidente en esa medición.'),
    'MULTIPLE_CANDIDATES':_aurvi_tr('Vigía registró crecimiento en varios procesos muestreados.'),
    'SYSTEM_DEGRADATION':_aurvi_tr('Vigía registró ocupación elevada o ascendente del sistema.'),
    'STABLE':_aurvi_tr('No se observó crecimiento sostenido en las ventanas calificadas.'),
}


def _vigia_projections(*keys):
    # Same owner-checked bounded read and current-boot/episode projection as
    # the existing Vigía diagnostic. No journal scan or extra sample.
    try:
        from capsule_observe import evidence_projection, read_state, Unavailable
    except ImportError:
        return {}
    try:
        report=read_state('vigia.json')
        checks=report.get('checks')
        if not isinstance(checks,list):
            return {}
        rows={}
        for row in checks[:32]:
            if not isinstance(row,dict):
                continue
            key=row.get('id')
            if key in keys and key not in rows:
                projected=evidence_projection(report,row)
                if key=='health:pulse' and isinstance(projected,dict):
                    # Internal, never in Local/Guía payload; projection bound the boot/episode.
                    projected={**projected,'local_health':_map(row.get('functional_health'))}
                rows[key]=projected
        return rows
    except (OSError, ValueError, TypeError, AttributeError, Unavailable):
        return {}


def _memory_trajectory(projected, now):
    # Producer-qualified temporal facts are stronger than the raw series.
    # Sample order/coverage labels are descriptive only, not a new detector.
    observations={}
    fields=[]
    for key in ('memory','processes:memory'):
        record=_map(projected.get(key))
        stamp=record.get('observed_at')
        if (record.get('subject')!=key or record.get('boot_matches') is not True or
                not _num(stamp,10**10) or not 0<=now-stamp<=900):
            continue
        samples=[]
        for point in _list(record.get('samples'))[-4:]:
            point=_map(point)
            at=point.get('at')
            state=point.get('state')
            if (not _num(at,10**10) or not stamp-86400<=at<=stamp or
                    state not in _MEMORY_STATES or point.get('family') not in ('memory','unknown') or
                    (samples and at<=samples[-1]['at'])):
                continue
            samples.append(point)
        temporal=_map(record.get('temporal'))
        temporal_at=temporal.get('observed_at')
        if (not _num(temporal_at,10**10) or not 0<=now-temporal_at<=900 or
                temporal.get('continuity') not in _MEMORY_LABELS or record.get('coverage')=='unknown'):
            temporal={}
        if samples or temporal:
            observations[key]=(record,samples,temporal)
    main=observations.get('memory') or observations.get('processes:memory')
    if not main:
        return fields,False,False,False
    record,points,temporal=main
    continuity=temporal.get('continuity')
    patterns=set(x for x in _list(temporal.get('patterns')) if isinstance(x,str))
    rising='rising' in patterns
    sustained=continuity=='sustained' and record.get('state')=='alert'
    recovered=record.get('recovery')=='confirmed' and record.get('state')=='ok' and bool(points) and points[-1]['state']=='ok'
    labels=[]
    if continuity:
        labels.append(_aurvi_tr('Tramo calificado: ')+_MEMORY_LABELS[continuity].lower()+'.')
    if rising:
        labels.append(_aurvi_tr('Vigía calificó una tendencia ascendente.'))
    if 'recurrent' in patterns:
        labels.append(_aurvi_tr('Vigía calificó episodios recurrentes.'))
    if recovered:
        labels.append(_aurvi_tr('Vigía confirmó la recuperación de ese episodio; no confirma su causa.'))
    if not labels:
        labels.append(_aurvi_tr('Hay observaciones guardadas, pero su continuidad no está calificada.'))
    trend=_entry('memory_evolution','observed',value=' '.join(labels))
    if points:
        names=' → '.join(_MEMORY_STATES[p['state']] for p in points)
        title=_aurvi_tr('Observaciones de memoria') if record['subject']=='memory' else _aurvi_tr('Señales de procesos')
        trend['detail']=[f'{title}: {names}.']
        if any(p['state']=='unknown' or p['family']=='unknown' for p in points):
            trend['detail'].append(_aurvi_tr('No se infiere continuidad a través de una ventana sin cobertura.'))
    fields.append(trend)
    process_codes=[]
    for key in ('processes:memory','memory'):
        other=observations.get(key)
        if not other or not other[1]:
            continue
        last=other[1][-1]
        stamp=last.get('correlation_at')
        code=last.get('correlation')
        # Use only the latest aligned correlation while still fresh. An older
        # valid result is not assumed current when the newest sample has gaps.
        if (last.get('state')!='unknown' and last.get('aligned') is True and _num(stamp,10**10) and
                0<=now-stamp<=900 and stamp<=other[0]['observed_at'] and code in _MEMORY_CORRELATION):
            process_codes.append(code)
            break
    if process_codes:
        fields.append(_entry('memory_correlation','observed',value=_MEMORY_CORRELATION[process_codes[0]]+
            _aurvi_tr(' Es una relación en la muestra, no prueba qué aplicación causa la presión.')))
    return fields,rising,sustained,recovered


def _memory_headroom(call, projected):
    memory,_=call('system.memory',{'include_swap':True})
    snapshot,_=call('system.resources',{})
    signal=_map(_map(snapshot.get('signals')).get('memory'))
    state=signal.get('state')
    available,total=memory.get('available_bytes'),memory.get('total_bytes')
    has_ram=_num(total,2**63-1) and total>0 and _num(available,total)
    valid_wait=state in _WAIT_STATES and _num(signal.get('interval_pct'))
    swap=_map(memory.get('swap'))
    st,su=swap.get('total_bytes'),swap.get('used_bytes')
    has_swap=_num(st,2**63-1) and _num(su,st)
    findings=[_entry('ram_headroom','observed' if has_ram else 'unknown',
                     measured=round(available/1024**3,2) if has_ram else None,unit='gib'),
              _entry('memory_wait',_WAIT_STATES[state] if valid_wait else 'unknown',
                     measured=round(signal['interval_pct'],2) if valid_wait else None,unit='percent'),
              _entry('swap_used','observed' if has_swap else 'unknown',
                     measured=round(su/1024**3,2) if has_swap else None,unit='gib',
                     value=(_aurvi_tr('{p0:.2f} GiB de {p1:.2f} GiB. Intercambio en uso no implica actividad de paginación.').format(p0=su / 1024 ** 3, p1=st / 1024 ** 3)
                            if st else _aurvi_tr('No hay intercambio configurado.')) if has_swap else None)]
    ram=_aurvi_tr('Hay {p0:.1f} GiB de RAM disponible. ').format(p0=available / 1024 ** 3) if has_ram else _aurvi_tr('No pude medir el margen de RAM. ')
    if not valid_wait:
        explanation=_aurvi_tr('Sin una ventana vigente de espera no puedo distinguir uso normal de presión. No cierres aplicaciones solo por su consumo.')
    elif state=='high':
        explanation=_aurvi_tr('Hay tareas que esperan memoria. Si notas lentitud, revisa la evolución y los procesos del hallazgo de Vigía antes de intervenir.')
    elif state=='low':
        explanation=_aurvi_tr('La espera fue baja. La memoria ocupada o el intercambio no justifican cerrar aplicaciones en esta ventana.')
    else:
        explanation=_aurvi_tr('La espera tiene nivel intermedio; observa la evolución antes de intervenir.')
    basis={'memory_full':_aurvi_tr('tareas bloqueadas simultáneamente'), 'memory_some':_aurvi_tr('al menos una tarea en espera')}.get(signal.get('basis'))
    pressure=(_aurvi_tr('Presión medida: {p0:.2f} % de la ventana').format(p0=signal['interval_pct']) +
              (f" ({basis})" if basis else "") + ". ") if valid_wait else ""
    history,rising,sustained,recovered=_memory_trajectory(projected,time.time())
    findings.extend(history)
    if valid_wait and state=='high' and (rising or sustained):
        advice=_aurvi_tr(' Guarda el trabajo; si la lentitud continúa, evita abrir tareas pesadas y comprueba la siguiente ventana antes de intervenir.')
    elif valid_wait and state=='low' and rising:
        advice=_aurvi_tr(' Vigía registró un aumento, pero la espera actual fue baja. Posponer una intervención y volver a comprobar si notas lentitud es más proporcionado.')
    elif valid_wait and state=='low' and recovered:
        advice=_aurvi_tr(' Vigía confirmó el cierre del episodio anterior. No hace falta actuar por ese episodio.')
    elif not valid_wait and history:
        advice=_aurvi_tr(' La evolución guardada no sustituye una lectura de presión actual.')
    else:
        advice=''
    opts=[_opt('performance','memory-resident'),_opt('performance','open-vigia')]
    evolution=next((item.get('value','') for item in history if item.get('id')=='memory_evolution'),'')
    changes=(_aurvi_tr('Qué cambió: ')+evolution+' ') if evolution else _aurvi_tr('Qué cambió: faltan observaciones comparables para establecerlo. ')
    return ram+pressure+changes+explanation+advice,findings,opts,('partial' if has_ram or valid_wait or has_swap or history else 'unknown'),{'focus':'memory'}


def _memory_resident(call):
    # Use the existing user-scoped action and project only names and RSS, never
    # paths, commands, PID identities or counts of entire applications.
    data,_=call('system.processes', {'scope':'user','sort':'rss','limit':5,'sample_ms':100})
    lines=[]
    if data.get('scope')=='user' and data.get('sort')=='rss':
        for row in _list(data.get('processes'))[:5]:
            row=_map(row)
            name=row.get('name')
            rss=row.get('rss_bytes')
            if (not isinstance(name,str) or not 1<=len(name)<=64 or not name.isprintable()
                    or not _num(rss,2**63-1)):
                continue
            lines.append(f'{name}: {rss/1024**2:.0f} MiB RSS')
    info=_entry('rss','observed' if lines else 'unknown',
                value=_aurvi_tr('Hasta cinco procesos visibles de tu sesión.') if lines else _aurvi_tr('No obtuve una lista comparable.'))
    if lines:
        info['detail']=lines
    return (_aurvi_tr('La lectura RSS incluye memoria compartida: no la sumes como consumo exclusivo ni la uses para identificar qué aplicación causa presión. Si Vigía detectó un crecimiento, abre ese hallazgo para revisar su evolución y su cobertura.'),
            [info],[_opt('performance','memory-headroom'),_opt('performance','open-vigia')],
            'partial' if lines else 'unknown',{'focus':'memory','reading':'resident'})


def _performance(call,step,option,baseline):
    if step=='investigate' and option=='memory-resident':
        return _memory_resident(call)
    if step=='investigate' and option=='storage-window':
        return _storage_window(call)
    if step=='investigate' and option=='verify-io':
        # Preserve the caller's exact reference, including when coverage failed.
        row,_=call('system.resources.verify',baseline)
        reason=row.get('reason')
        state={'improved':'improved','persists':'persisting'}.get(row.get('verification'),'unknown')
        messages={
            'improved':_aurvi_tr('La espera fue baja en una ventana posterior sin solapamiento. Eso no confirma el cierre del episodio.'),
            'persisting':_aurvi_tr('La espera sigue alta en una ventana posterior comparable. Revisa si la tarea afectada avanza antes de intervenir.'),
            'not_later':_aurvi_tr('Todavía no hay un intervalo posterior sin solapamiento. Puedes comprobar de nuevo tras el muestreo normal.'),
            'identity_changed':_aurvi_tr('Cambió la generación de Senses. Hace falta tomar otra referencia, no insistir con esta.'),
            'no_window':_aurvi_tr('No hay una ventana reciente de Senses; la recuperación sigue sin comprobar.'),
        }
        trusted = state in ('improved','persisting')
        sample=_map(row.get('sample'))
        measured=sample.get('measured')
        duration=sample.get('seconds')
        quantified=_num(measured) and _num(duration,55) and duration>=20 and sample.get('basis') in ('tasks','all')
        answer=messages.get(state,messages.get(reason,_aurvi_tr('La ventana posterior no permite confirmar recuperación.')))
        if quantified:
            qualifier=_aurvi_tr('al menos una tarea esperó') if sample['basis']=='tasks' else _aurvi_tr('todas las tareas no ociosas esperaron')
            answer+=_aurvi_tr(' En {p0:.0f} segundos, {p1} durante el {p2:.2f} % del intervalo.').format(p0=duration, p1=qualifier, p2=measured)
        return answer, [
            _entry('recovery',state,measured=measured if quantified else None,unit='percent')],[
              _opt('performance','storage-window'),
              _opt('performance','verify-io',available=reason!='identity_changed',
                   reason=_aurvi_tr('Toma una referencia nueva.') if reason=='identity_changed' else ''),
              _opt('performance','open-vigia')],('partial' if trusted else 'unknown'),(
                 {'focus':'storage'} if reason=='identity_changed' else {'window':baseline,'focus':'storage'})
    extra={}
    findings=[]
    pressure,_=call('system.resources',{})
    signals=_map(pressure.get('signals'))
    for field,ident in (('cpu','cpu_wait'),('io','io_wait'),('memory','memory_wait')):
        reading=_map(signals.get(field))
        ratio=reading.get('interval_pct')
        state=_WAIT_STATES.get(reading.get('state'),'unknown')
        findings.append(_entry(ident,state if _num(ratio) else 'unknown',
            measured=round(ratio,2) if _num(ratio) else None,unit='percent'))
    io=_map(signals.get('io'))
    if (_num(pressure.get('observed_boottime'),10**10) and
        isinstance(pressure.get('boot'),str) and isinstance(pressure.get('epoch'),str) and
        io.get('state') in _WAIT_STATES):
        extra['window']={key:pressure[key] for key in ('boot','epoch','observed_boottime')}
    memory,_=call('system.memory',{'include_swap':True})
    used=memory.get('used_percent')
    findings.append(_entry('ram','observed' if _num(used) else 'unknown',
                           measured=round(used,2) if _num(used) else None,unit='percent'))
    known=sum(x['state']!='unknown' for x in findings)
    high=next((x['title'] for x in findings if x['state']=='warning'),None)
    answer=(_aurvi_tr('{p0}: hay espera alta medida. Esto no atribuye la causa a una aplicación ni prueba que el escritorio se haya degradado.').format(p0=high)
            if high else _aurvi_tr('No hay espera alta en las señales medidas. Un uso alto de RAM no demuestra presión.')
            if known==len(findings) else
            _aurvi_tr('Tengo datos parciales de recursos. No puedo concluir cómo está la presión sin una ventana comparable.')
            if known else _aurvi_tr('No dispongo de evidencia local suficiente sobre rendimiento.'))
    if step=='investigate' and option=='pressure-detail':
        rows,_=call('system.processes',{'scope':'user','sort':'cpu','limit':5,'sample_ms':280})
        valid=[]
        for raw in _list(rows.get('processes'))[:5]:
            item=_map(raw); label=item.get('name'); pct=item.get('cpu_percent')
            if isinstance(label,str) and _num(pct,100000) and re.fullmatch(r'[\w.+ -]{1,36}',label):
                valid.append(_aurvi_tr('{p0}: {p1:.1f} % de un núcleo').format(p0=label, p1=pct))
        findings.append(_entry('processes','observed' if valid else 'unavailable',
            measured=len(valid) if valid else None,unit='count',value='; '.join(valid)))
        answer=(_aurvi_tr('Medí actividad en tu sesión. Los procesos activos son pistas, no atribución causal.') if valid
                else _aurvi_tr('No hay procesos de tu sesión comparables en esta muestra. No atribuí la causa.'))
    opts=[_opt('performance','pressure-detail'),_opt('performance','storage-window'),_opt('performance','memory-headroom'),
          _opt('performance','verify-io',available='window' in extra,
          reason='' if 'window' in extra else _aurvi_tr('Hace falta una primera ventana reciente.')),
          _opt('performance','open-vigia')]
    return answer,findings,opts,('complete' if known==4 else 'partial' if known else 'unknown'),extra


def _storage(call,step,option,baseline):
    disk,_=call('system.disk',{'scope':'root'})
    root=next((x for x in _list(disk.get('volumes')) if isinstance(x,dict) and x.get('mount')=='/'),{})
    free=root.get('available_bytes')
    used=root.get('used_percent')
    valid=_num(free,2**63-1) and _num(used)
    findings=[_entry('filesystem','observed' if valid else 'unknown')]
    if valid:
        findings.append(_entry('capacity','observed',measured=round(free/1024**3,2),unit='gib'))
    answer=(_aurvi_tr('El sistema tiene {p0:.1f} GiB disponibles ({p1:.0f} % utilizado). El espacio no explica por sí solo una espera de disco.').format(p0=free / 1024 ** 3, p1=used)
            if valid else _aurvi_tr('No pude determinar el espacio del sistema. No se recomienda borrar nada con esa evidencia.'))
    coverage='complete' if valid else 'unknown'
    if step=='investigate':
        detail,_=call('system.disk.breakdown',{'mount':'/'})
        if not detail:
            findings.append(_entry('allocation','unavailable'))
            answer=_aurvi_tr('El inventario limitado no pudo recorrer este sistema de archivos; no entré en otra unidad ni propongo borrar archivos.')
            coverage='partial' if valid else 'unknown'
        else:
            partial=detail.get('coverage')!='complete'
            findings.append(_entry('allocation','partial' if partial else 'observed',
                                   value=_aurvi_tr('Inventario local acotado. No incluye otros montajes.')))
            extra_details=detail.get('directories')
            if isinstance(extra_details, list):
                groups=[]
                for item in extra_details[:8]:
                    path=item.get('path') if isinstance(item,dict) else None
                    if isinstance(path,str) and path.startswith('/') and len(path)<=250 and not any(ord(c)<32 for c in path):
                        allocated=item.get('allocated_bytes')
                        groups.append({'path':path,'allocated_bytes':int(allocated) if _num(allocated,2**63-1) else None})
                if groups:
                    findings[-1]['detail']=groups
            coverage='partial' if partial else 'complete'
            answer=_aurvi_tr('Inspeccioné el espacio sin borrar nada. El resultado es una cobertura acotada y no recomienda una limpieza automática.')
    return answer,findings,[_opt('storage','space-breakdown',available=valid,
        reason='' if valid else _aurvi_tr('Hace falta identificar el sistema de archivos.'))],coverage,{}


def _security(call,step,option,baseline):
    data,source=call('system.updates',{})
    count=data.get('count')
    fresh=_num(count,1000000) and source.get('stale') is False
    findings=[_entry('update_cache','observed' if fresh else 'unknown',
              measured=count if fresh else None,unit='count',
              value=_aurvi_tr('Índice local vigente') if fresh else _aurvi_tr('Índice ausente, desactualizado o sin cobertura'))]
    if fresh and step=='investigate':
        packages=[]
        for raw in _list(data.get('packages'))[:12]:
            row=_map(raw)
            keys=('name','installed','available')
            if all(isinstance(row.get(k),str) and re.fullmatch(r'[A-Za-z0-9@._+~:-]{1,100}',row[k]) for k in keys):
                packages.append({k:row[k] for k in keys})
        if packages:
            findings[-1]['detail']=packages
    if fresh:
        answer=(_aurvi_tr('La revisión local ve {p0} actualizaciones pendientes. Esto no equivale a una auditoría de vulnerabilidades, ni prueba compatibilidad, firma o instalación.').format(p0=count))
    else:
        answer=_aurvi_tr('No tengo una revisión vigente de actualizaciones. No puedo afirmar que el equipo esté al día ni que no haya riesgos.')
    return answer,findings,[_opt('security','review-updates'),_opt('security','system-update')],'partial',{}


def _stability(call,step,option,baseline):
    findings=[]; supported=0; failures=0; observed=[]
    for scope in ('system','user'):
        data,_=call('system.services.failed',{'scope':scope})
        if isinstance(data.get('services'),list) and scope in _list(data.get('scopes')):
            count=len(data['services']); supported+=1;failures+=count
            names=[]
            for item in data['services'][:16]:
                row=_map(item);unit=row.get('unit')
                if isinstance(unit,str) and re.fullmatch(r'[a-zA-Z0-9_.@:-]{1,185}',unit) and not unit.startswith('-') and row.get('scope')==scope:
                    if len(names)<5:names.append(unit)
                    at=row.get('checked_at')
                    if type(at) in (int,float) and 0<at<=time.time()+60:
                        ref={'scope':scope,'unit':unit,'checked_at':at}
                        invocation=row.get('invocation')
                        if isinstance(invocation,str) and re.fullmatch(r'[a-f0-9]{32}',invocation):ref['invocation']=invocation
                        observed.append(ref)
            findings.append(_entry(scope+'_scope','warning' if count else 'observed',
                                   measured=count,unit='count',value=', '.join(names) if step=='investigate' else None))
        else:
            findings.append(_entry(scope+'_scope','unknown'))
    answer=(_aurvi_tr('Observé {p0} servicios fallidos en {p1} de 2 ámbitos. Falta comprobar su impacto; no los reinicié.').format(p0=failures, p1=supported)
            if failures else _aurvi_tr('No hay fallos en los ámbitos observados; los ámbitos sin cobertura siguen sin comprobar.')
            if supported else _aurvi_tr('No pude consultar los servicios del sistema ni de la sesión. No puedo concluir que estén sanos.'))
    return answer,findings,[_opt('stability','inspect-failed-services')],('complete' if supported==2 else 'partial' if supported else 'unknown'),{'observed_services':observed}


_TITLES.update(link_carrier=_aurvi_tr('Señal de enlace'), link_negotiation=_aurvi_tr('Negociación de IPv4'), link_external=_aurvi_tr('DNS e Internet'))


def _connectivity(call,step,option,baseline):
    value,_=call('system.network',{})
    connected, state=value.get('connected'), value.get('state')
    connected_states=frozenset(('connected','connected-local','connected-site','connected-global'))
    inactive_states=frozenset(('disconnected','connecting','disconnecting','asleep'))
    link_ok=connected is True and isinstance(state,str) and state in connected_states
    link_down=connected is False and isinstance(state,str) and state in inactive_states
    findings=[_entry('link','connected' if link_ok else 'disconnected' if link_down else 'unknown')]
    kinds={'wifi':'Wi-Fi','ethernet':'Ethernet','wwan':_aurvi_tr('red móvil')}
    if link_ok:
        known=sorted({kinds[k] for row in _list(value.get('interfaces'))[:32]
                      if isinstance((k:=_map(row).get('type')),str) and k in kinds})
        if known:
            findings.append(_entry('link_type','observed',value=', '.join(known)))
    route=value.get('default_gateway')
    try:
        defined=isinstance(route,str) and bool(ipaddress.IPv4Address(route))
    except ValueError:
        defined=False
    if link_ok:
        proof=_map(value.get('link_evidence'))
        bound=defined and proof.get('linked_route4') is True
        carrier=proof.get('carrier') is True
        lease=bound and proof.get('dhcp4') is True
        dns=bound and proof.get('dns4_configured') is True
        findings.extend([
            _entry('link_carrier','observed' if carrier else 'unknown',
                   value=_aurvi_tr('El controlador confirma portadora.') if carrier else _aurvi_tr('No se obtuvo una confirmación de portadora.')),
            _entry('link_negotiation','observed' if lease else 'unknown',
                   value=_aurvi_tr('DHCP concedió la dirección IPv4 del enlace con la ruta.') if lease else
                         _aurvi_tr('No se acreditó una concesión DHCP asociada a la ruta. IPv4 podría ser manual.')),
            _entry('link_route','observed' if defined else 'unknown',
                   value=(_aurvi_tr('El núcleo y NetworkManager coinciden en la ruta IPv4 predeterminada del enlace.') if bound else
                          _aurvi_tr('Hay una puerta de enlace IPv4 registrada, sin vincular al enlace.') if defined else
                          _aurvi_tr('No se confirmó una puerta de enlace IPv4; IPv6 no se comprobó.'))),
            _entry('link_external','partial' if dns else 'unknown',
                   value=(_aurvi_tr('DNS configurado para esa salida; no se consultó ningún nombre.') if dns else
                          _aurvi_tr('No se acreditó la configuración DNS de esa salida.'))+_aurvi_tr(' Internet no probado.'))
        ])
        summary = (_aurvi_tr('El enlace está activo y el controlador confirma portadora. ') if carrier else
                   _aurvi_tr('NetworkManager ve un enlace local activo. '))
        if lease:
            summary += _aurvi_tr('Obtuvo IPv4 por DHCP. ')
        summary += (_aurvi_tr('La ruta IPv4 coincide en el núcleo y NetworkManager. ') if bound else
                    _aurvi_tr('También consta una salida IPv4, sin vincular al enlace. ') if defined else _aurvi_tr('No confirmé una salida IPv4. '))
        answer=summary+(_aurvi_tr('Hay DNS configurado, sin probar resolución ni Internet.') if dns else _aurvi_tr('Esto no verifica Internet ni DNS.'))
    elif link_down and state in ('connecting','disconnecting'):
        answer=_aurvi_tr('NetworkManager está cambiando el estado del enlace. Vuelve a comprobarlo antes de intervenir.')
    elif link_down and state=='asleep':
        answer=_aurvi_tr('NetworkManager informa que la red está inactiva. Comprueba si la dejaste desactivada; no hay evidencia sobre Internet ni el proveedor.')
    elif link_down:
        answer=_aurvi_tr('NetworkManager no ve un enlace local activo. Comprueba cable o Wi-Fi antes de investigar el proveedor.')
    else:
        answer=_aurvi_tr('No pude comprobar el estado de NetworkManager. No puedo decir que la red esté caída ni que funcione; esta lectura no cambia la conexión.')
    return answer,findings,[_opt('connectivity','recheck-link')],('partial' if link_ok or link_down else 'unknown'),{'focus':'connectivity'}



_RUN={'performance':_performance,'storage':_storage,'security':_security,'stability':_stability,'connectivity':_connectivity}


def _valid_baseline(value):
    return (isinstance(value,dict) and set(value)=={'boot','epoch','observed_boottime'} and
            all(isinstance(value[k],str) and re.fullmatch(r'[a-f0-9-]{12,64}',value[k]) for k in ('boot','epoch')) and
            _num(value['observed_boottime'],10**10) and value['observed_boottime']>0)


def handle(payload,request_id,*,origin='local',dispatcher=None):
    if origin=='guide':
        if isinstance(payload,dict) and set(payload)=={'procedure','step'} and payload['step']=='assess':
            return assess_for_guide(payload['procedure'],request_id,dispatcher=dispatcher)
        return _out(None,request_id,'not_available','unknown',_aurvi_tr('Guía solo puede evaluar estos procedimientos.'),[],[])
    if (origin!='local' or not isinstance(request_id,str) or not _REQUEST.fullmatch(request_id)
            or not isinstance(payload,dict) or payload.get('procedure') not in PROCEDURES
            or payload.get('step') not in ('assess','investigate')):
        return _out(None,request_id,'invalid','unknown',_aurvi_tr('La solicitud no corresponde a un procedimiento disponible.'),[],[])
    proc,step=payload['procedure'],payload['step']
    option=payload.get('option')
    if step=='assess':
        valid=set(payload)=={'procedure','step'}
    else:
        valid=(isinstance(option,str) and option in READ_OPTIONS[proc] and set(payload)==
               ({'procedure','step','option','baseline'} if option=='verify-io' else {'procedure','step','option'}))
        if valid and option=='verify-io':
            valid=_valid_baseline(payload.get('baseline'))
    if not valid:
        return _out(proc,request_id,'invalid','unknown',_aurvi_tr('La opción o la referencia no son válidas. No se ejecutó ninguna operación.'),[],[])
    deadline=time.monotonic()+7
    def call(action,params):
        return _action(action,params,request_id,deadline,dispatcher)
    if proc=='performance' and step=='investigate' and option=='storage-window':
        from capsule_actions import observe_copy_progress
        projections=_vigia_projections('pressure:io','health:pulse') if dispatcher is None else {}
        text,findings,options,coverage,extra=_storage_window(call,observe_copy_progress if dispatcher is None else None,
            pulse=projections.get('health:pulse'),clocks=_local_clocks() if projections.get('health:pulse') else None)
        if dispatcher is None:
            history=_io_trajectory(projections.get('pressure:io'),time.time())
            findings.extend(history)
            if history and coverage=='unknown':
                coverage='partial'
    elif proc=='performance' and step=='investigate' and option=='memory-headroom':
        # Test doubles explicitly exercise the pure trajectory adapter instead
        # of inadvertently reading the executable account's reports.
        text,findings,options,coverage,extra=_memory_headroom(call, _vigia_projections('memory','processes:memory') if dispatcher is None else {})
    else:
        text,findings,options,coverage,extra=_RUN[proc](call,step,option,payload.get('baseline'))
    return _out(proc,request_id,'assessed' if step=='assess' else 'investigated',coverage,text,findings,options,**extra)


def assess_for_guide(procedure,request_id,*,dispatcher=None):
    view=handle({'procedure':procedure,'step':'assess'},request_id,dispatcher=dispatcher)
    data=view['data']
    safe=[]
    for f in data['findings']:
        if f['id'] not in FINDING_IDS or f['state'] not in FINDING_STATES:
            continue
        row={'id':f['id'],'state':f['state']}
        if f.get('unit') in ('percent','count','gib') and _num(f.get('measured'),2**63-1):
            row['measured']=f['measured']
            row['unit']=f['unit']
        safe.append(row)
    return {'ok':view['ok'],'status':view['status'],'action':view['action'],'request_id':request_id,
            'data':{'phase':data['phase'],'procedure':data['procedure'],'coverage':data['coverage'],
                    'findings':safe,
                    'available':[option['id'] for option in data['options'] if option['available']]}}

