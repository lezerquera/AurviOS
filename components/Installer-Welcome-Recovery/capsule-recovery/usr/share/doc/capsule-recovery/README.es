Btrfs utiliza @ para el sistema, @home para datos personales, @cache y @log.
Snapper crea instantáneas de @ bajo /.snapshots; snap-pac protege las transacciones.
Las instantáneas excluyen los subvolúmenes anidados y el ESP /boot.
Para recuperar un arranque, usar la sesión Live de AurviOS, montar el nivel superior Btrfs y
conservar @ con otro nombre antes de restaurar una instantánea de sistema como @.
Después montar @home y el ESP según fstab, entrar con arch-chroot y regenerar el
núcleo/initramfs mediante kernel-install para la versión conservada en /usr/lib/modules.
Verificar las entradas con bootctl antes de reiniciar. El núcleo del ESP debe
corresponder al árbol de módulos de la raíz restaurada.
No restaurar sobre una raíz montada ni borrar el sistema fallido antes de validar
la recuperación. Los paquetes Capsule anteriores permanecen en el repositorio
de respaldo y pueden reinstalarse con pacman -U después de comprobar sus firmas.
Las instantáneas no sustituyen una copia externa de /home y del desarrollo.
Las pruebas de este procedimiento en VM son obligatorias antes del uso principal.

Con /.snapshots anidado bajo @, la instantánea de @ no contiene ese subvolumen.
Conservarlo al renombrar el sistema fallido y reconectarlo en el nuevo @ después
de crear la raíz restaurada; retirar únicamente el directorio vacío que deja
la instantánea en /.snapshots. Mantener @home, @cache y @log sin restaurarlos.
Actualizar el subvolumen predeterminado al identificador del nuevo @ y confirmar
que rootflags y fstab siguen seleccionando @ antes de regenerar el arranque.
La validación Alpha 04 restaura @ desde Live en un disco QEMU independiente,
conserva @failed-alpha04-validation y regenera el núcleo en el ESP.

Pacman comprueba el ESP antes de las transacciones que regeneran initramfs y
sincroniza después las entradas BLS mediante kernel-install. El hook reutiliza
los disparadores del mkinitcpio de Arch congelado, omite Live y retira únicamente
entradas de versiones de kernel que la transacción ya eliminó. Tras cambios
manuales de initramfs utilizar kernel-install add-all. No desmontar /boot durante
una actualización. Los cambios futuros de esos disparadores requieren revisión.
