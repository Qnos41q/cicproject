#!/bin/ksh
# BimmerDeck с CarPlay и Android Auto: ставит и удаляет их их же установщиками, по одному слову. Программы остаются отдельными.
# phone.sh state ФАЙЛ - только посмотреть: что на флешке, что в машине, есть ли сертификаты, что отмечено. Ничего не меняет.
# Отмеченное пишет программа для Windows в want.txt: слова cpl, aa или none. Файла нет - отмечено то, для чего есть сертификаты.
# phone.sh all | cpl | aa | oldcpl | uncpl | unaa - сделать. CIC сценарий не перезапускает, а оставляет метку $REBOOT.
# Ключи и сертификаты нигде не печатаются: в отчёте только «есть» или «нет».
# Без sed, grep и без ключа -p у mkdir: на CIC их нет или они отказывают. Удаление - только с проверкой ${X:?}: пустая
# переменная останавливает сценарий, а не превращает путь в корень.
PATH=/bin:/usr/bin:/sbin:/usr/sbin:/opt/bin:/mnt/EFS_RO/opt/bin:/mnt/EFS_RO/bin:/proc/boot
export PATH
umask 022
USB=${CP_USB:-/fs/usb0}
TMP=${CP_TMP:-/tmp}
HDD=${CP_HDD:-/mnt/hbdebug}
EFS=${CP_EFS:-/mnt/EFS_RO}
PLUG=${CP_PLUG:-/mnt/EFS_RO/Hmi/data/ro/Plugins}
ALTS=${CP_ALT:-/mnt/hbuser}
SHM=${CP_SHM:-/dev/shmem}
KSH=${CP_KSH:-ksh}
NAP=${CP_NAP:-1}
ME="$USB/BimmerDeck/phone"
LOG="$USB/BimmerDeck.TXT"
V="$TMP/cfwtool"
PROG="$TMP/cfw_progress"
SPL="$TMP/cfwsplash"
OWN="$TMP/cfwsplash.owner"
REBOOT="$TMP/bimmerdeck.reboot"
RUN="$TMP/bimmerdeck.bar.$$"
KEPT="bimmerdeck-carplay"
OLD="$HDD/$KEPT"
CPL="$HDD/cpl"
AAP="$HDD/aap"
[ -d "$ME" ] || exit 0
[ -x "$V" ] || { cp "$USB/CFW/cfwtool" "$V" && chmod 755 "$V"; } || exit 81

pair() { [ -s "$1" ] && [ -s "$2" ]; }
state_of() { # библиотека на флешке, в машине, пункт меню
 if [ ! -f "$3" ]; then echo no
 elif "$V" verify "$2" "$1"; then echo same
 else echo other; fi
}
look() {
 SCPL=no; SAA=no; KCPL=no; KAA=no; HOLD=no
 [ -f "$USB/CPL/libcicplay.so" ] && [ -f "$ME/cpl.sh" ] && SCPL=yes
 [ -f "$USB/AAP/libcicaa.so" ] && [ -f "$ME/aa.sh" ] && SAA=yes
 CCPL=$(state_of "$USB/CPL/libcicplay.so" "$CPL/libcicplay.so" "$PLUG/CPL/CPPlugin.so")
 CAA=$(state_of "$USB/AAP/libcicaa.so" "$AAP/libcicaa.so" "$PLUG/AAP/AAPlugin.so")
 [ "$CAA" != same ] || CAA=$(state_of "$USB/AAP/libaahmi.so" "$AAP/libaahmi.so" "$PLUG/AAP/AAPlugin.so")
 pair "$USB/MFI/certificate.p7b" "$USB/MFI/identity.pk8" && KCPL=yes
 pair "$CPL/mfi/certificate.p7b" "$CPL/mfi/identity.pk8" && KCPL=yes
 pair "$USB/AAHU.CRT" "$USB/AAHU.KEY" && KAA=yes
 pair "$AAP/hu.crt" "$AAP/hu.key" && KAA=yes
 [ -f "$OLD/complete" ] && HOLD=yes
 WCPL=no; WAA=no
 if [ -s "$ME/want.txt" ]; then
  read W1 W2 W3 < "$ME/want.txt"
  for W in $W1 $W2; do case "$W" in cpl*) WCPL=yes;; aa*) WAA=yes;; esac; done
 else WCPL=$KCPL; WAA=$KAA; fi
 [ "$SCPL" = yes ] || WCPL=no
 [ "$SAA" = yes ] || WAA=no
}
if [ "$1" = state ]; then
 look
 { echo "cpl=$SCPL"; echo "aa=$SAA"; echo "carcpl=$CCPL"; echo "caraa=$CAA"; echo "keycpl=$KCPL"; echo "keyaa=$KAA"; echo "old=$HOLD"; echo "wantcpl=$WCPL"; echo "wantaa=$WAA"; } > "$2.new" && mv -f "$2.new" "$2"
 exit 0
