"""Bounded Linux pressure evidence; no polling, provider, or process attribution."""
from aurvios_messages import _ as _aurvi_tr
from pathlib import Path
import math

IO_HIGH = 5.0
IO_LOW = 1.0
MIN_INTERVAL = 180
MAX_INTERVAL = 450

def pressure(read):
    out = {}
    for resource, level in (('io', 'full'), ('cpu', 'some'), ('memory', 'some')):
        try:
            lines = read('pressure/' + resource).splitlines()
            line, = [s.split()[1:] for s in lines if s.split()[:1] == [level]]
            fields = dict(x.split('=', 1) for x in line)
            val = float(fields['avg60'])
            if not math.isfinite(val) or not 0 <= val <= 100:
                raise ValueError('invalid PSI')
            out[resource] = val
        except (OSError, ValueError, KeyError):
            out[resource] = None
    return out

def senses_context():
    try:
        from capsule_senses import Store, DEFAULT_DIR
        report=Store(DEFAULT_DIR).read()
        status=report.get('resources')
        return {**status,'boot':report['boot_id'],'epoch':report['epoch']} if status else None
    except (OSError,ValueError,ImportError):
        return None

def storage(now, periodic, prior, read=None, sensed=None):
    if read is None:
        read = lambda name: Path('/proc', name).read_text()
    observed = pressure(read)
    value = observed['io']
    try:
        boot = read('sys/kernel/random/boot_id').strip() or None
    except OSError:
        boot = None
    old = prior.get('periodic_sample') or {}
    old_value, old_time = old.get('io'), old.get('time')
    comparable = bool(boot and old.get('boot') == boot and
                      type(old_value) in (float, int) and type(old_time) in (float, int) and
                      MIN_INTERVAL <= now-old_time <= MAX_INTERVAL)
    prior_open = bool(boot and old.get('boot') == boot and old.get('open') is True)
    # Gaps and interactive probes never close or open the persisted incident.
    if not periodic or value is None or not boot:
        status = 'unknown'
    elif value >= IO_HIGH and (prior_open or comparable and old_value >= IO_HIGH):
        status = 'alert'
    elif value < IO_LOW and comparable and old_value < IO_LOW:
        status = 'ok'
    else:
        status = 'unknown'  # baseline insufficient or an inconclusive transition
    period = dict(boot=boot, time=now, io=value) if periodic and boot else old
    result = {'id':'pressure:io', 'status':status, 'severity':'warning' if status=='alert' else status,
              'coverage_only':True, 'attention':status=='alert', 'psi_avg60_pct':observed,
              'periodic_sample':period, 'source':'/proc/pressure', 'scope':'system'}
    if sensed:
        signals=sensed.get('signals',{})
        signal=signals.get('io',{})
        confirmed=signal.get('state')
        if periodic:
            if confirmed in ('high','low'):
                status='alert' if confirmed=='high' else 'ok'
            else:
                status='unknown'
            result.update(status=status, severity='warning' if status=='alert' else status,
                          attention=status=='alert')
        result['senses_resources']=sensed
        detail=sensed.get('io_detail')
        if detail:
            result['io_detail']=detail
    if periodic and boot:
        # Detect every high PSI window but separately qualify user attention.
        # Busy devices and an adjacent high window are common during productive I/O.
        old_reason=prior.get('attention_reason')
        previous=prior.get('senses_resources') or {}
        same_epoch=bool(not sensed or not previous or (sensed.get('boot')==previous.get('boot') and sensed.get('epoch')==previous.get('epoch')))
        continued=bool(old.get('boot')==boot and old.get('attention_open') is True and same_epoch
                       and old_reason in ('severe_pressure','device_stall','covered_meaningful_attention'))
        consequence=(sensed or {}).get('io_consequence') or {}
        signal=(sensed or {}).get('signals',{}).get('io',{})
        width, detail=diagnostic_io_window(sensed or {}, result.get('io_detail') or {})
        coverage=bool(sensed and sensed.get('boot')==boot and width is not None)
        device_coverage=bool(coverage and detail and consequence.get('coverage') is True)
        stall=bool(device_coverage and type(consequence.get('stalled_confirmed')) is int and consequence['stalled_confirmed']>0)
        severe=bool(coverage and signal.get('basis')=='io_full' and signal.get('adjacent_severe') is True
                    and type(signal.get('interval_pct')) in (int,float) and signal['interval_pct']>=40
                    and type(signal.get('short_pct')) in (int,float) and signal['short_pct']>=40)
        # If Senses is absent, use only two comparable extreme global readings.
        if not sensed and not previous:
            severe=bool(comparable and value is not None and value>=40 and old_value>=40)
        # Only fresh observed progress or a fresh nonsevere complete window can withdraw
        # a preceding meaningful device alert; missing coverage is not recovery.
        progress=bool(device_coverage and consequence.get('progress_observed') is True
                      and consequence.get('stalled_candidates')==0)
        qualifying=bool(stall or severe)
        pending_stall=bool(device_coverage and type(consequence.get('stalled_candidates')) is int and consequence['stalled_candidates']>0)
        high_candidate=bool(coverage and signal.get('basis')=='io_full' and type(signal.get('interval_pct')) in (int,float) and signal['interval_pct']>=40)
        prior_stall=(old.get('attention_basis')=='stall' or old_reason=='device_stall')
        current_positive_quiet=bool(status=='alert' and not qualifying and not pending_stall and not high_candidate
                                    and (coverage or (not sensed and not previous and comparable))
                                    and (not continued or not prior_stall or device_coverage))
        keep=bool(continued and status=='alert' and not qualifying and not current_positive_quiet)
        result['attention']=bool(status=='alert' and (qualifying or keep))
        result['attention_reason']=('confirmed_low' if status=='ok' else 'device_stall' if stall and status=='alert' else
            'severe_pressure' if severe and status=='alert' else 'covered_meaningful_attention' if keep else
            'working_progress' if progress and current_positive_quiet else 'pressure_without_impact' if current_positive_quiet
            else 'pending_consequence' if status=='alert' else 'unknown')
        result['attention_withdrawn']=bool(current_positive_quiet)
        period['attention_open']=bool(status!='ok' and (result['attention'] or (continued and status=='unknown')))
        if period['attention_open'] and sensed:period['attention_epoch']=sensed.get('epoch')
        if period['attention_open']:period['attention_basis']='stall' if stall else 'severe' if severe else old.get('attention_basis')
        if status=='alert' and qualifying:
            result['io_consequence_verified']={'persistent_stall':stall,'severe_full_pressure':severe}
    if periodic and boot:
        # The periodic fallback inherits the final evidence decision, including Senses.
        period['open'] = (prior_open or status == 'alert') and status != 'ok'
    if status=='alert' and sensed and sensed['signals']['io']['state']=='high':
        signal=sensed['signals']['io']
        qualifier = (_aurvi_tr('al menos una tarea esperó por E/S, con cola de dispositivo observada')
                     if signal.get('basis')=='io_some_and_device_queue' else
                     _aurvi_tr('todas las tareas no ociosas esperaron por E/S'))
        result['message']=(_aurvi_tr('Presión de E/S sostenida: {percent:.1f} % del intervalo de {seconds:.0f} s: {qualifier}.').format(percent=signal['interval_pct'],seconds=sensed['interval_seconds'],qualifier=qualifier))
    elif value is None:
        result['message'] = _aurvi_tr('No se pudo medir la espera de E/S.')
    elif status == 'alert':
        result['message'] = _aurvi_tr('Espera de E/S sostenida: {value:.1f} % del último minuto con todas las tareas no ociosas bloqueadas por E/S.').format(value=value)
    elif status == 'ok':
        result['message'] = (_aurvi_tr('Espera de E/S baja en el intervalo comprobado ({percent:.1f} %).').format(percent=sensed['signals']['io']['interval_pct'])
                             if sensed else _aurvi_tr('Espera de E/S baja en dos muestras comparables ({value:.1f} % en la última).').format(value=value))
    else:
        result['message'] = _aurvi_tr('Espera de E/S en la última muestra: {value:.1f} % (PSI full, un minuto). No confirma por sí sola un episodio ni su recuperación.').format(value=value)
    if result.get('attention') and (result.get('io_consequence_verified') or {}).get('persistent_stall'):
        result['message'] = _aurvi_tr('Una cola de almacenamiento no mostró operaciones de datos completadas en dos ventanas consecutivas. Comprueba si la operación sigue avanzando; no implica avería del disco.')
    elif result.get('attention') and (result.get('io_consequence_verified') or {}).get('severe_full_pressure'):
        result['message'] = _aurvi_tr('La espera global de E/S es intensa y persistente. Comprueba si las aplicaciones responden; no cierres una operación que sigue avanzando.')
    # With a valid Senses window, a slow moving average cannot revive stale advice.
    if (sensed and sensed['signals']['io']['state']=='high') or (
            not sensed and ((value is not None and value >= IO_HIGH) or status == 'alert')):
        detail=result.get('io_detail') or {}
        if detail.get('devices') or detail.get('processes'):
            result['recommendation'] = (_aurvi_tr('Ya comparé la actividad de los dispositivos y los procesos visibles. Si tu operación sigue avanzando, déjala terminar y luego pulsa Comprobar recuperación. No cierres una aplicación basándote solo en que aparece en la muestra.'))
        else:
            result['recommendation'] = (_aurvi_tr('Si tu operación sigue avanzando, déjala terminar. Vigía seguirá midiendo. Esta ventana no basta para identificar qué debes interrumpir.'))
        result['uncertainty'] = (_aurvi_tr('Los dispositivos y los procesos observados coinciden en la ventana; no demuestran que un proceso accediera a un dispositivo concreto ni que haya avería.')
                                 if result.get('io_detail') else
                                 _aurvi_tr('La medición es global: no identifica el dispositivo o proceso responsable, ni demuestra daño del disco.'))
    return result


