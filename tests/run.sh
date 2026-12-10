#!/usr/bin/env bash
# LibreOuya test suite. Plain bash, no framework. Run: bash tests/run.sh
# shellcheck source-path=SCRIPTDIR/..
set -euo pipefail

T_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P) || exit 1
T_TMP=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-test.XXXXXX")
trap 'rm -rf -- "$T_TMP"' EXIT
export XDG_CACHE_HOME=$T_TMP/cache XDG_STATE_HOME=$T_TMP/state XDG_CONFIG_HOME=$T_TMP/config
export NO_COLOR=1

pass=0
fail=0
check() {
	# check "name" expected actual
	if [ "$2" = "$3" ]; then
		pass=$((pass + 1))
		printf 'ok   %s\n' "$1"
	else
		fail=$((fail + 1))
		printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
	fi
}

# Globals read by the sourced libraries.
# shellcheck disable=SC2034
LO_ROOT=$T_ROOT
# shellcheck disable=SC2034
LO_DRY=0
# shellcheck disable=SC2034
LO_ANY_DEVICE=0
# shellcheck disable=SC2034
LO_SERIAL=''
# shellcheck disable=SC2034
LO_VERSION='test'
# shellcheck source=lib/ui.sh
. "$T_ROOT/lib/ui.sh"
# shellcheck source=lib/core.sh
. "$T_ROOT/lib/core.sh"
# shellcheck source=lib/device.sh
. "$T_ROOT/lib/device.sh"
# shellcheck source=lib/fetch.sh
. "$T_ROOT/lib/fetch.sh"
# shellcheck source=lib/net.sh
. "$T_ROOT/lib/net.sh"
# shellcheck source=lib/dns.sh
. "$T_ROOT/lib/dns.sh"
# shellcheck source=lib/library.sh
. "$T_ROOT/lib/library.sh"
# shellcheck source=lib/importer.sh
. "$T_ROOT/lib/importer.sh"
# shellcheck source=lib/certs.sh
. "$T_ROOT/lib/certs.sh"
# shellcheck source=lib/linux.sh
. "$T_ROOT/lib/linux.sh"
# shellcheck source=lib/risky.sh
. "$T_ROOT/lib/risky.sh"
# shellcheck source=lib/android7.sh
. "$T_ROOT/lib/android7.sh"
lo_init_colors
lo_init_paths

# ---- version compare
r=0; ver_ge 1.2.1427 1.0.138 || r=1; check "ver_ge newer" 0 "$r"
r=0; ver_ge 1.0.138 1.2.1427 || r=1; check "ver_ge older" 1 "$r"
r=0; ver_ge 1.2.1427 1.2.1427 || r=1; check "ver_ge equal" 0 "$r"
r=0; ver_ge 1.22.2 1.9.0 || r=1; check "ver_ge numeric not lexical" 0 "$r"

# ---- shell quoting for device jobs
# The $(reboot) value is a literal test string.
# shellcheck disable=SC2016
for v in "plain" "it's" "a b" '$(reboot)' "x'y'z"; do
	got=$(sh -c "printf '%s' $(shq "$v")")
	check "shq round trip: $v" "$v" "$got"
done
r=0; safe_value '/data/local/tmp/x.apk' || r=1; check "safe_value path" 0 "$r"
r=0; safe_value 'a;reboot' || r=1; check "safe_value rejects ;" 1 "$r"

# ---- manifest and bundled mirror files
for id in su_reroot superuser cwm_6032; do
	manifest_get "$id"
	src=${M_SOURCES%% *}
	r=0; verify_file "$T_ROOT/${src#mirror:}" >/dev/null 2>&1 || r=$?
	check "mirror verifies: $id" 0 "$r"
done
manifest_get su_community
check "md5-only entry has no sha256" "" "$M_SHA256"
check "md5-only entry md5" 8e9262aeae3382849acf3da2f82663d5 "$M_MD5"
manifest_get firmware_1427
check "firmware size" 131807880 "$M_SIZE"

# ---- F-Droid picker
got=$(fdroid_pick org.videolan.vlc "$T_ROOT/tests/fixtures/index-v2.json")
check "fdroid picks newest API16 ARMv7 build" $'/org.videolan.vlc_2.apk\tbbb\t200\t2.0' "$got"
got=$(fdroid_pick fr.neamar.kiss "$T_ROOT/tests/fixtures/index-v2.json")
check "fdroid accepts no native code" $'/fr.neamar.kiss_5.apk\tkkk\t50\t5' "$got"
got=$(fdroid_pick too.new "$T_ROOT/tests/fixtures/index-v2.json")
check "fdroid skips minSdk 21" "" "$got"
got=$(fdroid_pick not.there "$T_ROOT/tests/fixtures/index-v2.json")
check "fdroid missing package" "" "$got"

# ---- blocklist conversion
got=$(blocklist_convert <"$T_ROOT/tests/fixtures/blocklist-in.txt" | sort -u)
check "blocklist convert" "$(cat "$T_ROOT/tests/fixtures/blocklist-out.txt")" "$got"

# ---- hosts builder
in=$(printf '127.0.0.1 localhost\r\n178.254.13.17 devs.ouya.tv\r\n10.0.0.5 nas.lan\r\n# libreouya: OUYA server names\r\n')
got=$(printf '%s\n' "$in" | hosts_build "devs.ouya.tv" 159.195.22.112)
want=$(printf '127.0.0.1 localhost\n10.0.0.5 nas.lan\n# libreouya: OUYA server names\n159.195.22.112 devs.ouya.tv')
check "hosts: replaces old OUYA lines, keeps others" "$want" "$got"
got=$(printf '' | hosts_build "" 1.2.3.4)
check "hosts: empty file gets localhost" "127.0.0.1 localhost" "$got"

