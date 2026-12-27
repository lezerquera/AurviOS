"""Independent Capsule desktop Router. Delegation is not authorization."""
import datetime as dt
import json
import os
from pathlib import Path
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.request

ACTIVO = os.getenv("CAPSULE_ROUTER", "1") != "0"
LOG_ACTIVO = os.getenv("CAPSULE_ROUTER_LOG", "1") != "0"
MODELO = os.getenv("CAPSULE_ROUTER_MODEL", "qwen2.5:7b")
OLLAMA_URL = os.getenv("CAPSULE_OLLAMA_URL", "http://127.0.0.1:11434/api/chat")
KEEP_ALIVE = os.getenv("CAPSULE_KEEP_ALIVE", "30m")
LOG_PATH = Path.home() / ".config" / "capsule-router" / "frases.jsonl"
LIMIT = 512 * 1024

ALIASES = {alias: canonical for canonical, variants in {
    "konsole": "terminal|consola|konsole",
    "dolphin": "dolphin|explorador|explorador de archivos|gestor de archivos|archivos",
    "firefox": "firefox", "chromium": "chromium", "vivaldi-stable": "vivaldi",
    "kate": "kate|editor|editor de texto", "kwrite": "kwrite",
    "gwenview": "gwenview|visor de imagenes",
    "systemsettings": "ajustes|configuracion|configuracion del sistema|ajustes del sistema|preferencias del sistema|systemsettings",
    "spectacle": "spectacle", "spotify": "spotify", "telegram-desktop": "telegram",
    "vlc": "vlc", "okular": "okular|lector de pdf", "kcalc": "calculadora|kcalc",
    "monitor del sistema": "monitor del sistema", "monitor de sistema": "monitor de sistema",
    "monitor": "monitor",
}.items() for alias in variants.split("|")}
HOURS = dict(zip("una dos tres cuatro cinco seis siete ocho nueve diez once doce".split(),range(1,13)))
HOURS["un"]=1
OPEN = re.compile(r"^(?:(?:por favor|puedes|podrias|quiero|necesito|me) )*"
                  r"(?:abre|abreme|abrir|inicia|iniciar|lanza|lanzar|ejecuta|ejecutar)"
                  r" (?:el |la )?(.+?)(?: por favor)?$")
MOD = re.compile(r"\b(instala(?:me|r)?|desinstala(?:me|r)?|actualiza(?:me|r)?|borra(?:me|r)?|"
                 r"elimina(?:me|r)?|limpia(?:me|r)?|reinicia(?:me|r)?|apaga(?:me|r)?|"
                 r"configura(?:me|r)?|cambia(?:me|r)?|repara(?:me|r)?|habilita(?:r)?|"
                 r"deshabilita(?:r)?|activa(?:r)?|desactiva(?:r)?|formatea(?:r)?|mata(?:r)?|"
                 r"deten(?:er)?|modifica(?:r)?|descarga(?:r)?|mueve|mover|cierra|cerrar)\b")
COUNT = re.compile(r"^(?:(?:por favor|dime|muestrame|quiero saber|puedes decirme) )*"
                   r"(?:cuant[oa]s (?:paquetes|actualizaciones) (?:puedo|se pueden) actualizar|"
                   r"cuantas actualizaciones(?: pendientes| disponibles)?(?: hay| tengo| quedan)?|"
                   r"(?:numero|cantidad) de actualizaciones(?: pendientes| disponibles)?)(?: por favor)?$")
CLOCK = re.compile(r"^(?:(?:por favor|dime|dame|muestrame|quiero saber|puedes decirme) )*"
                   r"(?:hora(?: local| actual)?|que hora (?:es|tenemos)|(?:la )?fecha(?: actual| de hoy)?|"
                   r"que fecha es(?: hoy)?|que dia es(?: hoy)?|en que dia estamos)(?: por favor)?$")
WEATHER = re.compile(r"^(?:(?:por favor|dime|dame|muestrame|como esta|como estara|que tal|"
                     r"cual es|quiero ver) )*(?:el |la )?(?:clima|tiempo|pronostico|"
                     r"temperatura (?:afuera|exterior))(?: (?:local|ahora|actual|hoy))?"
                     r"(?: (?:(?:de|para|durante|en) )?(?:las )?(?:proximas |siguientes )?"
                     r"([0-9]+|[a-z]+) horas?)?(?: por favor)?$")
