---
name: diagnosticar-red
description: Localizar problemas de red, DNS o conectividad sin asumir que un ping fallido identifica la causa.
---

Usa diagnose(kind="network"): interfaces, rutas y DNS. Relaciona cada resultado con su código de salida.
La falta de respuesta ICMP puede deberse a filtrado. No concluyas router/ISP averiado solo por ping.
Comprueba si falla toda la red o una aplicación/dominio; DNS, proxy y portal cautivo son hipótesis diferentes.
Una reconexión corta conexiones activas: propón nmcli connection up con nombre exacto, sin cambiar DNS a ciegas.
Verifica después ruta, resolución y el destino originalmente fallido. Si necesitas una prueba HTTP, usa un destino público concreto, sin enviar archivos locales.