# ---- systems table
check "systems: every line has 9 fields" "" "$(awk -F '|' '/^[a-z0-9]/ && NF != 9 { print $1 }' "$T_ROOT/data/systems.list")"
check "systems: ids are unique" "" "$(sys_ids | sort | uniq -d)"
check "systems: alias Genesis" megadrive "$(sys_from_name Genesis)"
check "systems: alias PS1" psx "$(sys_from_name PS1)"
check "systems: alias with spaces" gba "$(sys_from_name 'Game Boy Advance')"
check "systems: id as-is" snes "$(sys_from_name snes)"
check "systems: unknown folder" "" "$(sys_from_name 'my stuff')"
sys_get psx
check "systems: psx default core" pcsx_rearmed "${S_CORES%%,*}"
r=0; ext_ok "Game (USA).CUE" "$S_EXTS" || r=1; check "ext_ok: case-insensitive" 0 "$r"
r=0; ext_ok "Game (USA).bin" "$S_EXTS" || r=1; check "ext_ok: bin is not a psx entry point" 1 "$r"
r=0; ext_ok "README" "$S_EXTS" || r=1; check "ext_ok: no extension" 1 "$r"
got=$(bios_table | awk -F '\t' '$1 == "7800 BIOS (U).rom" { print $2 }')
check "bios_table: names with spaces" 0763f1ffb006ddbe32e52d497ee848ae "$got"
got=$(bios_table | awk -F '\t' '$1 == "neogeo.zip" { print $2 }')
check "bios_table: any-copy entry" "-" "$got"
check "bios_table: md5s are 32 hex or -" "" "$(bios_table | awk -F '\t' '$2 != "-" && $2 !~ /^[0-9a-f]{32}$/ { print $1 }')"

# ---- device output parsers
m=$(printf 'rootfs / rootfs ro 0 0\r\n/dev/fuse /mnt/sdcard fuse rw 0 0\r\n/dev/block/vold/8:1 /mnt/usbdrive vfat rw 0 0\r\n/dev/block/vold/8:2 /mnt/usbdrive vfat rw 0 0\r\n/dev/block/vold/179:1 /storage/usbdisk ntfs rw 0 0\r\ntmpfs /mnt/asec tmpfs rw 0 0\r\n')
check "mounts: USB drives only, once each" $'/mnt/usbdrive vfat\n/storage/usbdisk ntfs' "$(printf '%s\n' "$m" | storage_parse_mounts)"
check "df: toolbox units" 29850022707 "$(printf 'Filesystem Size Used Free Blksize\r\n/mnt/usbdrive 29.8G 2.0G 27.8G 32768\r\n' | df_free_bytes)"
check "df: megabytes" 851443712 "$(printf 'Filesystem Size Used Free Blksize\n/data 5.4G 4.6G 812.0M 4096\n' | df_free_bytes)"
l=$(printf -- '-rw-rw-r-- root     sdcard_rw   123456 2013-06-25 12:00 Super Game (USA).sfc\r\ndrwxrwxr-x root     sdcard_rw          2013-06-25 12:01 Doom\r\n')
check "ls -l: sizes and names with spaces" $'123456\tSuper Game (USA).sfc\n-\tDoom' "$(printf '%s\n' "$l" | ls_l_parse)"

# ---- config editing
c=$T_TMP/ra.cfg
printf 'video_driver = "gl"\nsystem_directory = "default"\nsystem_directory = "dupe"\n' >"$c"
cfg_set "$c" system_directory /mnt/usbdrive/Games/bios
cfg_set "$c" rgui_browser_directory /mnt/usbdrive/Games
check "cfg_set: replaces, drops duplicates, appends" $'video_driver = "gl"\nsystem_directory = "/mnt/usbdrive/Games/bios"\nrgui_browser_directory = "/mnt/usbdrive/Games"' "$(cat "$c")"
check "cfg_get" /mnt/usbdrive/Games "$(cfg_get "$c" rgui_browser_directory)"
i=$T_TMP/ppsspp.ini
printf '[General]\nFirstRun = False\nCurrentDirectory = /sdcard/\n[Graphics]\nCurrentDirectory = x\n' >"$i"
ini_set "$i" General CurrentDirectory /mnt/usbdrive/Games/psp
check "ini_set: only in its section" $'[General]\nFirstRun = False\nCurrentDirectory = /mnt/usbdrive/Games/psp\n[Graphics]\nCurrentDirectory = x' "$(cat "$i")"
printf '[Graphics]\nX = 1\n' >"$i"
ini_set "$i" General CurrentDirectory /a
check "ini_set: adds a missing section" $'[Graphics]\nX = 1\n[General]\nCurrentDirectory = /a' "$(cat "$i")"

# ---- playlists
LO_LIB_ROOT=/mnt/usbdrive/Games
pl=$(printf 'B Game.sfc\r\na game.SMC\r\nnotes.txt\r\nnoext\r\n' | lpl_build snes /data/data/com.retroarch/cores/snes9x2010_libretro_android.so "SNES (snes9x2010)")
check "playlist: only game files, sorted" '["/mnt/usbdrive/Games/snes/a game.SMC","/mnt/usbdrive/Games/snes/B Game.sfc"]' "$(printf '%s' "$pl" | jq -c '[.items[].path]')"
check "playlist: label without extension" "a game" "$(printf '%s' "$pl" | jq -r '.items[0].label')"
check "playlist: db name matches thumbnails" "Nintendo - Super Nintendo Entertainment System.lpl" "$(printf '%s' "$pl" | jq -r '.items[0].db_name')"
check "playlist: default core" /data/data/com.retroarch/cores/snes9x2010_libretro_android.so "$(printf '%s' "$pl" | jq -r '.default_core_path')"
LO_LIB_ROOT=''