DOMAIN = {label: re.compile(pattern) for label, pattern in {
    "ram": r"\b(?:ram|memoria(?: fisica)?|swap)\b",
    "disco": r"\b(?:discos?|almacenamiento|particiones?|espacio (?:libre|disponible|usado))\b",
    "procesos": r"\b(?:procesos?|top (?:cpu|ram|memoria)|(?:que|quien|cual) (?:programa |aplicacion )?consume mas)\b",
    "servicios_fallidos": r"\b(?:servicios? (?:fallid[oa]s?|con (?:fallos?|errores?))|servicios? (?:han )?fall\w+)\b",
    "actualizaciones": r"\b(?:actualizaciones?|updates?)\b",
    "hora": CLOCK.pattern,
    "abrir_app": r"\b(?:abre|abreme|abrir|inicia|iniciar|lanza|lanzar|ejecuta|ejecutar)\b",
    "clima": r"\b(?:clima|pronostico|tiempo (?:hoy|afuera|manana|para|en)|temperatura (?:afuera|exterior|ambiental|en)|lluvia|llover)\b",
    "temperatura": r"\b(?:temperaturas?|sensores termicos?)\b",
    "red": r"\b(?:red|internet|wifi|wi fi|ethernet|conectividad)\b",
    "uptime": r"\b(?:uptime|tiempo (?:encendid[oa]|de actividad)|(?:cuanto tiempo|desde cuando) (?:lleva |esta )?(?:el equipo |el sistema |el pc )?(?:encendid[oa]|activo))\b",
    "salud": r"\b(?:salud (?:del (?:sistema|equipo|pc)|general)|(?:estado|diagnostico|revision) (?:general|del (?:sistema|equipo|pc))|como (?:esta|va) (?:el|mi) (?:equipo|sistema|pc))\b|^salud$",
    "modificar": MOD.pattern,
}.items()}
QUERY = re.compile(r"\b(?:cuant[oa]s?|consumo|uso|usando|usad[ao]s?|libres?|disponibles?|quedan?|estado|muestra(?:me)?|dime|revisa|ver|como esta|hay|tengo)\b")
HARDWARE = re.compile(r"\b(?:cpu|gpu|pc|procesador|equipo|sistema|hardware|disco)\b")
LABELS = set(DOMAIN) | {"otro"}

def norm(phrase):
    s=unicodedata.normalize("NFKD",phrase.casefold())
    return " ".join("".join(c if c.isalnum() else " " for c in s if not unicodedata.combining(c)).split())

def extraer_app(phrase):
    raw=phrase.strip().rstrip(".!? ")
    if not all(c.isalpha() or c.isdecimal() or unicodedata.combining(c) or c in " -¿¡" for c in raw):
        return None
    m=OPEN.fullmatch(norm(raw))
    return ALIASES.get(m[1]) if m else None

def _param(label,s):
    if label=="procesos":
        return "rss" if re.search(r"\b(?:ram|memoria|rss)\b",s) else "cpu"
    if label=="hora":
        return "fecha" if re.search(r"\b(?:fecha|dia)\b",s) else "hora"
    return ""

def reglas(phrase):
    s=norm(phrase)
    if COUNT.fullmatch(s):
        return "actualizaciones",""
    if m:=MOD.search(s):
        return "modificar",m[1]
    if OPEN.fullmatch(s):
        return "abrir_app",extraer_app(phrase) or ""
    if m:=WEATHER.fullmatch(s):
        v=m[1]
        hours=2 if not v else int(v) if v.isdecimal() and len(v)<=2 else HOURS.get(v,0)
        return "clima",hours if 1<=hours<=12 else ""
    if DOMAIN["clima"].search(s):
        return "clima",""
    for label in ("hora","servicios_fallidos","uptime","salud","actualizaciones","procesos","disco","ram","temperatura","red"):
        if not DOMAIN[label].search(s):
            continue
        if label in {"procesos","disco","ram","red","actualizaciones"} and not (
            QUERY.search(s) or len(s.split())==1 or s=="procesos en ejecucion"
            or (label=="procesos" and re.search(r"\b(?:top|lista|mas|(?:que|cual(?:es)?) procesos?)\b",s))):
            continue
        if label=="temperatura" and not (HARDWARE.search(s) or s in {"temperatura","temperaturas"}):
            continue
        return label,_param(label,s)
    return None

def _model(phrase):
    data=dict(model=MODELO,stream=False,think=False,keep_alive=KEEP_ALIVE,
              options=dict(temperature=0,num_ctx=4096,num_predict=8,stop=["\n"]),
              messages=[{"role":"system","content":"Devuelve solo una etiqueta: "
                         +", ".join(sorted(LABELS))+". Si no corresponde, responde otro."},
                        {"role":"user","content":phrase}])
    def post():
        req=urllib.request.Request(OLLAMA_URL,json.dumps(data).encode(),
                                  {"Content-Type":"application/json"},method="POST")
        with urllib.request.urlopen(req,timeout=15) as response:
            return response.read(65537)
    try:
        try: raw=post()
        except urllib.error.HTTPError as exc:
            exc.close()
            if exc.code!=400: raise
            del data["think"]
            raw=post()
    except Exception as exc:
        if isinstance(exc,urllib.error.HTTPError): exc.close()
        return "",type(exc).__name__
    try:
        label=json.loads(raw)["message"]["content"].strip().lower()
        if len(raw)<=65536 and label in LABELS: return label,None
    except (ValueError,TypeError,KeyError,AttributeError):
        pass
    return "","InvalidClassification"

