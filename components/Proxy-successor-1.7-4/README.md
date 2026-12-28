# AurviOS Proxy successor 1.7-4
This is a new independent Qt style plugin, not the source of the historical 1.7-2/V10. The source code, style metadata and config are byte-identical to the visually and physically validated 1.7-3 QA candidate; release 1.7-4 changes packaging metadata and adds the license/notice only. GPL-3.0-or-later, see COPYING and NOTICE.

Build using Qt 6.12.1, GCC 16.2.1, binutils 2.47 and glibc 2.44 (Arch recipe: qt6-base 6.12.1-1, gcc 16.2.1+r23+gd564253eb6c8-1, binutils 2.47-4, glibc 2.44+r95+ga19add984c22-1, Kvantum 1.1.9-1). Runtime requires Kvantum and Qt 6 >=6.12. No V10 archive, private path, or network is used.

```sh
bash build.sh build-output
python3 package.py build-output/libcapsuleproxy.so package-output
```
The reference ELF is SHA256 84fc166147d973eea6dc51a7f1d6cfbb93c9217a06507db1056df15cb788cd7e (62832 bytes). The packaging recipe checks this exact ELF and all immutable source inputs; intentional source modifications will require updating the reference hashes and version. For regular development use build.sh or CMake. The independently built source was compiled twice in the isolated VM with that identical ELF; no source from historical V10 was copied. The packaging process uses Python tarfile and zstd; both are required.
