---
name: btrfs-snapshots
description: Revisar snapshots Btrfs/Snapper y preparar cambios con preservación de puntos protegidos.
---

Usa diagnose(kind="snapshots"); permisos insuficientes significa desconocido, no ausencia.
Consulta la configuración con snapper -c root get-config. Evita confundir espacio compartido con espacio recuperable.
Protecciones locales: snapshot 570 y subvolumen @_broken; no tocar salvo orden explícita del propietario.
Para borrar presenta IDs individuales, fechas, motivo y relación pre/post. No uses rangos que puedan incluir protegidos.
Más de 20 snapshots no justifica borrar. Considera política existente, espacio y restauraciones necesarias.
Crear: launch_gui(command='sudo snapper -c root create -d "motivo"', verify="snapper -c root list").
Tras crear/borrar verifica IDs en listado y espacio. Rollback requiere un plan de arranque y recuperación específico; no lo ejecutes como limpieza.
