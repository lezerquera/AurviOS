"""One observation, three user intents. No mutation or authorization."""
from aurvios_messages import _ as _aurvi_tr
import subprocess,os
from pathlib import Path
from audio_production_preflight import snapshot,token
SITUATIONS=('no-sound','wrong-output','app-sound')
def result(situation,conclusion,question='',manual='',facts=(),streams=(),outputs=(),selected='',offer_outputs=False,ask_expected=False,detail='',can_activate=False):
 return dict(situation=situation,conclusion=conclusion,question=question,manual=manual,facts=list(facts),streams=list(streams),outputs=list(outputs),
             selected=selected,offer_outputs=offer_outputs,ask_expected=ask_expected,detail=detail,can_activate=can_activate)
def fact(label,value):return dict(label=label,value=value)
def guide(snap,situation,chosen='',desired=''):
 if situation not in SITUATIONS:raise ValueError('unknown situation')
 outputs={o['serial']:o for o in snap['outputs']}
 active=[a for a in snap['streams'] if not a['corked']]
 streams=[dict(token=token(snap,'stream',a),label=a['label'],caption=outputs[a['sink_serial']]['label']+(_aurvi_tr(' · silenciado') if a['mute'] else '')) for a in active]
 dests=[dict(token=token(snap,'output',o),label=o['label']+(_aurvi_tr(' · principal') if o['name']==snap['default'] else '')) for o in outputs.values()]
 details=_aurvi_tr('Flujos activos: ')+str(len(active))+_aurvi_tr('; salidas observadas: ')+str(len(outputs))+_aurvi_tr('. No he cambiado nada. La audición no se puede confirmar por esta lectura.')
 if not active:
  return result(situation,_aurvi_tr('No observé una reproducción activa'),_aurvi_tr('Reproduce un sonido y vuelve a comprobar.'),
   _aurvi_tr('Inicia la reproducción en la aplicación que quieres escuchar.') if situation=='app-sound' else _aurvi_tr('Comprueba que haya una aplicación reproduciendo sonido.'),
   [fact(_aurvi_tr('Reproducción'),_aurvi_tr('No observada')),fact(_aurvi_tr('Audición'),_aurvi_tr('Sin confirmar'))],detail=details)
 selected=next((a for a in active if token(snap,'stream',a)==chosen),None)
 if chosen and selected is None:
  return result(situation,_aurvi_tr('La aplicación cambió o dejó de reproducir'),_aurvi_tr('Selecciona de nuevo la aplicación.'),
    _aurvi_tr('Si no aparece, inicia la reproducción y vuelve a comprobar.'),streams=streams,detail=details)
 if not selected and (situation=='app-sound' or len(active)>1 and situation=='wrong-output'):
  return result(situation,_aurvi_tr('Hay aplicaciones reproduciendo sonido'),
    _aurvi_tr('¿Cuál aplicación no tiene sonido?') if situation=='app-sound' else _aurvi_tr('¿De qué aplicación quieres cambiar la salida?'),
    _aurvi_tr('Si no ves la aplicación, reproduce algo en ella y vuelve a comprobar.'),[fact(_aurvi_tr('Reproducción'),_aurvi_tr('Activa'))],streams=streams,detail=details)
 if not selected and len(active)>1 and len({(r['label'],r['sink_serial'],r['mute']) for r in active})>1:
  return result(situation,_aurvi_tr('Hay varias rutas de reproducción'),_aurvi_tr('¿Cuál quieres comprobar?'),
    _aurvi_tr('Elige la aplicación que esperabas escuchar.'),[fact(_aurvi_tr('Reproducción'),_aurvi_tr('Activa'))],streams=streams,detail=details)
 a=selected or active[0];out=outputs[a['sink_serial']];chosen=token(snap,'stream',a)
 # Do not infer audibility from active state or compare label alone.
 facts=[fact(_aurvi_tr('Dispositivo de salida'),out['label']),fact(_aurvi_tr('Reproducción'),_aurvi_tr('Activa')),
        fact(_aurvi_tr('Silencio'),_aurvi_tr('Aplicación silenciada') if a['mute'] else _aurvi_tr('Salida silenciada') if out['mute'] else _aurvi_tr('No observado')),fact(_aurvi_tr('Sonido audible'),_aurvi_tr('Sin confirmar'))]
 conclusion=a['label']+_aurvi_tr(' está enviando el sonido a ')+out['label']+'.'
 if a['mute']:conclusion=_aurvi_tr('La aplicación ')+a['label']+_aurvi_tr(' está silenciada.')
 if a['mute'] and out['mute']:conclusion+=_aurvi_tr(' La salida también está silenciada.')
 elif out['mute']:conclusion=_aurvi_tr('La salida ')+out['label']+_aurvi_tr(' está silenciada.')
 manual=_aurvi_tr('Abre el control de sonido, localiza ')+a['label']+_aurvi_tr(' y comprueba su volumen y silencio. No he cambiado nada.')
 if situation=='wrong-output':
  match=next((o for o in outputs.values() if token(snap,'output',o)==desired),None)
  if desired and not match:
   return result(situation,_aurvi_tr('El dispositivo elegido ya no está disponible'),_aurvi_tr('Comprueba que esté conectado.'),
    _aurvi_tr('Conecta el dispositivo que querías utilizar y vuelve a comprobar.'),facts,selected=chosen,detail=details)
  if match:
   return result(situation,conclusion,_aurvi_tr('Destino que elegiste: ')+match['label'],
    (_aurvi_tr('La aplicación ya está en esa salida. Comprueba volumen y conexión.') if match['serial']==out['serial'] else _aurvi_tr('Abre el control de sonido y selecciona ese dispositivo para esta aplicación. La intervención automática aún no está habilitada.')),
    facts,selected=chosen,detail=details)
  return result(situation,conclusion,_aurvi_tr('¿Dónde quieres escucharla?'),_aurvi_tr('Si el dispositivo no aparece, comprueba su conexión y vuelve a consultar.'),
    facts,streams=streams,outputs=dests,selected=chosen,offer_outputs=True,detail=details)
 if situation=='app-sound':
  return result(situation,conclusion,_aurvi_tr('Comprueba esta aplicación.'),manual,facts,selected=chosen,detail=details,can_activate=a['mute'] and not out['mute'] and len([r for r in snap['streams'] if r['label']==a['label']])==1)
 return result(situation,conclusion,_aurvi_tr('¿Es donde esperabas escuchar?'),manual,facts,streams=streams,selected=chosen,ask_expected=True,detail=details,can_activate=a['mute'] and not out['mute'] and len([r for r in snap['streams'] if r['label']==a['label']])==1)
def inspect(situation,chosen='',desired=''):
 try:
  v=guide(snapshot(),situation,chosen,desired)
  # Cannot advertise mutation until the actual fixed native presenter is installed.
  path=Path('/usr/lib/capsule/actions/audio_consent')
  if v['can_activate']:
   try:
    required=(path,path.with_name('audio_mute_native'),path.with_name('audio_consent_worker.py'))
    v['can_activate']=all(p.is_file() and not p.is_symlink() and p.stat().st_uid==0 and not p.stat().st_mode&0o022 for p in required) and os.access(path,os.X_OK) and os.access(required[1],os.X_OK)
   except OSError:v['can_activate']=False
  return v
 except (OSError,RuntimeError,ValueError,TypeError,KeyError,subprocess.SubprocessError):
  return result(situation,_aurvi_tr('No pude confirmar las rutas de sonido'),_aurvi_tr('Puedes volver a comprobar.'),
                _aurvi_tr('Comprueba que haya reproducción y abre el control de sonido para revisar los dispositivos disponibles.'),
                detail=_aurvi_tr('Lectura incompleta o cambiante. No hice cambios.'))
