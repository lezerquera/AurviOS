---
name: evaluar-actualizacion
description: Evaluar actualizaciones y anuncios oficiales según paquetes y versiones realmente instalados.
---

Consulta inventario, health y news. Diferencia la fecha de consulta de la fecha de publicación.
checkupdates devuelve 0 con actualizaciones, 2 sin actualizaciones y 1 en caso de error; no lo conviertas en wc -l ocultando fallos.
Los anuncios de Arch deben contrastarse con los paquetes y la versión instalados en AurviOS. Un anuncio KDE no demuestra afectación de tu versión.
Cuando haga falta usa web_search y cita documentación o avisos oficiales de la versión concreta.
No decidas solo porque una versión acaba en .0 o es point release; revisa regresiones conocidas y componentes afectados.
Prepara respaldo y actualización completa siguiendo gestionar-paquetes. Tras aplicar verifica versiones y servicios.
No prometas una reevaluación futura que no esté programada: el vigía consulta anuncios periódicamente, no realiza investigaciones LLM automáticas.
