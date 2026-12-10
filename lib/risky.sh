#!/usr/bin/env bash
# LibreOuya RISKY and DANGEROUS steps: custom recovery, custom ROM zips,
# postmarketOS boot. Each one sits behind a typed gate and asks again before
# anything is written.

to_bootloader() {
	need_fastboot
	if [ "${LO_STATE_NOW:-}" = device ]; then
		ask "Reboot the OUYA into its bootloader (fastboot) now?" || return 1
		act adb_dev reboot bootloader
	else
		say "Put the OUYA in fastboot mode, then continue."
		pause "OUYA in fastboot" || return 1
	fi
	[ "$LO_DRY" = 1 ] && { LO_FB_SERIAL=DRYRUN; return 0; }
	wait_fastboot
}

# Make sure a copy of the stock recovery partition exists on this PC before
# anything replaces it.
need_recovery_backup() {
	local b
	b=$(latest_part_backup SOS)
	if [ -n "$b" ]; then
		ok "Recovery backup on this PC: $b"
		LO_SOS_BACKUP=$b
		return 0
	fi
	warn "No backup of this OUYA's recovery partition (SOS) on this PC yet."
	ask "Take one now? (needs a booted OUYA with working su)" || return 1
	cmd_backup || return 1
	if [ "$LO_DRY" = 1 ]; then
		say "(dry run: the real run stops here unless the SOS image was saved)"
		LO_SOS_BACKUP=dry-run
		return 0
	fi
	b=$(latest_part_backup SOS)
	[ -n "$b" ] || { err "recovery backup still missing"; return 1; }
	LO_SOS_BACKUP=$b
}

pick_recovery_img() {
	local img=${1:-}
	if [ -n "$img" ]; then
		[ -f "$img" ] || die "no file: $img"
		say "Using $img (sha256 $(sha256_of "$img"))"
		ask "Is this the recovery image you meant?" || return 1
		LO_FETCHED=$img
		return 0
	fi
	say "No image given, using the bundled ClockworkMod 6.0.3.2 for OUYA."
	fetch_entry cwm_6032
}

cmd_recovery() {
	local action=${1:-} img=${2:-}
	case $action in
	boot)
		heading "Boot a recovery image (nothing is written)"
		pick_device_soft
		gate RISKY \
			"a bad image just fails to boot; nothing is flashed" \
			"hold the power button to turn the OUYA off, then power it on normally" || return 0
		pick_recovery_img "$img" || return 0
		to_bootloader || return 1
		ask "Boot $LO_FETCHED now?" || return 0
		fb boot "$LO_FETCHED"
		;;
	flash)
		heading "Flash a custom recovery"
		need_ouya
		gate RISKY \
			"a broken recovery leaves you without the stock firmware install path until it is restored" \
			"./LibreOuya.sh recovery restore (flashes the backup of your stock recovery taken first)" || return 0
		need_recovery_backup || return 1
		pick_recovery_img "$img" || return 0
		to_bootloader || return 1
		ask "Write $LO_FETCHED to the recovery partition?" || return 0
		fb flash recovery "$LO_FETCHED" || return 1
		if ask "Boot straight into the new recovery to check it?"; then
			fb boot "$LO_FETCHED" || true
		elif ask "Reboot to Android?"; then
			fb reboot || true
		fi
		say "On stock firmware, install-recovery.sh can rewrite the stock recovery on every boot."
		say "If CWM disappears after a reboot, see ./LibreOuya.sh initd on (it offers to stop that)."
		;;
	restore)
		heading "Restore the stock recovery"
		pick_device_soft
		gate RISKY \
			"flashing the wrong file leaves recovery unusable" \
			"flash any known-good recovery image the same way" || return 0
		LO_SOS_BACKUP=$(latest_part_backup SOS)
		[ -n "$LO_SOS_BACKUP" ] || LO_SOS_BACKUP=$(prompt_value "Path to the recovery backup image" '')
		[ -f "$LO_SOS_BACKUP" ] || die "no recovery backup found"
		say "Image: $LO_SOS_BACKUP (sha256 $(sha256_of "$LO_SOS_BACKUP"))"
		to_bootloader || return 1
		ask "Write it back to the recovery partition?" || return 0
		fb flash recovery "$LO_SOS_BACKUP" || return 1
		ask "Reboot to Android?" && fb reboot
		;;
	*) die "usage: LibreOuya.sh recovery boot|flash|restore [image]" ;;
	esac
}

# ---- ROM catalog ---------------------------------------------------------------