# ---- Alpine release picker
y=$(printf -- '---\n-\n  title: "Standard"\n  flavor: alpine-standard\n  file: alpine-standard-3.22.2-armv7.iso\n  sha256: aaa\n-\n  title: "Mini root filesystem"\n  flavor: alpine-minirootfs\n  file: alpine-minirootfs-3.22.2-armv7.tar.gz\n  sha256: bbb\n-\n  flavor: alpine-uboot\n  file: x\n  sha256: ccc\n')
check "alpine: picks the minirootfs" "alpine-minirootfs-3.22.2-armv7.tar.gz bbb" "$(printf '%s\n' "$y" | alpine_pick)"
y=$(printf -- '-\n  flavor: alpine-minirootfs\n  file: last.tar.gz\n  sha256: zzz\n')
check "alpine: entry at the end" "last.tar.gz zzz" "$(printf '%s\n' "$y" | alpine_pick)"

# ---- preparing a USB drive on the PC
usb=$T_TMP/usb
mkdir -p "$usb"
(ask() { return 0; }; library_prep "$usb" >/dev/null 2>&1)
check "prep-usb: ROMs folder with a folder per system" "$(sys_ids | wc -l | tr -d ' ')" "$(for d in "$usb"/ROMs/*/; do basename -- "$d"; done | grep -cvx bios)"
r=0; [ -f "$usb/ROMs/.libreouya" ] && [ -f "$usb/ROMs/bios/README.txt" ] && [ -f "$usb/ROMs/README.txt" ] || r=1
check "prep-usb: marker and README files" 0 "$r"
r=0; grep -q 'bios_CD_U.bin' "$usb/ROMs/segacd/README.txt" && grep -q 'File types: cue, chd' "$usb/ROMs/segacd/README.txt" || r=1
check "prep-usb: system README names file types and BIOS" 0 "$r"
r=0; grep -q '7800 BIOS (U).rom' "$usb/ROMs/bios/README.txt" || r=1
check "prep-usb: bios README lists every BIOS" 0 "$r"
check "usb_root: drive path" "$usb/ROMs" "$(usb_root "$usb")"
check "usb_root: ROMs path" "$usb/ROMs" "$(usb_root "$usb/ROMs/")"
printf 'x' >"$usb/ROMs/snes/Game One.sfc"
printf 'x' >"$usb/ROMs/snes/notes.doc"
printf 'x' >"$usb/ROMs/segacd/Game.cue"
printf 'x' >"$usb/ROMs/stray.nes"
out=$(library_check_usb "$usb" 2>&1)
case $out in *'snes'*'1  SNES'*) r=0 ;; *) r=1 ;; esac
check "check-usb: counts games" 0 "$r"
case $out in *'notes.doc'*) r=0 ;; *) r=1 ;; esac
check "check-usb: flags files RetroArch will not list" 0 "$r"
case $out in *'stray.nes sits in ROMs'*) r=0 ;; *) r=1 ;; esac
check "check-usb: flags games outside a system folder" 0 "$r"
case $out in *'Sega CD / Mega-CD needs a BIOS'*) r=0 ;; *) r=1 ;; esac
check "check-usb: missing required BIOS" 0 "$r"
printf 'x' >"$usb/ROMs/bios/bios_CD_U.bin"
out=$(library_check_usb "$usb" 2>&1)
case $out in *'Sega CD / Mega-CD needs a BIOS'*) r=1 ;; *) r=0 ;; esac
check "check-usb: BIOS present silences the warning" 0 "$r"
case $out in *'!! bios_CD_U.bin'*) r=0 ;; *) r=1 ;; esac
check "check-usb: wrong BIOS md5 reported" 0 "$r"
(ask() { return 0; }; library_prep "$usb" >/dev/null 2>&1)
check "prep-usb again leaves games alone" x "$(cat "$usb/ROMs/snes/Game One.sfc")"

# ---- games kept in folders, multi-file and multi-disc (a real PS1 layout)
ps=$T_TMP/stick/ROMs/psx
mkdir -p "$ps/RE2/Resident Evil 2 (USA) (Disc 1)" "$ps/RE2/Resident Evil 2 (USA) (Disc 2)" \
	"$ps/Fifth Element, The (USA)" "$ps/Army Men - Sarge's Heroes (USA)" \
	"$ps/Final Fantasy VII (USA) (Disc 1)" "$ps/Final Fantasy VII (USA) (Disc 2)" "$ps/Final Fantasy VII (USA) (Disc 3)" \
	"$ps/Fear Effect" "$T_TMP/stick/ROMs/bios"
for n in 1 2; do
	d="$ps/RE2/Resident Evil 2 (USA) (Disc $n)"
	: >"$d/Resident Evil 2 (USA) (Disc $n) (Track 1).bin"
	: >"$d/Resident Evil 2 (USA) (Disc $n) (Track 2).bin"
	printf 'FILE "Resident Evil 2 (USA) (Disc %s) (Track 1).bin" BINARY\r\n  TRACK 01 MODE2/2352\r\nFILE "Resident Evil 2 (USA) (Disc %s) (Track 2).bin" BINARY\r\n  TRACK 02 AUDIO\r\n' "$n" "$n" >"$d/Resident Evil 2 (USA) (Disc $n).cue"
done
for n in 1 2 3; do
	printf 'x' >"$ps/Final Fantasy VII (USA) (Disc $n)/Final Fantasy VII (USA) (Disc $n).chd"
done
f="$ps/Fifth Element, The (USA)"
: >"$f/Fifth Element, The (USA).cue"
for n in 01 02 03; do
	: >"$f/Fifth Element, The (USA) (Track $n).bin"
	printf 'FILE "Fifth Element, The (USA) (Track %s).bin" BINARY\n' "$n" >>"$f/Fifth Element, The (USA).cue"
