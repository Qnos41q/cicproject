#!/bin/sh
# BimmerDeck: проверка совместимости. Только читает: на CIC меняются лишь временные файлы в /tmp и файл итога $1 для меню.
# Кодировку читает штатная программа BMW codingtool, вызов - как в меню установки bmw-cic-mmi. Она может не ответить,
# поэтому у каждой программы есть предел времени. Вывод сценария - отчёт для BimmerDeck.TXT.
TMP=${CP_TMP:-/tmp}
DIR=${CP_DIR:-/mnt/hbdebug/cicfw}
HDD=${CP_HDD:-/mnt/hbdebug}
EFS=${CP_EFS:-/mnt/EFS_RO}
PLUG=${CP_PLUG:-/mnt/EFS_RO/Hmi/data/ro/Plugins}
HMI=${CP_HMI:-/usr/Hmi/bin/HmiMain}
CODE=${CP_CODE:-/opt/bin/codingtool}
NAP=${CP_NAP:-1}
V="$TMP/cfwtool"
OUT=$1
ASK="$TMP/cicpulse.ask"
ask() {
 LIMIT=$1; shift; : > "$ASK"
 "$@" </dev/null > "$ASK" 2>/dev/null &
 P=$!; N=0
 while kill -0 "$P" 2>/dev/null; do
  [ "$N" -lt "$LIMIT" ] || { kill "$P" 2>/dev/null; echo "--  $1: no answer"; : > "$ASK"; return 1; }
  sleep "$NAP"; N=$((N + 1))
 done
}
# Свободно, КБ: четвёртое поле df, как считает установщик CFW.
free_kb() {
 FREE=; ask 10 df -k "$1"
 while read A B C D E; do case "$D" in *[!0-9]*|"") ;; *) FREE=$D;; esac; done < "$ASK"
}
VERDICT=yes
no() { VERDICT=no; echo "NO  $*"; }
unsure() { [ "$VERDICT" = no ] || VERDICT=unknown; echo "??  $*"; }
echo "== compatibility / совместимость =="
OS=$(uname -srm 2>/dev/null); echo "    system: ${OS:-?}"

# Версия HMI нужна лишь для отчёта и ничего не решает: на многих подходящих CIC файла HmiMain по этому пути нет.
BUILD=
[ -f "$HMI" ] && { ask 40 "$V" hmibuild "$HMI"; read BUILD < "$ASK"; }
[ -z "$BUILD" ] || echo "OK  BMW HMI: $BUILD"

REMOTE=unknown
if [ -f "$CODE" ]; then
 ask 15 "$CODE" get gHMI fREMOTE_HMI
 while read A B C D E F; do
  [ "$A $B $C $D" = "codingtool set gHMI fREMOTE_HMI" ] || continue
  case "$E" in vAKTIV) REMOTE=yes;; v?*) REMOTE=no;; esac
 done < "$ASK"
fi
case "$REMOTE" in
 yes) echo "OK  coding REMOTE_HMI=aktiv";;
 no) no "coding REMOTE_HMI is not aktiv: the CIC shows no plugins until it is coded / без этой кодировки программы не видны в меню CIC";;
 *) unsure "coding REMOTE_HMI could not be read, check it with a coding tool / не прочитана, проверьте программой кодирования";;
esac

CFW=no
if [ -f "$DIR/runtime.so" ] && [ -f "$PLUG/CFW/CFW.so" ]; then
 CFW=other; [ "$2" = "0.12.5" ] && CFW=same
 [ -z "$2" ] && "$V" verify "$DIR/runtime.so" "${CP_USB:-/fs/usb0}/CFW/runtime.so" && CFW=same
fi
case "$CFW" in
 same) echo "OK  CFW 0.12.5 is installed / установлен";;
 other) echo "OK  CFW is installed, other version than 0.12.5 / установлен другой версии";;
 no) echo "    CFW is not installed, the stick installs it / не установлен, его поставит флешка";;
esac

free_kb "$HDD"; DISK=$FREE
if [ -z "$DISK" ]; then unsure "free disk space is unknown / место на диске неизвестно"
elif [ "$DISK" -lt 20480 ]; then no "disk: $((DISK / 1024)) MB free, 20 MB needed / мало места на диске"
else echo "OK  disk: $((DISK / 1024)) MB free / свободно"; fi
free_kb "$EFS"; FLASH=$FREE
if [ "$CFW" != no ]; then echo "    flash: ${FLASH:-?} KB free / свободно"
elif [ -z "$FLASH" ]; then unsure "free flash is unknown / место во flash неизвестно"
elif [ "$FLASH" -lt 64 ]; then no "flash: $FLASH KB free, 64 KB needed / мало места во flash"
else echo "OK  flash: $FLASH KB free / свободно"; fi

OTHER=
for D in "$PLUG"/*; do
 [ -d "$D" ] || continue
 D=${D##*/}; case "$D" in CFW|R[0-9][0-9]) ;; CPL) OTHER="$OTHER CarPlay";; *) OTHER="$OTHER $D";; esac
done
echo "    other plugins / другие программы:${OTHER:- -}"
rm -f "$ASK"
case "$VERDICT" in
 yes) echo "RESULT: compatible / подходит";;
 no) echo "RESULT: NOT compatible yet / пока не подходит";;
 *) echo "RESULT: not everything could be read / прочитано не всё";;
esac
{
 echo "verdict=$VERDICT"; echo "hmi=$BUILD"; echo "remote=$REMOTE"; echo "cfw=$CFW"
 echo "disk=${DISK:+$((DISK / 1024))}"; echo "flash=$FLASH"; echo "other=${OTHER# }"
} > "$OUT.new" && mv -f "$OUT.new" "$OUT" 2>/dev/null
rm -f "$OUT.new"
