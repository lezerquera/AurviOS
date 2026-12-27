"""One typed read-only capability, not a general router or Actions producer."""
import sys as _aurvi_sys
from pathlib import Path as _AurviPath
_aurvi_sys.path.insert(0,str(_AurviPath(__file__).resolve().parent.parent))
from aurvios_messages import _ as _aurvi_tr
import datetime
import json
import time
import unicodedata
from pathlib import Path
import inspector
import self_inspect

VIEWS=('body','components','working','disabled','island_unknown','connections','unverified','last_living')
TOOL={'type':'function','function':{
    'name':'self_inspect',
    'description':'Lee el estado propio actual de Capsule. Distingue declaraciones, observaciones e incertidumbre; no repara ni modifica nada.',
    'parameters':{'type':'object','properties':{'view':{'type':'string','enum':list(VIEWS)}},
                  'additionalProperties':False}}}
ALIASES={
    'cómo están conectados tus componentes':'connections',
    'qué partes de tu cuerpo no puedes verificar':'unverified',
    'hasta dónde llegó el último evento de living':'last_living',
    'cómo está tu cuerpo':'body', 'como esta tu cuerpo':'body',
    'cómo está funcionando tu cuerpo ahora mismo':'body',
    'cómo está funcionando tu cuerpo':'body',
    'qué componentes tienes':'components',
    'qué partes de ti están funcionando':'working',
    'qué conexiones tienes desactivadas':'disabled',
    'por qué no sabes si island está funcionando':'island_unknown',
}


def query_view(prompt):
    if not isinstance(prompt,str):return None
    text=' '.join(unicodedata.normalize('NFKC',prompt).casefold().strip().split())
    text=text.strip('¿?!. ')  # Normalize outer punctuation before the optional address.
    if text.startswith('capsule, '):text=text[len('capsule, '):]
    return ALIASES.get(text.strip('¿?!. '))


def format_answer(report,view):
    at=datetime.datetime.fromtimestamp(report['observed_at'],datetime.timezone.utc).isoformat()
    rows=report['components']
    if view in ('connections','unverified','last_living'):
        return inspector.relationship_answer(report,view)
    if view=='body':
        parts=[c['runtime']['class']+' — '+c['name']+': '+c['runtime']['health']
               for c in rows if c['id'] in ('core','foundation','senses','vigia')]
        inferred=[e['from']+' → '+e['to'] for e in report['links'] if e['runtime']=='INFERRED']
        return '\n'.join(parts)+'.\n'+\
            'INFERRED — enlaces históricos: '+(', '.join(inferred) or 'ninguno acreditado')+'; no prueban entrega actual.\n'+\
            'UNKNOWN — disponibilidad actual de Actions, Direct Brain y presentación visual Island/Satellite.\n'+\
            'DECLARED — Contextual v2 sigue aislado, sin integración productiva acreditada.\n'+\
            'Evaluación: '+at+'. Evidencia detallada incluida en el resultado tipado; no ejecuté reparaciones ni Actions.'
    if view=='components':
        return 'DECLARED — componentes registrados: '+', '.join(c['name'] for c in rows)+'.\n'+\
            'OBSERVED — archivos presentes: '+str(sum(c['installation']['all_files_present'] for c in rows))+\
            '/'+str(len(rows))+'. Esto no demuestra que estén operativos. Evaluación: '+at+'.'
    if view=='working':
        observed=[c['name']+' ('+c['runtime']['health']+')' for c in rows
                  if c['runtime']['class']=='OBSERVED' and c['runtime']['health'] in ('HEALTHY','SCHEDULED')]
        unknown=[c['name'] for c in rows if c['runtime']['health']=='UNKNOWN']
        return 'OBSERVED — '+(', '.join(observed) or 'ningún componente confirmado')+'.\n'+\
            'UNKNOWN — '+(', '.join(unknown) or 'sin otros componentes en esta categoría')+'.\n'+\
            'Checkpoints recientes no prueban ejecución continua. Evaluación: '+at+'.'
    if view=='disabled':
        a=next(c for c in report['capabilities'] if c['id']=='activity_transport')
        disconnected=[e['from']+' → '+e['to'] for e in report['links'] if e['runtime']=='UNKNOWN']
        return a['class']+' — Activity Transport: '+a['state']+'.\n'+\
            'DECLARED — Contextual v2 permanece aislado y bloqueado para producción.\n'+\
            'UNKNOWN — enlaces sin operación actual acreditada: '+', '.join(disconnected)+\
            '. Desconocido no significa desactivado. Evaluación: '+at+'.'
    row=next(c for c in rows if c['id']=='island')
    return 'UNKNOWN — no puedo confirmar que Island esté funcionando visualmente.\n'+\
        'OBSERVED — archivos presentes: '+str(row['installation']['all_files_present'])+\
        '; identidad configurada del widget: '+str(row['runtime'].get('widget_identity_matches'))+\
        '; Plasma activo: '+str(row['runtime'].get('plasmashell_active'))+'.\n'+\
        'Estos datos no demuestran qué QML está cargado, entrega al consumidor ni presentación visible. '+\
        'Falta evidencia del objeto QML vivo o una observación visual correlacionada. No ejecuté eventos de prueba. Evaluación: '+at+'.'