done
printf 'FILE "Fifth Element, The (USA) (Track 04).bin" BINARY\n' >>"$f/Fifth Element, The (USA).cue"
a="$ps/Army Men - Sarge's Heroes (USA)"
: >"$a/Army Men - Sarge's Heroes (USA).bin"
printf 'FILE "Army Men - Sarge'"'"'s Heroes (USA).bin" BINARY\n' >"$a/Army Men - Sarge's Heroes (USA).cue"
for n in 1 2; do printf 'x' >"$ps/Fear Effect/Fear Effect (USA) (Disc $n).cue"; done
printf 'Fear Effect (USA) (Disc 1).cue\nFear Effect (USA) (Disc 2).cue\n' >"$ps/Fear Effect/Fear Effect (USA).m3u"
got=$(m3u_plan "$ps"/*)
want=$(printf '%s\t%s\n' \
	"Final Fantasy VII (USA).m3u" "Final Fantasy VII (USA) (Disc 1)/Final Fantasy VII (USA) (Disc 1).chd" \
	"Final Fantasy VII (USA).m3u" "Final Fantasy VII (USA) (Disc 2)/Final Fantasy VII (USA) (Disc 2).chd" \
	"Final Fantasy VII (USA).m3u" "Final Fantasy VII (USA) (Disc 3)/Final Fantasy VII (USA) (Disc 3).chd" \
	"RE2/Resident Evil 2 (USA).m3u" "Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).cue" \
	"RE2/Resident Evil 2 (USA).m3u" "Resident Evil 2 (USA) (Disc 2)/Resident Evil 2 (USA) (Disc 2).cue")
check "m3u: discs in subfolders and in separate folders, existing m3u left alone" "$want" "$got"
printf 'x' >"$ps/RE2/Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).chd"
check "m3u: .chd preferred over .cue for the same disc" "Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).chd" \
	"$(m3u_plan "$ps/RE2" | awk -F '\t' 'NR == 1 { print $2 }')"
rm -f -- "$ps/RE2/Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).chd"
m3u_plan "$ps"/* >"$T_TMP/plan"
m3u_write "$T_TMP/plan" "$ps" >/dev/null
check "m3u_write: relative paths, one per disc" $'Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).cue\nResident Evil 2 (USA) (Disc 2)/Resident Evil 2 (USA) (Disc 2).cue' "$(cat "$ps/RE2/Resident Evil 2 (USA).m3u")"
check "m3u_plan: nothing left once written" "" "$(m3u_plan "$ps"/*)"
got=$(cue_missing "$ps" | sed 's/ (renamed.*//; s|.*/||')
check "cue check: only the missing track, quotes and apostrophes handled" "Fifth Element, The (USA).cue: missing Fifth Element, The (USA) (Track 04).bin" "$got"

# bios_identify with a stand-in table entry, since real BIOS dumps are not in the repo
printf 'pretend bios\n' >"$T_TMP/stick/ROMs/bios/SCPH-1001.bin"
fake_md5=$(md5_of "$T_TMP/stick/ROMs/bios/SCPH-1001.bin")
: >"$T_TMP/stick/ROMs/bios/SCPH-7003.bin"
: >"$T_TMP/stick/ROMs/bios/DTLH-3000.bin"
got=$( (
	bios_table() { printf 'scph1001.bin\t%s\tPlayStation\toptional\n' "$fake_md5"; }
	bios_identify "$T_TMP/stick/ROMs/bios/SCPH-1001.bin"
	bios_identify "$T_TMP/stick/ROMs/bios/SCPH-7003.bin"
	bios_identify "$T_TMP/stick/ROMs/bios/DTLH-3000.bin"
) )
check "bios: known by md5 gets its right name, unknown PS1 names normalised" $'scph1001.bin\trenamed\tPlayStation\nscph7003.bin\tunknown\t-\ndtlh3000.bin\tunknown\t-' "$got"
out=$( (
	bios_table() { printf 'scph1001.bin\t%s\tPlayStation\toptional\n' "$fake_md5"; }
	ask() { return 0; }
	library_check_usb "$T_TMP/stick"
) 2>&1)
case $out in *'psx'*'    5  PlayStation'*) r=0 ;; *) r=1 ;; esac
check "check-usb: counts games the way the playlist will list them" 0 "$r"
case $out in *'multi-disc without an .m3u'*) r=1 ;; *) r=0 ;; esac
check "check-usb: m3u files already written are not planned again" 0 "$r"
case $out in *'missing Fifth Element, The (USA) (Track 04).bin'*) r=0 ;; *) r=1 ;; esac
check "check-usb: reports a .cue with a missing track" 0 "$r"
r=0; [ -f "$T_TMP/stick/ROMs/bios/scph1001.bin" ] && [ ! -e "$T_TMP/stick/ROMs/bios/SCPH-1001.bin" ] || r=1
check "check-usb fix: BIOS renamed to what the emulator looks for" 0 "$r"
mkdir -p "$ps/Metal Gear Solid"
for n in 1 2; do : >"$ps/Metal Gear Solid/Metal Gear Solid (USA) (Disc $n).cue"; done
out=$( (ask() { return 0; }; library_check_usb "$T_TMP/stick") 2>&1)
case $out in *'multi-disc without an .m3u: Metal Gear Solid/Metal Gear Solid (USA).m3u (2 discs)'*) r=0 ;; *) r=1 ;; esac
check "check-usb: reports a multi-disc game" 0 "$r"
r=0; [ -f "$ps/Metal Gear Solid/Metal Gear Solid (USA).m3u" ] || r=1
check "check-usb fix: m3u written next to the discs" 0 "$r"

