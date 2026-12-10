#!/usr/bin/env bash
# LibreOuya: the Android 7.1 ROM (decatf's AOSP port, as i12bretro packages
# it). A guided install from the extracted image on a USB stick, then fixes
# for what that ROM gets wrong: Bluetooth off at every boot, missing OUYA
# controller keylayouts, and a phone launcher on a TV.
#
# The install follows i12bretro's tutorial 0075: CWM flashes a TWRP that swaps
# the system and cache partitions plus the OUYA bootmenu, TWRP restores the
# prebuilt backup from the stick, then TWRP flashes TWRP, the bootmenu and the
# keylayouts again. LibreOuya does not download the image.

# F-Droid launchers offered on 7.1, in menu order: package|label
LO_A7_LAUNCHERS=(
	"com.tvlauncher|TV Launcher (F-Droid, open source, TV app grid)"
	"com.conreo.couchytv|Couchy Launcher (F-Droid, open source, one screen)"
	"fr.neamar.kiss|KISS (F-Droid, open source, phone style but light)"
)
# The OUYA controller's keylayout. If this file is there, the keylayouts zip went in.
LO_A7_OUYA_KL=/system/usr/keylayout/Vendor_2836_Product_0001.kl
LO_A7_BT_RC=/system/etc/init/libreouya_bt.rc
LO_A7_BT_SH=/system/etc/libreouya_bt.sh
LO_A7_KL_DIR=/system/usr/keylayout

cmd_android7() {
	local action=${1:-}
	[ "$#" -gt 0 ] && shift
	case $action in
	install) android7_install "$@" ;;
	fixes) android7_fixes "$@" ;;
	remove-fixes) android7_remove_fixes ;;
	*) die "usage: LibreOuya.sh android7 install <folder> | fixes [--launcher APK] [--keylayouts ZIP] | remove-fixes" ;;
	esac
}

# ---- install -------------------------------------------------------------------

# The TWRP backup inside the extracted image: the folder holding system.*.win.
android7_backup_dir() {
	local f
	f=$(find "$1" -type f -name 'system.*.win*' 2>/dev/null | LC_ALL=C sort | head -n 1)
	[ -n "$f" ] || return 1
	dirname -- "$f"
}

# Both boot (LNX) and recovery (SOS) get replaced, so both need a copy on this PC.
android7_need_backups() {
	local p missing=''
	for p in LNX SOS; do
		[ -n "$(latest_part_backup "$p")" ] || missing="$missing $p"
	done
	if [ -z "$missing" ]; then
		ok "Boot and recovery backups on this PC: $(dirname -- "$(dirname -- "$(latest_part_backup SOS)")")"
		return 0
	fi
	warn "No backup on this PC of:$missing"
	if [ "${LO_STATE_NOW:-}" != device ]; then
		err "Boot the OUYA into Android with working su and run ./LibreOuya.sh backup first."
		return 1
	fi
	ask "Take them now? (needs working su)" || return 1
	cmd_backup || return 1
	[ "$LO_DRY" = 1 ] && return 0
	for p in LNX SOS; do
		[ -n "$(latest_part_backup "$p")" ] || { err "the $p backup is still missing"; return 1; }
	done
}

