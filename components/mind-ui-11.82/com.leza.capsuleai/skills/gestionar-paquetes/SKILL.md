---
name: gestionar-paquetes
description: Buscar, instalar, quitar o actualizar paquetes en Arch/CachyOS con verificación.
---

Confirma distribución con inventario. Consulta pacman -Si paquete o pacman -Qi paquete.
Propón la operación concreta con launch_gui(command="sudo pacman -S paquete", verify="pacman -Qi paquete").
Actualización completa: sudo pacman -Syu; no pacman -Sy aislado. No automatices respuestas a conflictos.
Una terminal solicitada no prueba éxito; consulta /tareas y el recibo final antes de concluir.
Para quitar paquetes revisa dependientes e impacto; no añadas -Rns sin justificar eliminación de dependencias.
AUR requiere revisar origen y PKGBUILD; no ejecutes paru como root.
paccache -r conserva por defecto tres versiones, -rk2 conserva dos; -u restringe a paquetes no instalados.
Antes de limpiar usa paccache -dk2, mide espacio y conserva versiones útiles para recuperación.
No quites metapaquetes cachyos/plasma ni ignores paquetes para resolver conflictos sin revisar las consecuencias.
