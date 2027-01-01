#!/bin/sh
# BimmerDeck: держит открытым меню флешки. Ставит, удаляет и перезапускает само меню (setup.c), вызывая pkg.sh из CFW,
# поэтому, даже если этот сценарий замолчит, меню работает. Всё нужное уже скопировано на диск CIC, флешка не читается.
# CIC: без sed и grep, без ключа -p у mkdir, без папок в /tmp.
PATH=/bin:/usr/bin:/sbin:/usr/sbin:/opt/bin:/mnt/EFS_RO/opt/bin:/mnt/EFS_RO/bin:$PATH
export PATH
# Экранным программам CFW нужны библиотеки графики CIC: в сценарии флешки путей к ним нет.
LD_LIBRARY_PATH=/usr/lib:/lib:/lib/dll:/proc/boot:$LD_LIBRARY_PATH
export LD_LIBRARY_PATH
USB=${CP_USB:-/fs/usb0}
TMP=${CP_TMP:-/tmp}
DIR=${CP_DIR:-/mnt/hbdebug/cicfw}
L6=${CP_L6:-/etc/L6Version.txt}
NAP=${CP_NAP:-1}
KSH=${CP_KSH:-ksh}
WAIT=${CP_WAIT:-60}
PROC=${CP_PROC:-/proc}
SH_=${CP_SHELL:-/bin/sh}
APP=cic-telemetry
RADIO=bimmerdeck-radio
DATA="$DIR/data/cic-telemetry-setup"
MENU="$DATA/menu"
STAGE="$DATA/stage"
OWN="$TMP/cicpulse.owner"
RUN="$TMP/cicpulse.run.$$"
RC="$TMP/cicpulse.rc.$$"
trap '' 1
log() { echo "$(date 2>/dev/null) $*" >> "$DATA/menu.log"; }
mine() { ME=; read ME < "$OWN"; [ "$ME" = "$$" ]; }
# Новая копия вытесняет прежнюю: без своего файла run прежнее меню закрывается. Метка владельца пишется раньше,
# иначе прежняя копия, закрываясь, сочтёт её своей и сотрёт.
echo "$$" > "$OWN" || exit 1
rm -f "$TMP"/cicpulse.run.* "$DATA/entry.txt" "$DATA/mode.txt" "$DATA/menu.log" "$DATA/cic_lang.txt" "$DATA/alive.txt" "$DATA/check.txt"
{
 N=0
 if [ -f "$L6" ]; then
  while read LINE; do
   [ -n "$LINE" ] || continue
   echo "$LINE"; N=$((N + 1)); [ "$N" -lt 5 ] || break
  done < "$L6"
 fi
 echo "OS: $(uname -srm 2>/dev/null)"
 echo "CFW: $1"
 df -k "$DIR" > "$TMP/cicpulse.df" 2>/dev/null; FREE=
 while read A B C D E; do case "$D" in *[!0-9]*|"") ;; *) FREE=$D;; esac; done < "$TMP/cicpulse.df"
 rm -f "$TMP/cicpulse.df"
 [ -n "$FREE" ] && echo "HDD: $((FREE / 1024)) MB free"
} > "$DATA/info.txt"
log "worker $$"
# Проверка совместимости идёт рядом: меню её не ждёт, итог появится в нём сам.
[ -f "$TMP/cicpulse-check.sh" ] && "$SH_" "$TMP/cicpulse-check.sh" "$DATA/check.txt" "$1" </dev/null >> "$DATA/menu.log" 2>&1 &
# Первая запись канала. Последний способ - встроенная команда ksh, если на CIC нет ни cat, ни dd.
first() {
 cat "$MENU/visible.msg" 2>/dev/null && return
 dd if="$MENU/visible.msg" bs=512 count=1 2>/dev/null && return
 Z='\0000\0000\0000\0000\0000\0000\0000\0000'; Z="$Z$Z$Z"; Z="$Z$Z$Z"; Z="$Z$Z$Z$Z$Z$Z$Z"
 print -n "\\0002\\0000\\0000\\0000\\0001\\0000\\0000\\0000$Z"
}
# Меню - это app.so в штатной cicfw-app. Первая запись канала велит показать экран, конец канала - закрыться.
# Открывшись, меню пишет alive.txt; если его нет слишком долго, меню закрывается.
feed() {
 [ "$1" = quiet ] || first
 N=0
 while [ -f "$RUN" ]; do
  sleep "$NAP"
  if [ "$1" != quiet ] && [ ! -f "$DATA/alive.txt" ]; then N=$((N + 1)); [ "$N" -lt "$WAIT" ] || break; fi
 done
}
menu() {
 rm -f "$RC"; echo 1 > "$RUN"
 for P in "$PROC"/[0-9]*; do echo "${P##*/}"; done > "$DATA/pids.txt"
 feed "$1" | {
  "$DIR/cicfw-app" "$MENU" "cic-telemetry-setup" "BimmerDeck" 0 3>/dev/null >>"$DATA/menu.log" 2>&1
  echo $? > "$RC"; rm -f "$RUN"
 }
 R=none; [ -s "$RC" ] && read R < "$RC"; rm -f "$RC"
 log "menu $1 ended: $R"
}
installed() {
 HAVE=; [ -f "$DIR/apps/$APP/active" ] && read HAVE < "$DIR/apps/$APP/active"
 HAVE=${HAVE%%[!A-Za-z0-9._-]*}
}
# Меню не открылось: программа ставится без него, итог показывает заставка CFW.
rescue() {
 log "no menu: $R"
 echo restore > "$DATA/mode.txt"; menu quiet; rm -f "$DATA/mode.txt"
 installed
 if [ "$HAVE" != "1.19.0" ]; then
  # Вид пункта выбран программой для Windows - так же, как в copie_scr.sh.
  WORD=; [ -f "$STAGE/view.txt" ] && read WORD < "$STAGE/view.txt"
  case "$WORD" in both*|menu*|suite*) [ -d "$DIR/data/$APP" ] && echo "$WORD" > "$DIR/data/$APP/view.txt";; esac
  [ -f "$STAGE-radio/plugin.ini" ] && "$SH_" "$DIR/pkg.sh" install "$STAGE-radio" "$RADIO" "1.19.0" </dev/null >/dev/null 2>&1
  "$SH_" "$DIR/pkg.sh" install "$STAGE" "$APP" "1.19.0" </dev/null >/dev/null 2>&1
  WHY=; [ -f "$DIR/pkg.status" ] && read WHY < "$DIR/pkg.status"; log "without the menu: $WHY"; installed
 fi
 if [ "$HAVE" = "1.19.0" ]; then NOTE="100 BimmerDeck $HAVE INSTALLED - RESTART THE CIC"; else NOTE="ERR NOT INSTALLED - SEE BimmerDeck.TXT"; fi
 echo "$NOTE" > "$TMP/cfw_progress"; SPL="$TMP/cfwsplash"
 if [ -f "$SPL" ]; then
  "$SPL" --progress "$TMP/cfw_progress" --owner "$SPL.owner" </dev/null >/dev/null 2>&1 &
  P=$!; N=0; while kill -0 "$P" 2>/dev/null && [ "$N" -lt 15 ]; do sleep 1; N=$((N + 1)); done
  kill "$P" 2>/dev/null; [ -f "$SPL.owner" ] && "$SPL" --restore "$SPL.owner"
 fi
 rm -f "$TMP/cfw_progress"
}
TRY=0
while :; do
 menu show
 mine || exit 0
 if [ "$R" = 0 ]; then [ -f "$DATA/alive.txt" ] || rescue; break; fi
 # 4 - экран занят другой программой CFW: подождать, пока её закроют.
 TRY=$((TRY + 1))
 if [ "$TRY" -le 3 ] || { [ "$R" = 4 ] && [ "$TRY" -le 60 ]; }; then sleep "$NAP"; else rescue; break; fi