android7_install() {
	local dir=${1:-} out zips=() z bk cache rc how
	[ -d "$dir" ] || die "usage: LibreOuya.sh android7 install <folder with the extracted i12bretro_OUYA_Android7_image.zip>"
	heading "Android 7.1 (DANGEROUS, guided)"
	out=$(rom_match "$dir" android7) || return 1
	mapfile -t zips <<<"$out"
	[ "${#zips[@]}" = 3 ] || die "expected 3 zips (TWRP, bootmenu, keylayouts), found ${#zips[@]}"
	bk=$(android7_backup_dir "$dir") || {
		err "no TWRP backup (a folder with system.ext4.win) under $dir."
		say "Extract i12bretro_OUYA_Android7_image.zip to the root of a FAT32 stick, then point this at the stick."
		return 1
	}
	say "Found:"
	for z in "${zips[@]}"; do
		say "  $(basename -- "$z")  sha256 $(sha256_of "$z")"
	done
	say "  TWRP backup: $(basename -- "$bk")  (in ${bk#"$dir"/})"
	pick_device_soft
	gate DANGEROUS \
		"the TWRP used here moves Android onto other partitions (system and cache swap places), and the restore replaces system, cache and data, so every app and setting on the OUYA goes. A failed step can leave the OUYA with no Android that boots. The OUYA bootmenu flashed in step 1 is what still gets you into recovery" \
		"get into CWM with ./LibreOuya.sh recovery boot and restore the CWM backup from step 1, or ./LibreOuya.sh recovery restore then ./LibreOuya.sh flash-stock" || return 0
	say "You need: a USB hub on the OUYA with the stick, a USB keyboard and a USB mouse (TWRP is driven by"
	say "touch, a mouse stands in for it), plus the micro USB cable to this PC."
	say "Known problems on this ROM: Bluetooth is off after every boot, the OUYA controller can drop out,"
	say "and it starts with a phone launcher. ./LibreOuya.sh android7 fixes deals with the first and the last."
	ask "Is that the right image, and do you have a backup plan?" || return 0
	if [ "${LO_STATE_NOW:-}" = device ]; then
		android7_need_backups || return 1
	else
		warn "The OUYA is not booted into Android, so LibreOuya cannot check for boot and recovery backups."
		ask "Go on anyway?" || return 0
	fi
	# The stick moves to the OUYA, so keep the zips on this PC for sideloading.
	cache=$LO_CACHE/android7
	act mkdir -p -- "$cache" || return 1
	for z in "${zips[@]}"; do
		act cp -- "$z" "$cache/" || return 1
	done
	zips=("$cache/$(basename -- "${zips[0]}")" "$cache/$(basename -- "${zips[1]}")" "$cache/$(basename -- "${zips[2]}")")
	say "Zips copied to $cache. Unmount the stick from this PC and plug it into the OUYA's hub now."
	pause "Stick, keyboard and mouse are on the OUYA" || return 0

	say ""
	say "Step 1 of 3, in CWM: flash TWRP and the OUYA bootmenu."
	rc=0
	rom_start_cwm || rc=$?
	case $rc in 1) return 1 ;; 2) return 0 ;; esac
	say "In CWM: backup and restore > backup. This is your way back if 7.1 does not work out."
	pause "CWM backup done" || return 0
	for z in "${zips[0]}" "${zips[1]}"; do
		rc=0
		rom_sideload "$z" "install zip > install zip from sideload" || rc=$?
		case $rc in 1) return 1 ;; 2) return 0 ;; esac
	done
	say "Read the TV: the bootmenu zip has to say it installed. Without it there is no way back into"
	say "recovery once the restore below has run."
	if ! ask "Did both zips install without errors?"; then
		err "Stop here. In CWM: reboot system now; stock Android is untouched so far."
		return 1
	fi
	say "In CWM: advanced > reboot recovery. TWRP should come up."
	pause "TWRP is up" || return 0

	say ""
	say "Step 2 of 3, in TWRP with the mouse: restore the prebuilt 7.1 backup from the stick."
	say "  Restore > Select Storage > the USB stick (Storage 1 or USB-OTG) > $(basename -- "$bk")"
	say "  Tick System, Cache and Data, then swipe to restore. Wait for it to finish."
	pause "The restore finished" || return 0

	say ""
	say "Step 3 of 3: flash TWRP, the bootmenu and the keylayouts again, in that order."
	how=$(choose "How?" \
		"From the stick in TWRP (Install, pick them, Add more Zips), the tutorial's way" \
		"Sideload them from this PC (TWRP: Advanced > ADB Sideload)") || return 0
	case $how in
	From*)
		say "In TWRP: Install > Select Storage > the stick, then:"
		for z in "${zips[@]}"; do
			say "  $(basename -- "$z")"
		done
		say "Use Add more Zips between them, then swipe to flash."
		pause "All three flashed" || return 0
		;;
	*)
		for z in "${zips[@]}"; do
			rc=0
			rom_sideload "$z" "Advanced > ADB Sideload, then swipe" || rc=$?
			case $rc in 1) return 1 ;; 2) return 0 ;; esac
		done
		;;
	esac
	say ""
	say "In TWRP: Reboot > System. The first boot takes several minutes."
	say "Then on the OUYA: Settings > About tablet > tap Build number 7 times,"
	say "Settings > Developer options > USB debugging on (and Root access, if the menu has it)."
	say "Then from this PC: ./LibreOuya.sh android7 fixes"
	ok "Install steps done."
}