fi

note() { echo "$*" >> "$LOG"; }
flush() { sync 2>/dev/null; }
folder() { [ -d "$1" ] || mkdir "$1" || [ -d "$1" ]; }
forget_copy() { rm -Rf "${HDD:?}/${KEPT:?}"; }
bar() { echo "$*" > "$PROG"; }
# Полоса на экране - заставка CFW. Она закрывается сама на 100 и на ERR, поэтому шаги установщиков пересказываются без них.
bar_open() {
 rm -f "${TMP:?}/cfwsplash.owner"; bar "1 STARTING"; SPLPID=
 cp "$USB/CFW/cfwsplash" "$SPL" && chmod 755 "$SPL" || return 0
 LD_LIBRARY_PATH=/usr/lib:/lib:/lib/dll:/proc/boot:$LD_LIBRARY_PATH "$SPL" --progress "$PROG" --owner "$OWN" </dev/null >/dev/null 2>&1 &
 SPLPID=$!
}
bar_close() {
 bar "$*"; flush
 if [ -n "$SPLPID" ]; then
  N=0; while kill -0 "$SPLPID" 2>/dev/null && [ "$N" -lt 10 ]; do sleep "$NAP"; N=$((N + 1)); done
  kill "$SPLPID" 2>/dev/null; [ -f "$OWN" ] && "$SPL" --restore "$OWN"
 fi
 rm -f "${TMP:?}/cfw_progress"
}
# tell ФАЙЛ ОТ ДО ИМЯ: шаги установщика из ФАЙЛА - в общую полосу между ОТ и ДО.
# Шаг дольше 10 с показывает секунды: видно, что установка жива. Время каждого шага - в отчёте на флешке.
tell() {
 B0=$SECONDS; S0=$SECONDS; T0=
 while [ -f "$RUN" ]; do
  P=; T=; [ -s "$1" ] && read P T < "$1"
  case "$P" in
  ""|*[!0-9]*) ;;
  *)
   [ "$T" = "$T0" ] || { T0=$T; S0=$SECONDS; note "$((SECONDS - B0)) s, $4: $T"; sync 2>/dev/null; }
   W=$((SECONDS - S0)); [ "$W" -gt 10 ] && T="$T, $W S"
   [ "$P" -le 100 ] && bar "$(($2 + P * ($3 - $2) / 101)) $4: $T";;
  esac
  sleep "$NAP"
 done
}
watched() { # имя файла шагов в $TMP, ОТ ДО ИМЯ, команда...
 F=$1; A=$2; Z=$3; NM=$4; shift 4
 rm -f "${TMP:?}/${F:?}"; : > "$RUN"; tell "$TMP/$F" "$A" "$Z" "$NM" & TP=$!
 "$@"; RC=$?
 rm -f "${TMP:?}/bimmerdeck.bar.$$"; wait "$TP"; rm -f "${TMP:?}/${F:?}"
 return "$RC"
}
# copy ОТКУДА КУДА ПРАВА: только если отличается, со сверкой, замена одним движением.
copy() {
 "$V" verify "$2" "$1" && return 0
 cp "$1" "$2.new" && "$V" verify "$2.new" "$1" && chmod "$3" "$2.new" && mv -f "$2.new" "$2" && "$V" verify "$2" "$1" && return 0
 rm -f "${2:?}.new"; note "not copied: $2"; return 1
}

