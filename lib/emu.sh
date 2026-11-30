#!/usr/bin/env bash
# LibreOuya emulators: RetroArch cores from the libretro buildbot, standalone
# emulators, the guided emulation setup, and console mode (RetroArch at boot).

LO_CORE_URL=https://buildbot.libretro.com/nightly/android/latest/armeabi-v7a
LO_INFO_URL=https://buildbot.libretro.com/assets/frontend/info.zip

# core_fetch <core> : sets LO_FETCHED to an unpacked .so in the cache. Cached
# cores are reused for 30 days, then fetched again so they stay current.
core_fetch() {
	local core=$1 dir zip so
	dir=$LO_CACHE/cores
	zip=$dir/${core}_libretro_android.so.zip
	so=$dir/${core}_libretro_android.so
	mkdir -p -- "$dir"
	if [ -s "$so" ] && ! older_than_days "$so" 30; then
		LO_FETCHED=$so
		return 0
	fi
	if ! act curl -fsSL --retry 2 --connect-timeout 20 -o "$zip.part" -- "$LO_CORE_URL/${core}_libretro_android.so.zip"; then
		rm -f -- "$zip.part"
		return 1
	fi
	[ "$LO_DRY" = 1 ] && { LO_FETCHED=$so; return 0; }
	mv -- "$zip.part" "$zip"
	unzip -p "$zip" "${core}_libretro_android.so" >"$so.part" 2>/dev/null || {
		rm -f -- "$so.part"
		err "$core: the buildbot zip did not hold ${core}_libretro_android.so"
		return 1
	}
	mv -- "$so.part" "$so"
	LO_FETCHED=$so
}

# The app's data folder is owned by the app's own user; cores have to be too.
# The staged list holds "name md5" lines, one per core.
cores_install_job() {
	root_job "install RetroArch cores into /data/data/$LO_RA_PKG/cores" <<EOF
lo_app_dir /data/data/$LO_RA_PKG cores
while read -r n m; do
	lo_app_put $LO_DEV_TMP/cores/\$n /data/data/$LO_RA_PKG cores/\$n \$m 0755
done < $LO_DEV_TMP/cores/list
rm -r $LO_DEV_TMP/cores
EOF
}