# ---- fixes ---------------------------------------------------------------------

# Root on 7.1: su if the build has it, otherwise adb root on a debuggable build.
android7_root() {
	detect_su && return 0
	if [ "$(getprop_dev ro.debuggable)" = 1 ]; then
		say "No working su, but this build is debuggable, so adb itself can run as root."
		ask "Restart adb on the OUYA as root (adb root)?" || return 1
		act adb_dev root || return 1
		act adb_dev wait-for-device || return 1
		[ "$LO_DRY" = 1 ] && { LO_SU_METHOD=shell; return 0; }
		LO_SU_METHOD=''
		detect_su && return 0
	fi
	err "no root on this build: no working su and adb cannot run as root."
	say "If Settings > Developer options has Root access, set it to ADB only or Apps and ADB, then retry."
	return 1
}

# Prints yes if root jobs run in the su SELinux domain. Android 7 init will not
# start a service without its own domain, and su is the one a userdebug build has.
android7_su_domain() {
	local out
	[ "$LO_DRY" = 1 ] && { printf 'yes\n'; return 0; }
	out=$(root_job "check the SELinux domain root runs in" <<'EOF'
case "$(cat /proc/self/attr/current 2>/dev/null)" in
*:su:*) lo_say "SUDOMAIN=yes" ;;
*) lo_say "SUDOMAIN=no" ;;
esac
EOF
	) || return 1
	# Match the reported line, not the echoed job body.
	if printf '%s\n' "$out" | grep -q '^    SUDOMAIN=yes$'; then printf 'yes\n'; else printf 'no\n'; fi
}

# The boot script. IBluetoothManager on 7.1: call 5 is isEnabled, 6 is enable.
android7_bt_script() {
	cat <<'EOF'
#!/system/bin/sh
# libreouya: switch Bluetooth on after boot. The OUYA 7.1 ROM starts with it off.
# IBluetoothManager on Android 7.1: transaction 5 is isEnabled, 6 is enable.
settings put global bluetooth_on 1 >/dev/null 2>&1
n=0
while [ "$n" -lt 12 ]; do
	case "$(service call bluetooth_manager 5 2>/dev/null)" in
	*"00000000 00000001"*) exit 0 ;;
	esac
	service call bluetooth_manager 6 >/dev/null 2>&1
	sleep 5
	n=$((n + 1))
done
EOF
}

android7_bt_rc() {
	cat <<EOF
# libreouya: Bluetooth on after boot, see $LO_A7_BT_SH
service libreouya_bt /system/bin/sh $LO_A7_BT_SH
    class late_start
    user root
    seclabel u:r:su:s0
    oneshot
    disabled

on property:sys.boot_completed=1
    start libreouya_bt
EOF
}

android7_bt_now() {
	root_job "switch Bluetooth on now" <<'EOF'
service call bluetooth_manager 6 >/dev/null 2>&1
lo_say "asked Bluetooth to switch on"
EOF
}