def memory_early(previous, sensed, memory, periodic, now):
    """Quiet evidence only, using existing natural ticks and PSI windows."""
    prior = previous.get('early_trend') or {}
    if not periodic:
        return {**prior, 'rising': False} if prior else {}
    sensed = sensed or {}
    boot, epoch = sensed.get('boot'), sensed.get('epoch')
    signal = (sensed.get('signals') or {}).get('memory') or {}
    ratio, observed = signal.get('interval_pct'), sensed.get('observed_boottime')
    width = sensed.get('interval_seconds')
    facts = memory.get('memory_evidence') or {}
    total, available = facts.get('total_mib'), facts.get('available_mib')
    finite = lambda x: type(x) in (int, float) and math.isfinite(x)
    if (memory.get('status') != 'ok' or signal.get('state') not in ('low','intermediate')
            or not isinstance(boot, str) or not boot
            or not isinstance(epoch, str) or not epoch
            or not all(finite(x) for x in (ratio, observed, width, total, available, now))
            or not (0 <= ratio <= 100 and observed >= 0 and 25 <= width <= 45 and 0 <= available <= total and total > 0)):
        return {}
    current = {'tick': now, 'sample': observed, 'window_s': width, 'psi': ratio,
               'available_pct': 100 * available / total}
    history = prior.get('samples') or []
    if any(not isinstance(x, dict) or not all(finite(x.get(k)) for k in current) for x in history):
        history = []
    last = history[-1] if history else {}
    comparable = (prior.get('boot') == boot and prior.get('epoch') == epoch and last
                  and 180 <= now - last['tick'] <= 450
                  and 180 <= observed - last['sample'] <= 450
                  and abs(width - last['window_s']) <= 5)
    history = (history[-2:] if comparable else []) + [current]
    rising = len(history) == 3 and all(
        right['psi'] - left['psi'] >= 0.25
        and right['available_pct'] < left['available_pct']
        for left, right in zip(history, history[1:]))
    rising = rising and history[0]['available_pct'] - current['available_pct'] >= 2
    return {'boot': boot, 'epoch': epoch, 'samples': history, 'rising': rising}


def diagnostic_io_window(sensed, detail):
    """Only attribute ranked counters to the exact valid Senses window."""
    width = sensed.get('interval_seconds')
    measured = detail.get('seconds')
    stamp = sensed.get('observed_boottime')
    valid = (type(width) in (float, int) and 20 <= width <= 55
             and type(stamp) in (float, int) and math.isfinite(stamp) and stamp > 0
             and all(isinstance(sensed.get(k), str) and sensed[k] for k in ('boot', 'epoch')))
    evidence = (detail if valid and type(measured) in (float, int)
                and abs(width-measured) <= .1 and detail.get('process_scope') == 'own_uid_only'
                else {})
    return width if valid else None, evidence