cmd_cores() {
	local sys picked=() c got=() names=() tmp f info got_one
	need_ouya
	need_cmds unzip
	ra_detect || die "RetroArch is not installed (./LibreOuya.sh retroarch first)"
	need_su
	heading "RetroArch cores"
	say "Cores go into /data/data/$LO_RA_PKG/cores, the only place Android lets RetroArch load them"
	say "from, which is why this needs root. Without root, use RetroArch's Online Updater instead."
	if [ "$#" -gt 0 ]; then
		for sys in "$@"; do
			sys_get "$sys" || die "unknown system '$sys' (./LibreOuya.sh library systems)"
			picked+=("$sys")
		done
	else
		while IFS= read -r sys; do
			sys_get "$sys"
			say "    $(printf '%-13s' "$sys") ${S_CORES%%,*}  ($S_LABEL)"
		done < <(sys_ids)
		if ask "Install the recommended core for every system above?"; then
			mapfile -t picked < <(sys_ids)
		else
			while IFS= read -r sys; do
				sys_get "$sys"
				if ask "  $S_LABEL (${S_CORES%%,*})?"; then picked+=("$sys"); fi
			done < <(sys_ids)
		fi
	fi
	[ "${#picked[@]}" -gt 0 ] || return 0
	for sys in "${picked[@]}"; do
		sys_get "$sys"
		got_one=0
		for c in ${S_CORES//,/ }; do
			case " ${names[*]:-} " in *" $c "*) got_one=1; break ;; esac
			if core_fetch "$c"; then
				got+=("$LO_FETCHED")
				names+=("$c")
				got_one=1
				break
			fi
			warn "$c is not on the buildbot for armeabi-v7a, trying the next choice"
		done
		[ "$got_one" = 1 ] || warn "$S_LABEL: no core could be downloaded"
	done
	[ "${#got[@]}" -gt 0 ] || return 1
	if [ "$LO_DRY" != 1 ]; then
		say "From buildbot.libretro.com (no published hashes; sha256 for your records):"
		for f in "${got[@]}"; do
			say "    $(sha256_of "$f")  $(basename -- "$f")"
		done
	fi
	ask "Install these ${#got[@]} core(s) into RetroArch?" || return 0
	act_q adb_dev shell am force-stop "$LO_RA_PKG"
	push_device_lib
	[ "$LO_DRY" = 1 ] || dsh "rm -r $LO_DEV_TMP/cores 2>/dev/null; mkdir -p $LO_DEV_TMP/cores" >/dev/null
	tmp=$(mktemp "${TMPDIR:-/tmp}/libreouya-cores.XXXXXX") || die "mktemp failed"
	for f in "${got[@]}"; do
		dpush "$f" "$LO_DEV_TMP/cores/$(basename -- "$f")" || { rm -f -- "$tmp"; return 1; }
		[ "$LO_DRY" = 1 ] || printf '%s %s\n' "$(basename -- "$f")" "$(md5_of "$f")" >>"$tmp"
	done
	dpush "$tmp" "$LO_DEV_TMP/cores/list" || { rm -f -- "$tmp"; return 1; }
	rm -f -- "$tmp"
	cores_install_job || return 1
	ok "Cores installed."
	if ask "Also install the core info files (core names, BIOS lists and file types RetroArch shows)?"; then
		info=$LO_CACHE/info.zip
		if [ ! -s "$info" ] || older_than_days "$info" 30; then
			act curl -fsSL --retry 2 --connect-timeout 20 -o "$info.part" -- "$LO_INFO_URL" || return 1
			[ "$LO_DRY" = 1 ] || mv -- "$info.part" "$info"
		fi
		[ "$LO_DRY" = 1 ] && return 0
		tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-info.XXXXXX") || die "mktemp failed"
		unzip -q -o "$info" -d "$tmp" || { rm -rf -- "$tmp"; err "info.zip did not unpack"; return 1; }
		# adb push of a folder to a path that does not exist yet copies its contents there.
		dsh "rm -r $LO_DEV_TMP/info 2>/dev/null" >/dev/null || true
		act_q adb_dev push "$tmp" "$LO_DEV_TMP/info" || { rm -rf -- "$tmp"; return 1; }
		rm -rf -- "$tmp"
		root_job "install core info files" <<EOF || return 1
lo_app_dir /data/data/$LO_RA_PKG info
lo_app_copy_dir $LO_DEV_TMP/info /data/data/$LO_RA_PKG info
rm -r $LO_DEV_TMP/info
EOF
		ok "Core info files installed."
	fi
}

# Standalone emulators: F-Droid ones from bundles/emulators.list, plus the
# two worth having that LibreOuya cannot fetch for you.
cmd_emulators() {
	local apk
	need_ouya
	heading "Standalone emulators"
	say "RetroArch covers most systems. These do a few of them better on this hardware."
	cmd_bundle emulators || true
	say ""
	say "ScummVM: grab the armeabi-v7a Android APK from https://www.scummvm.org/downloads/"
	say "(it still supports Android 4.1). DraStic (DS): the developer's site is gone, so only use an"
	say "APK you trust. LibreOuya does not download either one."
	apk=$(prompt_value "Path to a ScummVM, DraStic or other emulator APK (empty to skip)" '') || return 0
	while [ -n "$apk" ]; do
		if [ -f "$apk" ]; then
			ask "Install $(basename -- "$apk") (sha256 $(sha256_of "$apk"))?" && install_apk "$apk"
		else
			err "no file: $apk"
		fi
		apk=$(prompt_value "Another APK (empty when done)" '') || return 0
	done
}