android7_bluetooth() {
	local tmp
	if [ "$(android7_su_domain)" != yes ]; then
		warn "Root here does not run in the su SELinux domain, so Android 7's init would refuse a"
		warn "LibreOuya boot service. Bluetooth can only be switched on for this boot."
		ask "Switch Bluetooth on now?" && android7_bt_now
		return 0
	fi
	say "Adds $LO_A7_BT_RC, which init reads at boot, and the script it starts:"
	say "after boot finishes it switches Bluetooth on, checking for up to a minute."
	ask "Install the Bluetooth boot fix?" || return 0
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-a7.XXXXXX") || die "mktemp failed"
	android7_bt_script >"$tmp/bt.sh"
	android7_bt_rc >"$tmp/bt.rc"
	push_device_lib
	dpush "$tmp/bt.sh" "$LO_DEV_TMP/bt.sh" || { rm -rf -- "$tmp"; return 1; }
	dpush "$tmp/bt.rc" "$LO_DEV_TMP/bt.rc" || { rm -rf -- "$tmp"; return 1; }
	root_job "install the Bluetooth boot fix" <<EOF || { rm -rf -- "$tmp"; return 1; }
lo_install $LO_DEV_TMP/bt.sh $LO_A7_BT_SH 0755 0.0 $(md5_of "$tmp/bt.sh") a7_bt_sh
lo_install $LO_DEV_TMP/bt.rc $LO_A7_BT_RC 0644 0.0 $(md5_of "$tmp/bt.rc") a7_bt_rc
rm $LO_DEV_TMP/bt.sh $LO_DEV_TMP/bt.rc
service call bluetooth_manager 6 >/dev/null 2>&1
EOF
	rm -rf -- "$tmp"
	ok "Bluetooth boot fix installed. It runs from the next boot; Bluetooth was asked to switch on now."
}

android7_keylayouts() {
	local zip=${1:-} tmp f n=0
	if dsh "ls $LO_A7_OUYA_KL" >/dev/null 2>&1; then
		ok "OUYA controller keylayout is in place ($LO_A7_OUYA_KL)"
		return 0
	fi
	warn "No OUYA controller keylayout ($LO_A7_OUYA_KL): the controller's buttons map wrong without it."
	if [ -z "$zip" ]; then
		zip=$(prompt_value "Path to ouya-keylayouts.zip on this PC (empty to skip)" '') || return 0
		[ -n "$zip" ] || return 0
	fi
	[ -f "$zip" ] || die "no file: $zip"
	need_cmds unzip
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-kl.XXXXXX") || die "mktemp failed"
	mkdir -p -- "$tmp/zip" "$tmp/new"
	unzip -q -o "$zip" '*.kl' -d "$tmp/zip" >/dev/null 2>&1 || true
	while IFS= read -r f; do
		cp -- "$f" "$tmp/new/" && n=$((n + 1))
	done < <(find "$tmp/zip" -type f -name '*.kl')
	if [ "$n" = 0 ]; then
		rm -rf -- "$tmp"
		err "no .kl files in $zip"
		return 1
	fi
	(cd "$tmp/new" && for f in *.kl; do printf '%s %s\n' "$f" "$(md5_of "$f")"; done) >"$tmp/new/md5list"
	say "$n keylayout files in the zip. Only ones the ROM does not already have are added."
	if ! ask "Add them to $LO_A7_KL_DIR? (android7 remove-fixes takes exactly these back out)"; then
		rm -rf -- "$tmp"
		return 0
	fi
	push_device_lib
	dsh "rm -r $LO_DEV_TMP/kl 2>/dev/null" >/dev/null || true
	show_cmd adb_dev push "$tmp/new" "$LO_DEV_TMP/kl"
	if [ "$LO_DRY" != 1 ]; then
		adb_dev push "$tmp/new" "$LO_DEV_TMP/kl" >/dev/null 2>&1 || { rm -rf -- "$tmp"; die "push failed"; }
	fi
	rm -rf -- "$tmp"
	root_job "add OUYA keylayouts" <<EOF || return 1
lo_add_files $LO_DEV_TMP/kl $LO_A7_KL_DIR a7_keylayouts
rm -r $LO_DEV_TMP/kl
EOF
	ok "Keylayouts added. They are read when a controller connects, so reconnect it or reboot."
}