# ---- прежний CarPlay ----
# Копия делается один раз, перед первой заменой чужой версии. Без сертификатов: их никто не трогает. Готова, когда есть файл complete.
keep_old() {
 [ -f "$OLD/complete" ] && return 0
 [ -f "$PLUG/CPL/CPPlugin.so" ] && [ -f "$CPL/libcicplay.so" ] || return 0
 forget_copy
 for D in "$OLD" "$OLD/hdd" "$OLD/hdd/fw" "$OLD/hdd/icons" "$OLD/flash"; do folder "$D" || return 1; done
 for S in "" fw/ icons/; do
  for F in "$CPL/$S"*; do
   [ -f "$F" ] || continue
   copy "$F" "$OLD/hdd/$S${F##*/}" 644 || return 1
  done
 done
 for S in so xml manifest; do copy "$PLUG/CPL/CPPlugin.$S" "$OLD/flash/CPPlugin.$S" 644 || return 1; done
 flush; echo 1 > "$OLD/complete" && flush && note "earlier CarPlay kept"
}
flash_rw() { mount -uw "$EFS" || mount -u -w /dev/fs0p3 "$EFS"; }
flash_ro() { flush; mount -ur "$EFS" || mount -u -r /dev/fs0p3 "$EFS"; flush; }
bring_old() {
 [ -f "$OLD/complete" ] || { note "no earlier CarPlay"; return 1; }
 bar "20 CARPLAY: EARLIER VERSION"
 for D in "$CPL" "$CPL/fw" "$CPL/icons"; do folder "$D" || return 1; done
 : > "$REBOOT"
 for S in "" fw/ icons/; do
  for F in "$OLD/hdd/$S"*; do
   [ -f "$F" ] || continue
   N=${F##*/}; M=644; case "$N" in auxsrc|cicaalive|dspload) M=755;; esac
   copy "$F" "$CPL/$S$N" "$M" || return 1
  done
 done
 # Вторая половина нашей libcicplay.so (phone/control): прежней версии она чужая.
 [ -f "$OLD/hdd/libcicplau.so" ] || rm -f "${HDD:?}/cpl/libcicplau.so"
 # Настройки, которых у прежней версии не было.
 for N in maxfps.txt autostart.off nosvs.on logs.on buttons.txt drive.txt name.txt; do [ -f "$OLD/hdd/$N" ] || rm -f "${HDD:?}/cpl/${N:?}"; done
 bar "60 CARPLAY: MENU ENTRY"
 flash_rw || { note "flash not writable"; return 1; }
 GOOD=1; folder "$PLUG/CPL" || GOOD=0
 for S in so xml manifest; do
  [ "$GOOD" = 1 ] || break
  copy "$OLD/flash/CPPlugin.$S" "$PLUG/CPL/CPPlugin.$S" 555 && continue
  # Во flash мало места для двух копий сразу: сначала убрать нынешнюю.
  rm -f "${PLUG:?}/CPL/CPPlugin.${S:?}"; flush; copy "$OLD/flash/CPPlugin.$S" "$PLUG/CPL/CPPlugin.$S" 555 || GOOD=0
 done
 flash_ro || note "flash stays writable until the restart"
 [ "$GOOD" = 1 ] || return 1
 for D in "$ALTS"/*/ro/Plugins/CPL; do
  [ -d "$D" ] || continue
  for S in xml manifest; do copy "$OLD/flash/CPPlugin.$S" "$D/CPPlugin.$S" 644; done
 done
 forget_copy; flush; note "earlier CarPlay is back"
}

# ---- установка ----
# Установщик CarPlay ставит настройки с флешки поверх настроек машины. Поэтому сначала флешка берёт их у машины.
settings_cpl() {
 folder "$USB/CPLSET" || return 1
 for N in buttons.txt drive.txt name.txt maxfps.txt logs.on autostart.off nosvs.on; do
  rm -f "${USB:?}/CPLSET/${N:?}"
  if [ "$CCPL" != no ]; then [ ! -f "$CPL/$N" ] || cp "$CPL/$N" "$USB/CPLSET/$N" || return 1
  elif [ -f "$ME/CPLSET/$N" ]; then cp "$ME/CPLSET/$N" "$USB/CPLSET/$N" || return 1; fi
 done
 cp "$ME/CPLSET/switches.list" "$USB/CPLSET/switches.list"
}
# Страницы Settings отключают себя после двух сбоев подряд. Новая установка даёт им ещё одну попытку.
again_pages() { rm -f "${HDD:?}/cicfw/data/cic-telemetry/pages.try"; }
# ---- ничего не изменилось ----
# Всё, что ставит установщик, уже в машине байт в байт: не запускать его вовсе. Любое сомнение (файла нет, другой сертификат, прерванная
# установка, свои настройки на флешке, пункт меню не загрузился) - обычная установка. Журналы тогда остаются в машине до следующей.
equal() { # папка на флешке, папка в машине, имена...
 E1=$1; E2=$2; shift 2
 for N in "$@"; do [ ! -f "$E1/$N" ] || "$V" verify "$E2/$N" "$E1/$N" || return 1; done
}
blob_there() { # папка на флешке, файл в машине
 for F in "$1"/h264blob*.bin; do [ -f "$F" ] && "$V" verify "$2" "$F" && return 0; done
 return 1
}
key_there() { # сертификат на флешке, в машине
 [ ! -s "$1" ] || "$V" verify "$2" "$1"
}
alt_there() { # CPL|AAP: копии пункта для другой HmiMain
 for D in "$ALTS"/*/ro/Plugins; do
  [ -d "$D" ] || continue
  case "$1" in
  CPL) equal "$USB/CPL" "$D/CPL" CPPlugin.xml CPPlugin.manifest || return 1;;
  *) equal "$USB/AAP" "$D/AAP" AAPlugin.xml && aa_manifest "$D/AAP" || return 1;;
  esac
 done
}
cpl_there() {
 [ -s "$CPL/dvd_dm642_cpl.bin" ] || return 1
 equal "$USB/CPL" "$CPL" libcicplay.so libcicplau.so auxsrc cicaalive dspload || return 1
 equal "$USB/CPL" "$PLUG/CPL" CPPlugin.so CPPlugin.xml CPPlugin.manifest || return 1
 for F in "$USB"/CPL/fw/*.bin; do [ ! -f "$F" ] || "$V" verify "$CPL/fw/${F##*/}" "$F" || return 1; done
 for F in "$USB"/ICONS/*.png; do [ ! -f "$F" ] || "$V" verify "$CPL/icons/${F##*/}" "$F" || return 1; done
 key_there "$USB/MFI/certificate.p7b" "$CPL/mfi/certificate.p7b" && key_there "$USB/MFI/identity.pk8" "$CPL/mfi/identity.pk8" || return 1
 blob_there "$USB/CPL" "$CPL/h264blob.bin" && alt_there CPL
}
# manifest Android Auto: установщик мог подобрать другой номер соединения, остальное то же
aa_manifest() { # папка в машине
 "$V" verify "$1/AAPlugin.manifest" "$USB/AAP/AAPlugin.manifest" && return 0
 [ -f "$1/AAPlugin.manifest" ] || return 1
 I=; while IFS= read -r L || [ -n "$L" ]; do case "$L" in *"<id>"*) I=${L#*<id>}; I=${I%%</id>*}; break;; esac; done < "$1/AAPlugin.manifest"
 case "$I" in ''|*[!0-9]*) return 1;; esac
 while IFS= read -r L || [ -n "$L" ]; do case "$L" in *"<id>"*) echo "${L%%<id>*}<id>$I</id>${L#*</id>}";; *) echo "$L";; esac; done < "$USB/AAP/AAPlugin.manifest" > "$TMP/bimmerdeck.manifest"
 "$V" verify "$1/AAPlugin.manifest" "$TMP/bimmerdeck.manifest"; I=$?; rm -f "${TMP:?}/bimmerdeck.manifest"; return "$I"
}
aa_there() {
 [ -s "$AAP/dvd_dm642_aa.bin" ] && [ ! -d "$AAP/.install-prev" ] && [ ! -f "$SHM/aap.reboot_pending" ] && [ -f "$SHM/aap.loaded" ] || return 1
 for N in connector.txt CONNECTOR.TXT keymap.txt vlead_ms.txt video.txt driver.txt gps.txt dra300_ms.txt maxfps.txt segt.on AAP/dumpflash; do [ ! -f "$USB/$N" ] || return 1; done
 [ ! -f "$PLUG/CMD/CicMenuDemo.so" ] || return 1
 equal "$USB/AAP" "$AAP" libcicaa.so libcicab.so libcicau.so libaahmi.so libaahmj.so texts.bin cicaalive dspload aadsp aawireless rtl8821c_fw.bin rtl8821c_config.bin rtw8821c_fw.bin || return 1
 [ -f "$USB/AAP/aawireless" ] || [ ! -f "$AAP/aawireless" ] || return 1
 equal "$USB/AAP" "$PLUG/AAP" AAPlugin.so AAPlugin.xml && aa_manifest "$PLUG/AAP" || return 1
 key_there "$USB/AAHU.CRT" "$AAP/hu.crt" && key_there "$USB/AAHU.KEY" "$AAP/hu.key" || return 1
 blob_there "$USB/AAP/cpldsp" "$AAP/h264blob.bin" && alt_there AAP
}
do_cpl() { # ОТ ДО
 [ "$SCPL" = yes ] || { note "CarPlay: not on the stick"; WHY="CARPLAY: NOT ON THE STICK"; return 1; }
 [ "$KCPL" = yes ] || { note "CarPlay: no certificates (MFI/certificate.p7b, MFI/identity.pk8), not installed"; WHY="CARPLAY: NO CERTIFICATES"; return 1; }
 bar "$1 CARPLAY: COMPARING"
 if [ "$CCPL" = same ] && cpl_there; then note "CarPlay: the same files are in the car, skipped"; bar "$2 CARPLAY: ALREADY UP TO DATE"; sleep "$NAP"; return 0; fi
 bar "$1 CARPLAY: KEEPING THE EARLIER VERSION"
 [ "$CCPL" != other ] || keep_old || { forget_copy; note "earlier CarPlay not kept, nothing changed"; df -k "$HDD" >> "$LOG" 2>&1; WHY="CARPLAY: NO COPY OF THE EARLIER ONE"; return 1; }
 settings_cpl || { note "CarPlay settings not read, nothing changed"; WHY="CARPLAY: STICK NOT WRITABLE"; return 1; }
 CPL_PROGRESS="$TMP/cpl_progress"; CPL_DEFER_REBOOT="$REBOOT"; export CPL_PROGRESS CPL_DEFER_REBOOT
 watched cpl_progress "$1" "$2" CARPLAY "$KSH" "$ME/cpl.sh"; RC=$?
 note "CarPlay installer: $RC"
 [ "$RC" = 0 ] || { WHY="CARPLAY: SEE CPLINSTALL.TXT"; return 1; }
}
do_aa() {
 [ "$SAA" = yes ] || { note "Android Auto: not on the stick"; WHY="ANDROID AUTO: NOT ON THE STICK"; return 1; }
 [ "$KAA" = yes ] || { note "Android Auto: no certificates (AAHU.CRT, AAHU.KEY), not installed"; WHY="ANDROID AUTO: NO CERTIFICATES"; return 1; }
 bar "$1 ANDROID AUTO: COMPARING"
 if [ "$CAA" = same ] && aa_there; then note "Android Auto: the same files are in the car, skipped"; bar "$2 ANDROID AUTO: ALREADY UP TO DATE"; sleep "$NAP"; return 0; fi
 # Свои настройки машины установщик стирает, если их нет на флешке: одолжить их ему на время.
 LENT=
 for N in keymap.txt vlead_ms.txt video.txt driver.txt gps.txt dra300_ms.txt maxfps.txt segt.on; do
  [ -f "$AAP/$N" ] && [ ! -f "$USB/$N" ] && cp "$AAP/$N" "$USB/$N" && LENT="$LENT $N"
 done
 AA_DEFER_REBOOT="$REBOOT"; export AA_DEFER_REBOOT
 watched aap_progress "$1" "$2" "ANDROID AUTO" "$KSH" "$ME/aa.sh"; RC=$?
 for N in $LENT; do rm -f "${USB:?}/${N:?}"; done
 note "Android Auto installer: $RC"
 [ "$RC" = 0 ] || { WHY="ANDROID AUTO: SEE AAINSTALL.TXT"; return 1; }
 # Флешка только с кабелем поверх версии с Wi-Fi: прежняя беспроводная часть больше не нужна.
 [ -f "$USB/AAP/aawireless" ] || { adapter_back; rm -f "${HDD:?}/aap/wifi.on" "${HDD:?}/aap/aawireless" "${HDD:?}/aap/libcicau.so"; }
}
# Адаптер один: пока Android Auto ходит по Wi-Fi, CarPlay не начинает сам. Метка cpl_auto.off - что выключили мы, а не человек (radio/pages.h).
adapter() {
 if [ -f "$AAP/wifi.on" ] && [ -f "$CPL/libcicplay.so" ]; then
  [ -f "$CPL/autostart.off" ] || { : > "$AAP/cpl_auto.off" && : > "$CPL/autostart.off"; }
 fi
}
adapter_back() { [ ! -f "$AAP/cpl_auto.off" ] || rm -f "${HDD:?}/cpl/autostart.off" "${HDD:?}/aap/cpl_auto.off"; }
remove() { # cpl|aa ИМЯ
 UN_PROGRESS="$TMP/uninst_progress"; UN_REBOOT="$REBOOT"; export UN_PROGRESS UN_REBOOT
 watched uninst_progress 5 95 "$2" "$KSH" "$ME/uninstall.sh" "$1"; RC=$?
 note "$2 uninstaller: $RC"; [ "$RC" = 0 ] || { WHY="$2 NOT REMOVED"; return 1; }
}