# Everything for games, in order, one question per step.
cmd_emulation() {
	local dir
	need_ouya
	heading "Guided emulation setup"
	say "Library on internal storage or USB, RetroArch with cores, standalone emulators, your games"
	say "and BIOS files, playlists, and optionally RetroArch at boot. Each step asks first."
	say "Filling a USB drive on this PC instead? Run ./LibreOuya.sh library prep-usb on it first,"
	say "copy your games in, plug it into the OUYA, then run this. Step 1 finds the drive."
	if ! lib_load; then
		if ask "Step 1: set up the game library (where games and BIOS files live)?"; then library_setup || true; fi
	else
		ok "Step 1: library already at $LO_LIB_ROOT"
	fi
	if ra_detect; then
		ok "Step 2: RetroArch is installed ($LO_RA_PKG)"
	elif ask "Step 2: install RetroArch?"; then
		cmd_retroarch || true
		LO_RA_PKG=''
		ra_detect || true
	fi
	if [ -n "$LO_RA_PKG" ] && ask "Step 3: point RetroArch (and PPSSPP) at the library?"; then library_configure || true; fi
	if [ -n "$LO_RA_PKG" ] && ask "Step 4: install RetroArch cores (needs root)?"; then cmd_cores || true; fi
	if ask "Step 5: standalone emulators (PPSSPP, Mupen64Plus AE, your own APKs)?"; then cmd_emulators || true; fi
	if ask "Step 6: copy games from this PC over the cable (skip if they are already on the USB drive)?"; then
		dir=$(prompt_value "Folder on this PC with one subfolder per system (nes, snes, psx, ...)" '') || dir=''
		[ -n "$dir" ] && { library_sync "$dir" || true; }
	fi
	if ask "Step 7: check and copy BIOS files from this PC (skip if they are already on the USB drive)?"; then
		dir=$(prompt_value "Folder of BIOS files on this PC" '') || dir=''
		[ -n "$dir" ] && { library_bios "$dir" || true; }
	fi
	if [ -n "$LO_RA_PKG" ] && ask "Step 8: build RetroArch playlists from what is on the OUYA?"; then library_playlists || true; fi
	if [ -n "$LO_RA_PKG" ] && ask "Step 9 (optional): console mode, start RetroArch at every boot?"; then cmd_console on || true; fi
	ok "Emulation setup finished. ./LibreOuya.sh library status shows what is where."
}

# ---- console mode ------------------------------------------------------------

cmd_console() {
	local f
	need_ouya
	case ${1:-} in
	on)
		heading "Console mode"
		ra_detect || die "RetroArch is not installed"
		need_su
		if ! initd_active; then
			err "console mode starts RetroArch from an init.d script; turn that on first: ./LibreOuya.sh initd on"
			return 1
		fi
		say "After every boot, once Android is up, RetroArch opens on its own. Quitting RetroArch drops"
		say "you on the normal home screen, so nothing is lost."
		ask "Turn it on?" || return 0
		f=$(mktemp "${TMPDIR:-/tmp}/libreouya-console.XXXXXX") || die "mktemp failed"
		cat >"$f" <<EOF
#!/system/bin/sh
# libreouya console mode: open RetroArch once boot has finished.
i=0
while [ "\$(getprop sys.boot_completed)" != 1 ] && [ \$i -lt 90 ]; do
	sleep 2
	i=\$((i + 1))
done
sleep 8
monkey -p $LO_RA_PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
EOF
		initd_script 95libreouya-console "$f"
		rm -f -- "$f"
		ok "Console mode on. Takes effect at the next boot. Off again: ./LibreOuya.sh console off"
		;;
	off)
		need_su
		ask "Stop opening RetroArch at boot?" || return 0
		initd_script 95libreouya-console -remove
		;;
	*) die "usage: LibreOuya.sh console on|off" ;;
	esac
}
