#!/bin/sh
# Datos de la sesión local. Sin acceso a red ni cambios de configuración.
login=$(id -un 2>/dev/null) || exit 1
entry=$(getent passwd "$login" 2>/dev/null) || exit 1
home=$(printf '%s' "$entry" | cut -d: -f6)
name=$(printf '%s' "$entry" | cut -d: -f5 | cut -d, -f1)
[ -n "$name" ] || name="$login"
# KDE/AccountsService guarda la imagen real en este archivo, aun cuando
# /var/lib/AccountsService/users/<login> no sea legible para el usuario.
# No elegir ~/.face.icon si existe la imagen de AccountsService.
avatar=''
if [ -r "/var/lib/AccountsService/icons/$login" ]; then
  avatar="/var/lib/AccountsService/icons/$login"
elif [ -r "$home/.face" ]; then
  avatar="$home/.face"
elif [ -r "$home/.face.icon" ]; then
  avatar="$home/.face.icon"
fi
# No imprimir delimitadores del protocolo dentro del nombre
name=$(printf '%s' "$name" | tr '|\n' '  ')
# Marca solo la cuenta temporal real de archiso, nunca otra cuenta instalada.
live=0
if [ "$login" = capsule-live ] && [ -d /run/archiso ] && mountpoint -q /run/archiso/cowspace; then
    live=1
    name='AurviOS Live'
fi
printf '%s|%s|%s|%s\n' "$login" "$name" "${avatar:+file://$avatar}" "$live"