# the OUYA side: ls -R output to playlist entries
lsr=$(printf '== psx\r\n/mnt/usbdrive/ROMs/psx:\r\nRE2\r\nFear Effect\r\nCrash (USA).chd\r\n\r\n/mnt/usbdrive/ROMs/psx/RE2:\r\nResident Evil 2 (USA).m3u\r\nResident Evil 2 (USA) (Disc 1)\r\n\r\n/mnt/usbdrive/ROMs/psx/RE2/Resident Evil 2 (USA) (Disc 1):\r\nResident Evil 2 (USA) (Disc 1).cue\r\nResident Evil 2 (USA) (Disc 1) (Track 1).bin\r\n\r\n/mnt/usbdrive/ROMs/psx/Fear Effect:\r\nFear Effect.cue\r\nFear Effect.iso\r\n== snes\r\n')
listing=$(printf '%s\n' "$lsr" | ls_r_parse /mnt/usbdrive/ROMs)
check "ls -R: relative paths per system" $'== psx\nRE2\nFear Effect\nCrash (USA).chd\nRE2/Resident Evil 2 (USA).m3u\nRE2/Resident Evil 2 (USA) (Disc 1)\nRE2/Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).cue\nRE2/Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1) (Track 1).bin\nFear Effect/Fear Effect.cue\nFear Effect/Fear Effect.iso\n== snes' "$listing"
refs=$'psx\tRE2/Resident Evil 2 (USA) (Disc 1)/Resident Evil 2 (USA) (Disc 1).cue'
check "playlist entries: m3u instead of its discs, no tracks, no iso next to a cue" $'Crash (USA).chd\nRE2/Resident Evil 2 (USA).m3u\nFear Effect/Fear Effect.cue' "$(lib_entries "$listing" "$refs" psx)"
LO_LIB_ROOT=/mnt/usbdrive/ROMs
pl=$(lib_entries "$listing" "$refs" psx | lpl_build psx /data/data/com.retroarch/cores/pcsx_rearmed_libretro_android.so "PlayStation (pcsx_rearmed)")
check "playlist: labels from file names, sorted by label" '["Crash (USA)","Fear Effect","Resident Evil 2 (USA)"]' "$(printf '%s' "$pl" | jq -c '[.items[].label]')"
check "playlist: full path into the subfolder" "/mnt/usbdrive/ROMs/psx/RE2/Resident Evil 2 (USA).m3u" "$(printf '%s' "$pl" | jq -r '.items[2].path')"
LO_LIB_ROOT=''

# ---- CHD conversion (fake chdman from tests/fakebin)
cs=$T_TMP/chd/ROMs
mkdir -p "$cs/psx/Fifth Element, The (USA)" "$cs/psx/RE2/Disc 1" "$cs/psx/RE2/Disc 2" "$cs/psx/Broken" "$cs/segacd"
touch "$cs/.libreouya"
f="$cs/psx/Fifth Element, The (USA)"
printf 'track1' >"$f/Fifth Element, The (USA) (Track 01).bin"
printf 'track2' >"$f/Fifth Element, The (USA) (Track 02).bin"
printf 'FILE "Fifth Element, The (USA) (Track 01).bin" BINARY\r\nFILE "Fifth Element, The (USA) (Track 02).bin" BINARY\r\n' >"$f/Fifth Element, The (USA).cue"
for n in 1 2; do
	printf 'x' >"$cs/psx/RE2/Disc $n/RE2 (Disc $n).bin"
	printf 'FILE "RE2 (Disc %s).bin" BINARY\n' "$n" >"$cs/psx/RE2/Disc $n/RE2 (Disc $n).cue"
done
printf 'Disc 1/RE2 (Disc 1).cue\nDisc 2/RE2 (Disc 2).cue\n' >"$cs/psx/RE2/RE2.m3u"
printf 'FILE "gone.bin" BINARY\n' >"$cs/psx/Broken/Broken.cue"
check "cue_tracks: quoted names, CRLF" $'Fifth Element, The (USA) (Track 01).bin\nFifth Element, The (USA) (Track 02).bin' "$(cue_tracks "$f/Fifth Element, The (USA).cue")"
check "chd: candidates skip games with missing tracks" 3 "$(chd_candidates "$cs/psx" | grep -c .)"
check "chd: a drive means its CD system folders" $'psx\nsegacd' "$(chd_dirs "$T_TMP/chd" | xargs -I{} basename {})"
chmod +x "$T_ROOT/tests/fakebin/chdman"
out=$( (ask() { return 0; }; PATH=$T_ROOT/tests/fakebin:$PATH FAKE_CHD_BAD='RE2 (Disc 2).chd' library_chd "$T_TMP/chd") 2>&1) || true
r=0; [ -f "$f/Fifth Element, The (USA).chd" ] && [ ! -e "$f/Fifth Element, The (USA).cue" ] && [ ! -e "$f/Fifth Element, The (USA) (Track 01).bin" ] || r=1
check "chd: converted, verified, then the .cue and every track removed" 0 "$r"
r=0; [ ! -e "$cs/psx/RE2/Disc 2/RE2 (Disc 2).chd" ] && [ -f "$cs/psx/RE2/Disc 2/RE2 (Disc 2).cue" ] && [ -f "$cs/psx/RE2/Disc 2/RE2 (Disc 2).bin" ] || r=1
check "chd: a failed verify removes the .chd and keeps the originals" 0 "$r"
check "chd: m3u points at the .chd only where it exists" $'Disc 1/RE2 (Disc 1).chd\nDisc 2/RE2 (Disc 2).cue' "$(cat "$cs/psx/RE2/RE2.m3u")"
case $out in *'Converted 2 of 3 game(s), 1 failed'*) r=0 ;; *) r=1 ;; esac
check "chd: summary counts failures" 0 "$r"
r=0; [ -f "$cs/psx/Broken/Broken.cue" ] || r=1
check "chd: a game with missing tracks is left alone" 0 "$r"
listing=$'== psx\nGame/Game.cue\nGame/Game.bin\nGame/Game.chd\nOther.cue'
check "playlist: a .chd hides the .cue it was made from" $'Game/Game.chd\nOther.cue' "$(lib_entries "$listing" '' psx)"
r=0; top_readme | grep -q 'Start is clicking the right stick (R3)' || r=1
check "prep-usb README explains the OUYA controller's Start and Select" 0 "$r"

# ---- Alpine folder safety
for v in /data/local/libreouya/linux/rootfs /mnt/usbdrive/alpine/rootfs; do
	r=0; linux_path_ok "$v" || r=1; check "linux path ok: $v" 0 "$r"