LO_ROMS_FILE=$LO_ROOT/data/roms.list

cmd_roms() {
	local id name and api method steps notes where
	heading "Custom ROMs for the OUYA"
	say "LibreOuya does not download ROMs: get them from the places below and check them there."
	say "Install a cwm or guided one with: ./LibreOuya.sh rom --from <folder with the zips> (it picks the order)."
	while IFS='|' read -r id name and api method steps notes where; do
		case $id in '' | '#'*) continue ;; esac
		say ""
		say "$name  [$id]"
		case $method in
		cwm) say "  Android $and (API $api), install: zips through CWM, automated" ;;
		guided) say "  Android $and (API $api), install: guided, ./LibreOuya.sh $id install <folder>" ;;
		*) say "  Android $and (API $api), install: by hand, LibreOuya boots recovery" ;;
		esac
		[ "$steps" = - ] || say "  Zips in order: $(printf '%s' "$steps" | sed 's/;/ or /g; s/?/ (optional)/g; s/,/, then /g')"
		say "  $notes"
		say "  Files: $where"
	done <"$LO_ROMS_FILE"
	say ""
	say "Any ROM costs you the OUYA launcher and store. Apps that need Android 4.4 or 5.0 start working,"
	say "and LibreOuya picks F-Droid builds for the ROM's Android version automatically."
}

# rom_match <dir> <id> : prints the zips for that ROM in install order.
rom_match() {
	local dir=$1 want=$2 id name and api method steps notes where step alt opt f found
	while IFS='|' read -r id name and api method steps notes where; do
		[ "$id" = "$want" ] || continue
		case $method in
		cwm | guided) ;;
		*) die "$name is installed by hand; see ./LibreOuya.sh roms" ;;
		esac
		for step in ${steps//,/ }; do
			opt=0
			case $step in *'?') opt=1; step=${step%'?'} ;; esac
			found=''
			for alt in ${step//;/ }; do
				for f in "$dir"/$alt; do
					[ -f "$f" ] && { found=$f; break 2; }
				done
			done
			if [ -n "$found" ]; then
				printf '%s\n' "$found"
			elif [ "$opt" = 0 ]; then
				err "no file matching ${step//;/ or } in $dir"
				return 1
			fi
		done
		return 0
	done <"$LO_ROMS_FILE"
	die "no ROM '$want' in the catalog (./LibreOuya.sh roms)"
}

rom_from_dir() {
	local dir=$1 ids=() id name rest pick zips=() out
	[ -d "$dir" ] || die "no folder: $dir"
	while IFS='|' read -r id name rest; do
		case $id in '' | '#'*) continue ;; esac
		case $rest in *'|cwm|'* | *'|guided|'*) ids+=("$id: $name") ;; esac
	done <"$LO_ROMS_FILE"
	pick=$(choose "Which ROM are the zips in $dir for?" "${ids[@]}") || return 0
	# Guided ROMs have their own command, named after their id.
	case ${pick%%:*} in
	android7) cmd_android7 install "$dir"; return ;;
	esac
	out=$(rom_match "$dir" "${pick%%:*}") || return 1
	[ -n "$out" ] || return 1
	mapfile -t zips <<<"$out"
	cmd_rom "${zips[@]}"
}

is_recovery_zip() {
	case $(basename -- "$1" | tr '[:upper:]' '[:lower:]') in
	*recovery*.zip | *cwm*.zip | *twrp*.zip) return 0 ;;
	esac
	return 1
}

# Get the OUYA into CWM: boot the bundled image from fastboot (nothing written)
# or reboot into a CWM that is already flashed. Returns 1 if the user stops.
rom_start_cwm() {
	local how
	how=$(choose "How should CWM start?" \
		"Boot the bundled CWM 6.0.3.2 from fastboot (nothing written to recovery)" \
		"CWM is already flashed: reboot into recovery") || return 2
	case $how in
	Boot*)
		fetch_entry cwm_6032 || return 1
		to_bootloader || return 1
		ask "Boot CWM now?" || return 2
		fb boot "$LO_FETCHED" || return 1
		;;
	*)
		if [ "${LO_STATE_NOW:-}" = device ]; then
			ask "Reboot into recovery now?" || return 2
			act adb_dev reboot recovery
		else
			say "Boot the OUYA into recovery (Alt + PrtScn + i on a USB keyboard if needed)."
		fi
		;;
	esac
}

