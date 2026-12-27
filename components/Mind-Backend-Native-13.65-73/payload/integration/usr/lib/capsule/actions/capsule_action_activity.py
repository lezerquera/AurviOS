"""Nested Action presentation through the existing AI activity, never a new surface.
No Living/Actions imports or I/O. The caller owns dispatch and the conversation.
"""
from threading import Lock, Timer

DEBOUNCE_SECONDS = 0.350
LABELS = {
    'system.memory': 'Revisando memoria',
    'system.disk': 'Revisando almacenamiento',
    'system.processes': 'Revisando procesos',
    'system.services.failed': 'Comprobando servicios',
    'system.updates': 'Buscando actualizaciones',
    'system.temperature': 'Revisando temperaturas',
    'system.network': 'Comprobando la red',
    'system.uptime': 'Consultando tiempo de actividad',
    'system.health': 'Revisando el sistema',
    'weather.hourly': 'Consultando el tiempo',
    'app.open': 'Abriendo la aplicación',
}

def run(action, operation, publish, *, timer_factory=Timer):
    """Exactly one real operation. Presentation is best-effort and result-neutral.

    The lock orders delayed executing before completion: no callback can publish
    after the operation's cleanup. Nested success/failure returns ownership to
    AI instead of finishing its conversation. Runtime owns terminal finish/fail.
    """
    label = LABELS.get(action)
    if label is None:
        return operation()
    lock = Lock()
    done = False
    exposed = False
    timer = None
    result = None
    def emit(state, text):
        try:
            publish(state, text)
        except Exception:
            pass
    def elapsed():
        nonlocal exposed
        with lock:
            if done:
                return
            exposed = True
            emit('executing', label)
    try:
        try:
            timer = timer_factory(DEBOUNCE_SECONDS, elapsed)
            timer.daemon = True
            timer.start()
        except Exception:
            # Timer/resource failure cannot prevent dispatch.
            pass
        result = operation()
        return result
    finally:
        with lock:
            done = True
            if timer is not None:
                try:
                    timer.cancel()
                except Exception:
                    pass
            if exposed:
                status = result.get('status') if isinstance(result, dict) else None
                text = ('Preparando respuesta' if status == 'SUCCESS' else
                        'Esperando autorización' if status == 'PERMISSION_REQUIRED' else
                        'No pude completar la consulta; preparando respuesta')
                emit('working', text)