[ -d "$USB/CPL" ] || [ -d "$USB/AAP" ] || { note "phone: the stick is gone"; exit 82; }
rm -f "${TMP:?}/bimmerdeck.reboot"; WHY=; BAD=0; look
note "== phone: $1. CarPlay in the car: $CCPL, certificates: $KCPL. Android Auto in the car: $CAA, certificates: $KAA"
bar_open; again_pages
case "$1" in
 all) do_cpl 2 50 || BAD=1; FIRST=$WHY; do_aa 50 97 || BAD=1; [ -n "$FIRST" ] && WHY=$FIRST;;
 cpl) do_cpl 2 97 || BAD=1;;
 aa) do_aa 2 97 || BAD=1;;
 oldcpl) bring_old || { BAD=1; WHY="EARLIER CARPLAY NOT RESTORED"; };;
 uncpl) remove cpl CARPLAY || BAD=1;;
 unaa) adapter_back; remove aa "ANDROID AUTO" || BAD=1;;
 *) BAD=1; WHY="UNKNOWN REQUEST";;
esac
adapter; flush
if [ "$BAD" = 1 ]; then bar_close "ERR ${WHY:-SEE BimmerDeck.TXT}"
elif [ -f "$REBOOT" ]; then bar_close "100 DONE - RESTARTING THE CIC"
else bar_close "100 NOTHING TO CHANGE"; fi
note "phone: errors $BAD"; flush
exit "$BAD"