def _classify(phrase):
    local=reglas(phrase)
    if local: return *local,"reglas",None
    label,error=_model(phrase)
    if error: return "","","modelo",error
    s=norm(phrase)
    if label=="otro" or not DOMAIN[label].search(s) or (
        label=="temperatura" and not HARDWARE.search(s)) or (
        label=="actualizaciones" and not QUERY.search(s)):
        return "otro","","domain_guard",None
    return label,_param(label,s),"modelo",None

def _log(out):
    if not LOG_ACTIVO: return
    keys="status label via handled escalated ms error_type".split()
    line=(json.dumps({"t":int(time.time()),**{k:out[k] for k in keys}})+"\n").encode()
    try:
        LOG_PATH.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
        flags=os.O_WRONLY|os.O_APPEND|os.O_CREAT|getattr(os,"O_NOFOLLOW",0)
        fd=os.open(LOG_PATH,flags,0o600)
        try:
            if os.fstat(fd).st_size+len(line)>LIMIT:
                LOG_PATH.replace(LOG_PATH.with_suffix(".jsonl.1"))
                next_fd=os.open(LOG_PATH,flags,0o600)
                os.close(fd)
                fd=next_fd
            os.write(fd,line)
        finally:
            os.close(fd)
    except OSError:
        pass

def route(phrase):
    start=time.monotonic()
    raw=(phrase or "").strip()
    answer,receipt,error="",None,None
    if not ACTIVO:
        status,label,via="NEEDS_AGENT","","desactivado"
    elif not raw:
        status,label,via,error="FAILED","","reglas","EmptyRequest"
    elif len(raw)>200 or "\n" in raw or raw.startswith("/"):
        status,label,via="UNSUPPORTED","","limite_router"
    else:
        label,p,via,error=_classify(raw)
        if error:
            status="FAILED"
        elif label=="otro":
            status="NEEDS_AGENT"
        elif label=="modificar":
            status="NEEDS_PERMISSION"
        elif label in {"abrir_app","clima"} and (not p or via!="reglas"):
            status="UNSUPPORTED"
        elif label=="hora":
            now=dt.datetime.now().astimezone()
            status,answer="HANDLED",now.date().isoformat() if p=="fecha" else now.strftime("%H:%M")
        else:
            actions={
                "ram":("system.memory",{"include_swap":True}),
                "disco":("system.disk",{"scope":"all","mount":None}),
                "procesos":("system.processes",{"scope":"user","sort":p,"limit":5,"sample_ms":300}),
                "servicios_fallidos":("system.services.failed",{"scope":"both"}),
                "actualizaciones":("system.updates",{}),"temperatura":("system.temperature",{}),
                "red":("system.network",{}),"uptime":("system.uptime",{}),"salud":("system.health",{}),
                "abrir_app":("app.open",{"app":p}),"clima":("weather.hourly",{"location":"default","hours":p}),
            }
            try:
                from capsule_actions import ActionRequest,ActionStatus,dispatch
                action,args=actions[label]
                result=dispatch(ActionRequest(action,args,request_id=os.getenv("CAPSULE_REQUEST_ID","")))
                receipt,answer=result.to_dict(),result.answer or ""
                status="HANDLED" if result.status==ActionStatus.SUCCESS else "FAILED"
                if status=="FAILED":
                    error=(result.error or {}).get("code",result.status.value)
            except Exception as exc:
                status,error="FAILED",type(exc).__name__
    terminal=status in {"HANDLED","FAILED"}
    answer=answer or ({"EmptyRequest":"La petición está vacía."}.get(error) or
                      ("Falló la consulta local. No se ha enviado a OpenCode." if status=="FAILED" else ""))
    out=dict(status=status,answer=answer,label=label,via=via,error_type=error or "",
             ms=int((time.monotonic()-start)*1000),handled=terminal,escalated=not terminal)
    if receipt is not None: out["action_result"]=receipt
    _log(out)
    return out

def main(argv=None):
    argv=list(sys.argv[1:] if argv is None else argv)
    phrase=" ".join(arg for arg in argv if arg!="--ejecutar").strip()
    if not phrase:
        print("Uso: capsule-router [--ejecutar] FRASE")
        return 1
    if "--ejecutar" in argv:
        out=route(phrase)
    else:
        label,param,via,error=_classify(phrase)
        out={"status":"FAILED","error_type":error} if error else {"label":label,"param":param,"via":via}
    print(json.dumps(out,ensure_ascii=False))
    return 0

if __name__=="__main__":
    raise SystemExit(main())

