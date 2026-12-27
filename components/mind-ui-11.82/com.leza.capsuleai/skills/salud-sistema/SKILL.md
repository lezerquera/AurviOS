---
name: salud-sistema
description: Evaluar salud actual del sistema y distinguir problemas de comprobaciones no disponibles.
---

Usa diagnose(kind="health"). Conserva los estados ok, alert y unknown; unknown no significa sano.
Para contexto usa diagnose(kind="inventory"). No vuelvas a ejecutar todas las consultas si el informe es reciente.
Si hay servicios fallidos lee investigar-servicio-fallido y conserva su ámbito.
No presentes actualizaciones pendientes como vulnerabilidades ni el número de snapshots como espacio recuperable.
Resume evidencia, fecha y el siguiente paso. Tras una reparación repite solo el diagnóstico afectado.
