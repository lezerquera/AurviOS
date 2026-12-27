#!/bin/sh
# Reference build reproduced in phase 1. Compile in isolated offline workspace; never execute privileged ELF.
set -eu
export LC_ALL=C
umask 022
src="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
out="$1"
test -d "$out" && test ! -e "$out/alpm"
gcc --version | head -1
gcc -O2 -Wall -Wextra -Werror "$src/alpm.c" -o "$out/alpm" -lalpm
printf '%s  %s\n' c281ec12d65a8404573d5c210ce1276ce66f4a03c375aefc5b8046ba19f027e1 "$out/alpm" | sha256sum -c -