# Sideload one zip to a recovery that is waiting in sideload mode.
# rom_sideload <zip> <where to start sideload, shown to the user>
# Returns 0 when sent, 1 on a failure, 2 when the user stops.
rom_sideload() {
	local z=$1 where=$2
	say "In recovery: $where"
	pause "Recovery is waiting for $(basename -- "$z")" || return 2
	if [ "$LO_DRY" != 1 ]; then
		wait_adb_state sideload 300 || { err "no sideload mode seen"; return 1; }
	fi
	ask "Send $(basename -- "$z")?" || return 2
	act adb_auto sideload "$z" || { err "sideload of $z failed; read the TV before going on"; return 1; }
}

# Install one or more zips (recovery, bootmenu, ROM, keylayouts) through CWM's
# sideload, in the order given.
cmd_rom() {
	local z rc
	if [ "${1:-}" = --from ]; then
		rom_from_dir "${2:-}"
		return
	fi
	[ "$#" -gt 0 ] || die "usage: LibreOuya.sh rom <zip> [zip...] (install order), or rom --from <folder>"
	for z in "$@"; do
		[ -f "$z" ] || die "no file: $z"
	done
	heading "Install custom ROM zips"
	pick_device_soft
	gate RISKY \
		"a bad or wrong ROM can bootloop the OUYA; switching ROMs needs a data wipe, which deletes everything" \
		"restore the CWM backup you make in step 1, or restore stock recovery and run ./LibreOuya.sh flash-stock" || return 0
	say "Order matters. Common order for CyanogenMod 11: OUYA bootmenu zip, then the ROM, then keylayouts."
	say "LibreOuya does not download ROMs. Use files you got from the ROM's own page and checked."
	for z in "$@"; do
		say "  $(basename -- "$z")  sha256 $(sha256_of "$z")"
	done
	ask "Is that the right list and order?" || return 0
	if [ "${LO_STATE_NOW:-}" = device ]; then
		need_recovery_backup || return 1
	fi
	rc=0
	rom_start_cwm || rc=$?
	case $rc in 1) return 1 ;; 2) return 0 ;; esac
	say ""
	say "In CWM (keyboard arrows + Enter):"
	say "  1. backup and restore > backup   (makes a full backup on the OUYA, do not skip)"
	say "  2. If you are switching from stock or another ROM: wipe data/factory reset (WIPES EVERYTHING)"
	pause "Backup done" || return 0
	for z in "$@"; do
		rc=0
		rom_sideload "$z" "install zip > install zip from sideload" || rc=$?
		case $rc in 1) return 1 ;; 2) return 0 ;; esac
		if is_recovery_zip "$z" && [ "$z" != "${*: -1}" ]; then
			say "That zip replaced the recovery. Restart into the new one before the next zip:"
			say "  In CWM: advanced > reboot recovery (or: go back > reboot recovery)."
			pause "The new recovery is up" || return 0
		fi
	done
	say "Needed after a ROM: ./LibreOuya.sh status shows the new Android version, and app installs pick"
	say "builds for it. Root on CyanogenMod/LineageOS: Settings > Developer options > Root access."
	say "All zips sent. In CWM: reboot system now. The first boot can take several minutes."
	say "Back to stock: restore the CWM backup, or ./LibreOuya.sh recovery restore then ./LibreOuya.sh flash-stock."
}

cmd_pmos_boot() {
	local img=${1:-}
	heading "Boot postmarketOS (mainline Linux)"
	[ -f "$img" ] || die "usage: LibreOuya.sh pmos-boot <boot.img built by pmbootstrap for ouya-ouya>"
	pick_device_soft
	gate DANGEROUS \
		"this boots a different operating system kernel; it is not Android and some hardware (Wi-Fi, GPU) may not work. Nothing is written to the OUYA by this command, but anything you do inside postmarketOS (flashing, repartitioning) can wipe Android" \
		"power the OUYA off and on; it boots Android again because nothing was flashed" || return 0
	say "Image: $img (sha256 $(sha256_of "$img"))"
	to_bootloader || return 1
	ask "fastboot boot this image now?" || return 0
	fb boot "$img"
	say "Use an HDMI screen and a USB keyboard. Power-cycle to return to Android."
}

cmd_uboot() {
	heading "Mainline U-Boot (DANGEROUS, not automated)"
	say "Replacing the OUYA's bootloader with mainline U-Boot erases the whole eMMC and stops stock"
	say "Android from booting. It needs your device's SBK, the fusee-tools and re-crypt projects,"
	say "and a testpad on the board to enter APX mode. LibreOuya documents it and stops there."
	say "Read: https://docs.u-boot-project.org/en/latest/board/ouya/ouya.html"
}