done
mine && rm -f "$OWN"
# Журнал - на флешку, если она ещё вставлена. Иначе его заберёт следующее подключение.
if [ -d "$USB/BimmerDeck" ]; then
 while read -r LINE; do echo "$LINE"; done < "$DATA/menu.log" >> "$USB/BimmerDeck.TXT" && rm -f "$DATA/menu.log"
 sync
fi
# CarPlay и Android Auto: меню оставило слово для phone.sh (второе слово restart: сам BimmerDeck только что обновлён) и закрылось,
# потому что экран нужен полосе установки.
WORD=; NEXT=; [ -f "$DATA/phone.txt" ] && read WORD NEXT < "$DATA/phone.txt"; rm -f "${DATA:?}/phone.txt"
if [ -n "$WORD" ]; then
 rm -f "${TMP:?}/bimmerdeck.reboot"
 if [ -f "$USB/BimmerDeck/phone/phone.sh" ]; then "$KSH" "$USB/BimmerDeck/phone/phone.sh" "$WORD" </dev/null 2>> "$USB/BimmerDeck.TXT"; else log "phone $WORD: no stick"; fi
 if [ -f "$TMP/bimmerdeck.reboot" ] || [ "$NEXT" = restart ]; then rm -f "${TMP:?}/bimmerdeck.reboot"; sync; "$DIR/menu/cfwtool" sysreboot; fi
 exit 0
fi
# «Нет BimmerDeck в меню CIC»: номер пункта меняет штатный установщик CFW, он же перезапускает CIC. Не вышло - прежний выбор остаётся.
WORD=; [ -f "$DATA/entry.txt" ] && read WORD < "$DATA/entry.txt"; rm -f "$DATA/entry.txt"
if [ -n "$WORD" ] && [ -f "$USB/CFW/install.sh" ]; then
 OWNID="$DIR/connector.own"; ID="$USB/CFW/connector.txt"; MARK="$USB/BimmerDeck/connector.tmp"
 rm -f "$OWNID.old"; [ -f "$OWNID" ] && mv -f "$OWNID" "$OWNID.old"
 if [ "$WORD" = 138 ]; then
  echo 138 > "$OWNID"
  if [ ! -f "$ID" ]; then echo 138 > "$MARK" && echo 138 > "$ID"; fi
 fi
 echo "menu entry number: $WORD" >> "$USB/BimmerDeck.TXT"; sync
 if "$SH_" "$USB/CFW/install.sh"; then rm -f "$OWNID.old"
 else rm -f "$OWNID"; [ -f "$OWNID.old" ] && mv -f "$OWNID.old" "$OWNID"; fi
 [ -f "$MARK" ] && rm -f "$ID" "$MARK"
 sync
fi
exit 0