# Make a package the Home app. Falls back to Android's own chooser.
android7_set_home() {
	local pkg=$1 line comp='' out
	while IFS= read -r line; do
		case $line in "$pkg"/*) comp=$line ;; esac
	done < <(dsh "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME $pkg" 2>/dev/null || true)
	if [ -n "$comp" ] && safe_value "$comp"; then
		show_cmd adb shell cmd package set-home-activity "$comp"
		[ "$LO_DRY" = 1 ] && return 0
		out=$(dsh "cmd package set-home-activity $comp" 2>&1) || true
		case $out in
		*Success*)
			ok "$pkg is the Home app now"
			return 0
			;;
		esac
	fi
	say "Opening Android's Home chooser on the TV: pick the new launcher, then Always."
	act_q adb_dev shell am start -a android.intent.action.MAIN -c android.intent.category.HOME || true
}

android7_launcher() {
	local apk=${1:-} e opts=() pick pkg='' before after
	for e in "${LO_A7_LAUNCHERS[@]}"; do
		opts+=("${e#*|}")
	done
	if [ -z "$apk" ]; then
		pick=$(choose "Launcher for the TV:" "${opts[@]}" \
			"An APK file on this PC (Projectivy Launcher or any other)" \
			"Keep the launcher the ROM came with") || return 0
		case $pick in
		Keep*) return 0 ;;
		An\ APK*)
			apk=$(prompt_value "Path to the launcher APK" '') || return 0
			[ -n "$apk" ] || return 0
			;;
		*)
			for e in "${LO_A7_LAUNCHERS[@]}"; do
				[ "${e#*|}" = "$pick" ] && pkg=${e%%|*}
			done
			fdroid_get "$pkg" || return 1
			install_apk "$LO_FETCHED" || return 1
			android7_set_home "$pkg"
			return 0
			;;
		esac
	fi
	[ -f "$apk" ] || die "no file: $apk"
	before=$(mktemp "${TMPDIR:-/tmp}/libreouya-pkgs.XXXXXX") || die "mktemp failed"
	after=$before.after
	dsh 'pm list packages' >"$before" || true
	install_apk "$apk" || { rm -f -- "$before"; return 1; }
	dsh 'pm list packages' >"$after" || true
	# An empty "before" list would make every package look new.
	if [ -s "$before" ]; then
		pkg=$(grep -F -x -v -f "$before" "$after" | sed -n 's/^package://p' | head -n 1)
	fi
	rm -f -- "$before" "$after"
	if [ -n "$pkg" ]; then
		android7_set_home "$pkg"
	else
		say "The APK updated an app that was already installed. Press Home on the TV to pick it."
	fi
}

android7_fixes() {
	local launcher='' kl=''
	while [ "$#" -gt 0 ]; do
		case $1 in
		--launcher) launcher=${2:-}; shift 2 || shift ;;
		--keylayouts) kl=${2:-}; shift 2 || shift ;;
		*) die "unknown option: $1 (android7 fixes [--launcher APK] [--keylayouts ZIP])" ;;
		esac
	done
	need_ouya
	heading "Android 7.1 fixes"
	if [ "$LO_SDK" != 25 ]; then
		warn "These are for the Android 7.1 ROM (API 25). This OUYA reports API ${LO_SDK:-unknown} ($LO_ROM)."
		ask "Go on anyway?" || return 0
	fi
	android7_root || return 1
	say "Three things, each asked separately: Bluetooth at boot, controller keylayouts, a TV launcher."
	android7_bluetooth || true
	android7_keylayouts "$kl" || true
	android7_launcher "$launcher" || true
	say "The OUYA controller can still drop out on this ROM; that is in the kernel, not something a"
	say "file fixes. A wired pad or a Bluetooth pad that pairs as a classic HID device is steadier."
	ok "Fixes done. Reboot to check that Bluetooth comes up by itself."
}

android7_remove_fixes() {
	need_ouya
	heading "Remove the Android 7.1 fixes"
	android7_root || return 1
	ask "Remove the Bluetooth boot fix and the keylayouts LibreOuya added?" || return 0
	root_job "remove the Android 7.1 fixes" <<EOF
if [ -e \$LO_ST/a7_bt_rc.existed ]; then lo_restore a7_bt_rc $LO_A7_BT_RC 0644 0.0 orig; fi
if [ -e \$LO_ST/a7_bt_sh.existed ]; then lo_restore a7_bt_sh $LO_A7_BT_SH 0755 0.0 orig; fi
if [ -e \$LO_ST/a7_keylayouts.added ]; then lo_remove_added $LO_A7_KL_DIR a7_keylayouts; fi
EOF
	say "A launcher you installed stays; uninstall it in Settings > Apps if you do not want it."
}
