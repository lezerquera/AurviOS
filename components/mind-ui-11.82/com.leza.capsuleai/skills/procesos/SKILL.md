---
name: procesos
description: Investigar lentitud o un proceso colgado y comprobar la recuperación.
---

Usa diagnose(kind="processes"). CPU acumulada de ps no es una medición instantánea; relaciona con carga sostenida y RAM disponible.
Identifica PID, propietario, ejecutable e inicio antes de proponer una señal. Un PID puede reutilizarse.
SIGTERM primero; solo plantea SIGKILL si sigue siendo el mismo proceso y no respondió.
No termines PID 1, plasmashell o el agente como remedio genérico. Evita pkill por patrones amplios.
Verifica que cesó el proceso correcto y que mejoró el síntoma; terminarlo no arregla su causa.
