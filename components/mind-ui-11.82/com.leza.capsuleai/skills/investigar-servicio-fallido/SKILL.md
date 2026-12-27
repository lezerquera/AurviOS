---
name: investigar-servicio-fallido
description: Investigar una unidad systemd fallida, conservar su ámbito y verificar su recuperación.
---

Usa diagnose(kind="service", unit="unidad.service", scope="user" o "system") según el informe.
La herramienta devuelve estado, definición y journal del mismo ámbito. Si no existe, consulta el otro ámbito, sin mezclar resultados.
Identifica ExecStart y su paquete antes de inferir la función del servicio. /usr/bin/chat puede pertenecer a ppp.
Distingue causa observada e hipótesis. reset-failed borra la marca, no corrige el fallo.
Propón el cambio mínimo, con una verificación como systemctl --user is-active unidad.service (sin --user para sistema).
Para servicios oneshot, verifica Result y ExecMainStatus con systemctl show; inactive puede ser normal.
Tras ejecutar consulta logs nuevos y estado. Si reaparece, retoma task_history y evita repetir la misma reparación.
