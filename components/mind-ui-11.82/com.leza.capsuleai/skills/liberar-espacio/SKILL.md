---
name: liberar-espacio
description: Identificar consumo de disco y proponer limpieza medible con recuperación cuando corresponda.
---

Obtén estado con diagnose(kind="health") y confirma la partición afectada.
Mide antes de borrar: journalctl --disk-usage y consultas de tamaño específicas, sin recorrer todo / innecesariamente.
Consulta gestionar-paquetes para caché y btrfs-snapshots para snapshots; preserva sus restricciones.
No borres archivos del usuario ni snapshots por un umbral numérico sin inspección.
Prepara una sola limpieza con alcance visible y df -h como verificación. Una limpieza irreversible no tiene rollback: dilo al presentar lo que se eliminaría.
Informa espacio antes/después, código de salida y qué sigue ocupando espacio.