done
for v in /mnt/usbdrive /mnt/usbdrive/ /data relative/a/b /mnt/usbdrive/../x/y '/a b/c/d'; do
	r=0; linux_path_ok "$v" || r=1; check "linux path refused: $v" 1 "$r"
done

# ---- ROM catalog
check "roms: every line has 8 fields" "" "$(awk -F '|' '/^[a-z0-9]/ && NF != 8 { print $1 }' "$T_ROOT/data/roms.list")"
rd=$T_TMP/roms
mkdir -p "$rd"
: >"$rd/lineage-11-20190501-NIGHTLY-MLQ-ouya.zip"
: >"$rd/ouyabootmenu-mlq-v2.0.4.zip"
: >"$rd/recovery-clockwork-6.0.4.8-ouya.zip"
: >"$rd/gapps-kk-20140105.zip"
got=$(rom_match "$rd" lineage11 | while IFS= read -r f; do basename -- "$f"; done)
check "roms: order, optional step skipped" $'recovery-clockwork-6.0.4.8-ouya.zip\nouyabootmenu-mlq-v2.0.4.zip\nlineage-11-20190501-NIGHTLY-MLQ-ouya.zip' "$got"
: >"$rd/ouya-keylayouts.zip"
check "roms: optional step used when present" ouya-keylayouts.zip "$(rom_match "$rd" lineage11 | tail -n 1 | xargs basename)"
rm -f -- "$rd/ouyabootmenu-mlq-v2.0.4.zip"
r=0; (rom_match "$rd" lineage11 >/dev/null 2>&1) || r=1
check "roms: missing required zip fails" 1 "$r"
r=0; is_recovery_zip "$rd/recovery-clockwork-6.0.4.8-ouya.zip" || r=1; check "roms: recovery zip spotted" 0 "$r"
r=0; is_recovery_zip "$rd/ouya-keylayouts.zip" || r=1; check "roms: keylayouts are not a recovery" 1 "$r"

# ---- CA certificate planning (needs openssl)
if command -v openssl >/dev/null 2>&1; then
	cd_=$T_TMP/ca
	mkdir -p "$cd_/dev" "$cd_/split" "$cd_/new"
	for n in one two three; do
		openssl req -x509 -newkey rsa:2048 -nodes -keyout /dev/null -subj "/CN=LibreOuya test $n" -days 2 -out "$cd_/$n.pem" 2>/dev/null
	done
	cp "$cd_/one.pem" "$cd_/dev/$(openssl x509 -in "$cd_/one.pem" -noout -subject_hash_old).0"
	cat "$cd_/one.pem" "$cd_/two.pem" "$cd_/three.pem" >"$cd_/bundle.pem"
	certs_split "$cd_/bundle.pem" "$cd_/split"
	check "certs: split" 3 "$(find "$cd_/split" -type f | wc -l | tr -d ' ')"
	plan=$(certs_plan "$cd_/dev" "$cd_/split" "$cd_/new")
	check "certs: only missing roots planned" 2 "$(printf '%s\n' "$plan" | grep -c .)"
	h=$(openssl x509 -in "$cd_/two.pem" -noout -subject_hash_old)
	r=0; [ -f "$cd_/new/$h.0" ] || r=1; check "certs: Android file name" 0 "$r"
	check "certs: file is the same cert" "$(cert_fp "$cd_/two.pem")" "$(cert_fp "$cd_/new/$h.0")"
else
	printf 'skip certs tests (openssl not installed)\n'
fi

