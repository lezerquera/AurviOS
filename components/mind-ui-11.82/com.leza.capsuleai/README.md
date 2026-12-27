# Capsule AI 1.1 — un único asistente

Capsule conserva Groq como proveedor configurado. No invoca OpenCode ni necesita un servidor en 3000/4096. El modo /profundo y su puente se retiran; la aplicación OpenCode y el widget independiente opencodechat no se desinstalan.

## Cambios

- Investigación con herramientas en la misma conversación, hasta el límite configurado, sin elegir un segundo motor.
- Historial: history_limit controla mensajes cargados y conservados; 0 desactiva ese historial conversacional. El registro independiente de tareas/evidencias sigue existiendo.
- max_tokens configurable (4096 por defecto, rango 256–8192). Una respuesta de texto cortada se continúa una vez; una llamada de herramientas truncada nunca se ejecuta. Si persiste el límite, la tarea queda incompleta y permite retomar.
- Mensajes al proveedor limitados a campos compatibles, sin reenviar reasoning_content ni metadatos internos de razonamiento.
- Memoria por identificador estable. Olvidar por texto solo acepta coincidencia exacta única; una coincidencia parcial devuelve candidatos sin borrar nada. Las preferencias existentes se conservan.
- /memoria enumera recuerdos; /continuar ID recupera evidencias de una tarea y verifica antes de repetir acciones.
- task_history y read_evidence recuperan tareas específicas y resultados extensos por páginas.
- read_document consulta documentación oficial de Arch, CachyOS, KDE, kernel, freedesktop, NetworkManager y Btrfs sin necesitar una clave de búsqueda. No acepta URLs locales ni redirecciones fuera de las fuentes admitidas.
- Snapper sin permisos se muestra como cobertura parcial en el briefing, sin mantener el ojo azul. Un fallo temporal del monitor o un informe obsoleto sigue señalándose.

## Lo que permanece

Vigía local cada cinco minutos; inventario/actualizaciones cada hora y anuncios oficiales Arch/KDE cada seis horas. Propuestas revisables, aprobación de acción concreta, respaldo de escrituras y registro de verificaciones. No se conceden privilegios root al vigía ni se promete cubrir todas las vulnerabilidades Linux.

## Archivos y privacidad

El ZIP de distribución contiene código, skills, configuración de ejemplo y un instalador. Excluye claves, historial, bases de datos, cachés, nohup.out y los prototipos OpenCode. El respaldo previo es PRIVADO: incluye configuración personal y no debe distribuirse.

El instalador conserva configuración y preferencias, respalda los archivos sustituidos y no recarga Plasma automáticamente. La comprobación visual necesita recargar Plasma o volver a iniciar la sesión.