def summarize_for_model(report):
    """Representación compacta para el modelo: componentes, debilidades, severidad,
    confianza y evidencia esencial, sin los detalles extensos del informe completo."""
    components=[]
    for c in report.get('components',[]):
        components.append({
            'id': c.get('id'), 'name': c.get('name'),
            'existence': c.get('existence'), 'operability': c.get('operability'),
            'operability_scope': c.get('operability_scope')})
    weaknesses=[]
    for w in report.get('weaknesses',[]):
        evidence=w.get('evidence',[])
        ess=[{k:e[k] for k in ('source','value') if k in e} for e in evidence[:2]]
        weaknesses.append({
            'component': w.get('component'), 'title': w.get('title'),
            'severity': w.get('severity'), 'confidence': w.get('confidence'),
            'impact': w.get('impact'),
            'evidence': ess})
    links=[]
    for l in report.get('links',[]):
        links.append({'from': l.get('from'), 'to': l.get('to'),
                      'relationship_status': l.get('relationship_status')})
    return {'components': components, 'weaknesses': weaknesses, 'links': links,
            'summary': report.get('summary', {}),
            'observed_at': report.get('observed_at')}

def invoke(parameters, *, collect=None, caller=None):
    if (not isinstance(parameters,dict) or set(parameters)-{'view'} or
            parameters.get('view','body') not in VIEWS):
        return {'status':'FAILED','action':'self.inspect','error':{'code':'INVALID_PARAMETERS'},
                'answer':_aurvi_tr('Parámetros de inspección inválidos.')}
    started=time.monotonic()
    try:
        observations=(collect or inspector.collect)()
        if caller == 'direct_brain.run_tool':
            observations['inspection_execution']={'caller':caller,'observed_at':time.time(),
                'scope':'self.inspect only; not other Direct Brain capabilities', 'origin':'in_process_call',
                'execution_file':str(Path(__file__).with_name('capsule-direct-agent'))}
        report=inspector.assess(inspector.load_json(inspector.ROOT/'architecture-registry.json'), observations)
        report['self_inspector_v1']=self_inspect.inspect(report)
    except Exception as e:
        return {'status':'FAILED','action':'self.inspect','error':{'code':'INSPECTION_UNAVAILABLE','type':type(e).__name__},
                'answer':_aurvi_tr('UNKNOWN — la inspección no pudo completarse.')}
    view=parameters.get('view','body')
    return {'status':'SUCCESS','action':'self.inspect','parameters':{'view':view},
            'answer':format_answer(report,view),'data':report,
            'model_summary':summarize_for_model(report),
            'source':{'provider':'capsule-inspector','observed_at':report['observed_at'],'cached':False,'stale':False},
            'duration_ms':round((time.monotonic()-started)*1000,3),
            'effects':{'repairs':False,'actions_executed':False,'living_events':False,'llm_called':False},
            'schema_version':1}