# ---- fake device: status and fail-closed prompts
# Web uploads drop the exec bit, so set it here instead of trusting git.
chmod +x "$T_ROOT"/tests/fakebin/*
export PATH=$T_ROOT/tests/fakebin:$PATH
export FAKE_ADB_LOG=$T_TMP/adb.log
out=$(bash "$T_ROOT/LibreOuya.sh" status </dev/null 2>&1) || true
case $out in *'Firmware: 1.2.1427 (latest)'*) r=0 ;; *) r=1 ;; esac
check "status reads firmware through CRLF output" 0 "$r"
case $out in *'stock OUYA su'*) r=0 ;; *) r=1 ;; esac
check "status classifies stock su" 0 "$r"
: >"$FAKE_ADB_LOG"
bash "$T_ROOT/LibreOuya.sh" root </dev/null >/dev/null 2>&1 || true
if grep -q 'su.new' "$FAKE_ADB_LOG"; then r=1; else r=0; fi
check "root without a terminal changes nothing" 0 "$r"
out=$(bash "$T_ROOT/LibreOuya.sh" -n recovery boot </dev/null 2>&1) || true
case $out in *'RISKY'*) r=0 ;; *) r=1 ;; esac
check "RISKY gate shown and refused without a terminal" 0 "$r"

out=$(bash "$T_ROOT/LibreOuya.sh" status </dev/null 2>&1) || true
case $out in *'System: stock OUYA firmware 1.2.1427'*) r=0 ;; *) r=1 ;; esac
check "status names stock firmware" 0 "$r"
out=$(FAKE_ROM=cm11 bash "$T_ROOT/LibreOuya.sh" status </dev/null 2>&1) || true
case $out in *'System: CyanogenMod 11-20190501-NIGHTLY-ouya'*) r=0 ;; *) r=1 ;; esac
check "status spots CyanogenMod" 0 "$r"
out=$(FAKE_ROM=cm11 bash "$T_ROOT/LibreOuya.sh" firmware </dev/null 2>&1) || true
case $out in *'firmware updates do not apply'*) r=0 ;; *) r=1 ;; esac
check "firmware leaves a custom ROM alone" 0 "$r"
: >"$FAKE_ADB_LOG"
FAKE_ROM=cm11 bash "$T_ROOT/LibreOuya.sh" root </dev/null >/dev/null 2>&1 || true
if grep -q 'su.new' "$FAKE_ADB_LOG"; then r=1; else r=0; fi
check "root keeps a custom ROM's su without a yes" 0 "$r"
out=$(FAKE_RA=1 FAKE_LIB=1 bash "$T_ROOT/LibreOuya.sh" library status </dev/null 2>&1) || true
case $out in *'Game library: /mnt/usbdrive/ROMs'*'27.8 GB'*) r=0 ;; *) r=1 ;; esac
check "library status reads the saved library" 0 "$r"
: >"$FAKE_ADB_LOG"
out=$(bash "$T_ROOT/LibreOuya.sh" library status </dev/null 2>&1) || true
case $out in *'no game library'*) r=0 ;; *) r=1 ;; esac
check "library status without a library asks, no terminal means no" 0 "$r"
if grep -q 'push' "$FAKE_ADB_LOG"; then r=1; else r=0; fi
check "no library, no terminal: nothing pushed" 0 "$r"
out=$(bash "$T_ROOT/LibreOuya.sh" cores </dev/null 2>&1) || true
case $out in *'RetroArch is not installed'*) r=0 ;; *) r=1 ;; esac
check "cores need RetroArch" 0 "$r"
out=$(bash "$T_ROOT/LibreOuya.sh" roms </dev/null 2>&1) || true
case $out in *'rom --from'*'LineageOS 11'*'ouyabootmenu*.zip, then'*) r=0 ;; *) r=1 ;; esac
check "roms lists the catalog" 0 "$r"
case $out in *'guided, ./LibreOuya.sh android7 install'*) r=0 ;; *) r=1 ;; esac
check "roms shows the guided Android 7.1 path" 0 "$r"

# ---- Android 7.1 ROM
a7=$T_TMP/a7stick
a7bk=$a7/TWRP/BACKUPS/015d4a8d/2020-05-17--20-43-21_N9F27M_test-keys
mkdir -p "$a7bk"
: >"$a7/UNOFFICIAL-twrp-3.2.3-0-SxC-ouya.zip"
: >"$a7/ouyabootmenu-mlq-v2.0.4.zip"
: >"$a7/ouya-keylayouts.zip"
got=$(rom_match "$a7" android7 | while IFS= read -r f; do basename -- "$f"; done)
check "android7: zips in tutorial order" $'UNOFFICIAL-twrp-3.2.3-0-SxC-ouya.zip\nouyabootmenu-mlq-v2.0.4.zip\nouya-keylayouts.zip' "$got"
r=0; android7_backup_dir "$a7" >/dev/null || r=1
check "android7: no system.*.win, no backup found" 1 "$r"
: >"$a7bk/system.ext4.win000"
: >"$a7bk/data.ext4.win"
check "android7: finds the TWRP backup folder" "$a7bk" "$(android7_backup_dir "$a7")"
got=$(android7_bt_rc)
case $got in *'seclabel u:r:su:s0'*'on property:sys.boot_completed=1'*'start libreouya_bt'*) r=0 ;; *) r=1 ;; esac
check "android7: Bluetooth service has a domain and a boot trigger" 0 "$r"
case $got in *"/system/bin/sh $LO_A7_BT_SH"*) r=0 ;; *) r=1 ;; esac
check "android7: Bluetooth service runs the installed script" 0 "$r"
if command -v mksh >/dev/null 2>&1; then
	r=0; android7_bt_script | mksh -n || r=1
	check "android7: Bluetooth boot script parses under mksh" 0 "$r"
fi
check "streaming bundle has Moonlight" 'fdroid com.limelight' "$(grep '^fdroid' "$T_ROOT/bundles/streaming.list" | cut -d ' ' -f 1,2)"
out=$(FAKE_ROM=a71 bash "$T_ROOT/LibreOuya.sh" status </dev/null 2>&1) || true
case $out in *'API 25'*'Root from adb shell: works (shell)'*) r=0 ;; *) r=1 ;; esac
check "android7: status sees API 25 and adb running as root" 0 "$r"
: >"$FAKE_ADB_LOG"
out=$(FAKE_ROM=a71 bash "$T_ROOT/LibreOuya.sh" android7 fixes </dev/null 2>&1) || true
case $out in *'controller keylayout is in place'*'Fixes done'*) r=0 ;; *) r=1 ;; esac
check "android7 fixes: checks keylayouts, finishes without a terminal" 0 "$r"
if grep -q 'bt.rc\|bt.sh' "$FAKE_ADB_LOG"; then r=1; else r=0; fi
check "android7 fixes: no terminal, Bluetooth files not pushed" 0 "$r"
out=$(bash "$T_ROOT/LibreOuya.sh" android7 fixes </dev/null 2>&1) || true
case $out in *'for the Android 7.1 ROM (API 25)'*) r=0 ;; *) r=1 ;; esac
check "android7 fixes: warns on stock firmware" 0 "$r"
out=$(bash "$T_ROOT/LibreOuya.sh" -n android7 install "$a7" </dev/null 2>&1) || true
case $out in *'ouyabootmenu-mlq-v2.0.4.zip'*'2020-05-17--20-43-21_N9F27M_test-keys'*'DANGEROUS'*) r=0 ;; *) r=1 ;; esac
check "android7 install: lists files, then the DANGEROUS gate" 0 "$r"
out=$( (find_adb; FAKE_ROM=a71 android7_set_home com.tvlauncher) 2>&1) || true
case $out in *'set-home-activity com.tvlauncher/.MainActivity'*'com.tvlauncher is the Home app now'*) r=0 ;; *) r=1 ;; esac
check "android7: sets the launcher as Home" 0 "$r"

# ---- device library under mksh (the OUYA's shell), with /system faked
if command -v mksh >/dev/null 2>&1; then
	D=$T_TMP/dev
	mkdir -p "$D/sys" "$D/tmp"
	printf 'old su\n' >"$D/sys/su"
	printf 'new su\n' >"$D/tmp/su.new"
	new_md5=$(md5_of "$D/tmp/su.new")
	old_md5=$(md5_of "$D/sys/su")
	run_dev() {
		mksh -c ". '$T_ROOT/device/lib.sh'; LO_SD='$D/sd'; LO_BK='$D/sd/backup'; LO_ST='$D/sd/state'; lo_rw() { LO_RW=1; }; lo_ro() { LO_RW=0; }; $1; lo_ok" 2>&1 || true
	}
	out=$(run_dev "lo_install '$D/tmp/su.new' '$D/sys/su' 06755 $(id -u).$(id -g) $new_md5 xbin_su")
	case $out in *LO_OK*) r=0 ;; *) r=1 ;; esac
	check "mksh lo_install succeeds" 0 "$r"
	check "mksh lo_install wrote new file" "$new_md5" "$(md5_of "$D/sys/su")"
	check "mksh lo_install kept original" "$old_md5" "$(md5_of "$D/sd/backup/xbin_su.orig")"
	out=$(run_dev "lo_install '$D/tmp/su.new' '$D/sys/su' 06755 0.0 0000 xbin_su")
	case $out in *'LO_FAIL: staged'*) r=0 ;; *) r=1 ;; esac
	check "mksh lo_install refuses wrong md5" 0 "$r"
	out=$(run_dev "lo_restore xbin_su '$D/sys/su' 06755 $(id -u).$(id -g) orig")
	check "mksh lo_restore puts original back" "$old_md5" "$(md5_of "$D/sys/su")"
	out=$(run_dev "lo_install '$D/tmp/su.new' '$D/sys/newfile' 0644 $(id -u).$(id -g) $new_md5 newfile")
	out=$(run_dev "lo_restore newfile '$D/sys/newfile' 0644 0.0 orig")
	if [ -e "$D/sys/newfile" ]; then r=1; else r=0; fi
	check "mksh lo_restore removes a file that did not exist before" 0 "$r"
	# lo_add_files / lo_remove_added
	mkdir -p "$D/stage" "$D/certs"
	printf 'existing\n' >"$D/certs/aaaa.0"
	printf 'one\n' >"$D/stage/bbbb.0"
	printf 'two\n' >"$D/stage/cccc.0"
	printf 'other\n' >"$D/stage/aaaa.0"
	(cd "$D/stage" && for f in bbbb.0 cccc.0 aaaa.0; do printf '%s %s\n' "$f" "$(md5_of "$f")"; done) >"$D/stage/md5list"
	run_dev_root() {
		mksh -c ". '$T_ROOT/device/lib.sh'; LO_SD='$D/sd'; LO_BK='$D/sd/backup'; LO_ST='$D/sd/state'; lo_rw() { LO_RW=1; }; lo_ro() { LO_RW=0; }; chown() { :; }; $1; lo_ok" 2>&1 || true
	}
	out=$(run_dev_root "lo_add_files '$D/stage' '$D/certs' cacerts")
	case $out in *'added 2 files'*LO_OK*) r=0 ;; *) r=1 ;; esac
	check "mksh lo_add_files adds new files only" 0 "$r"
	check "mksh lo_add_files leaves existing files" existing "$(cat "$D/certs/aaaa.0")"
	out=$(run_dev_root "lo_remove_added '$D/certs' cacerts")
	check "mksh lo_remove_added takes exactly those out" aaaa.0 "$(ls "$D/certs")"
	printf 'tampered\n' >"$D/stage/bbbb.0"
	out=$(run_dev_root "lo_add_files '$D/stage' '$D/certs' cacerts")
	case $out in *'LO_FAIL: staged bbbb.0'*) r=0 ;; *) r=1 ;; esac
	check "mksh lo_add_files refuses a bad md5 before writing" 0 "$r"
	check "mksh lo_add_files wrote nothing on failure" aaaa.0 "$(ls "$D/certs")"
	# lo_app_put into a fake app data folder
	mkdir -p "$D/app/com.retroarch"
	printf 'core\n' >"$D/stage/x.so"
	out=$(run_dev_root "lo_app_dir '$D/app/com.retroarch' cores; lo_app_put '$D/stage/x.so' '$D/app/com.retroarch' cores/x.so $(md5_of "$D/stage/x.so") 0755")
	case $out in *LO_OK*) r=0 ;; *) r=1 ;; esac
	check "mksh lo_app_put installs a core" 0 "$r"
	check "mksh lo_app_put content" core "$(cat "$D/app/com.retroarch/cores/x.so")"
	check "mksh lo_owner_of reads ls with a link count" "$(id -un).$(id -gn)" "$(mksh -c ". '$T_ROOT/device/lib.sh'; lo_owner_of '$D/app/com.retroarch'")"
else
	printf 'skip mksh device tests (mksh not installed)\n'
fi

# ---- menus: every entry maps to a real command
# shellcheck source=lib/menu.sh
. "$T_ROOT/lib/menu.sh"
for e in "${LO_MENU[@]}"; do
	c=${e%%|*}
	c=${c%% *}
	case $c in
	toggle-dry-run | pick-device) r=0 ;;
	*) if grep -q "^	$c) " "$T_ROOT/LibreOuya.sh"; then r=0; else r=1; fi ;;
	esac
	check "menu entry '${e%%|*}' has a command" 0 "$r"
done
out=$(bash "$T_ROOT/LibreOuyaTUI.sh" </dev/null 2>&1) || true
case $out in *'needs a terminal'* | *'needs whiptail or dialog'*) r=0 ;; *) r=1 ;; esac
check "TUI refuses to start without a terminal" 0 "$r"
out=$(bash "$T_ROOT/LibreOuya.sh" </dev/null 2>&1) || true
case $out in *'Choose a number'*) r=0 ;; *) r=1 ;; esac
check "plain list draws and exits without a terminal" 0 "$r"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
