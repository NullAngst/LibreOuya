#!/usr/bin/env bash
# LibreOuya game library: one folder per system on internal storage or a USB
# drive, BIOS checks, incremental copies from the PC, RetroArch and PPSSPP
# pointed at the right folders, RetroArch playlists, save backups.

LO_SYSTEMS_FILE=$LO_ROOT/data/systems.list
LO_LIB_CONF=$LO_DEV_SD/library.conf
LO_LIB_DIRNAME=ROMs
LO_LIB_MARK=.libreouya
LO_RA_DIR=/sdcard/RetroArch
LO_LIB_ROOT=''
LO_LIB_WRITE=''
LO_RA_PKG=''
LO_RA_CFG=''

# ---- systems table -----------------------------------------------------------

# sys_ids : every system id, one per line.
sys_ids() {
	sed -n '/^[a-z0-9]/s/|.*//p' "$LO_SYSTEMS_FILE"
}

# sys_get <id> : sets S_ID S_LABEL S_PLAYLIST S_EXTS S_CORES S_BIOS_NEED S_BIOS
# S_ALIASES S_NOTE. Returns 1 for an unknown id.
sys_get() {
	local id label pl exts cores need bios aliases note
	while IFS='|' read -r id label pl exts cores need bios aliases note; do
		case $id in '' | '#'*) continue ;; esac
		[ "$id" = "$1" ] || continue
		S_ID=$id S_LABEL=$label S_PLAYLIST=$pl S_EXTS=$exts S_CORES=$cores
		S_BIOS_NEED=$need S_BIOS=${bios#-} S_ALIASES=$aliases S_NOTE=$note
		return 0
	done <"$LO_SYSTEMS_FILE"
	return 1
}

# sys_from_name <folder name> : prints the system id for a folder name, using
# ids and aliases, case and space/underscore insensitive. Empty if unknown.
sys_from_name() {
	local n id label pl exts cores need bios aliases note a
	n=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr ' _' '--')
	while IFS='|' read -r id label pl exts cores need bios aliases note; do
		case $id in '' | '#'*) continue ;; esac
		if [ "$n" = "$id" ]; then
			printf '%s\n' "$id"
			return 0
		fi
		for a in ${aliases//,/ }; do
			if [ "$n" = "$a" ]; then
				printf '%s\n' "$id"
				return 0
			fi
		done
	done <"$LO_SYSTEMS_FILE"
	return 0
}

# ext_ok <file name> <comma list> : 0 when the extension is in the list.
ext_ok() {
	local e=${1##*.}
	[ "$e" != "$1" ] || return 1
	e=$(printf '%s' "$e" | tr '[:upper:]' '[:lower:]')
	case ",$2," in *",$e,"*) return 0 ;; esac
	return 1
}

# ---- device storage ----------------------------------------------------------

# Removable drives from `mount` output on stdin: prints "mountpoint fstype".
# Internal storage, secure and asec mounts are left out.
storage_parse_mounts() {
	tr -d '\r' | awk '
		{ mp = $2; fs = $3 }
		fs !~ /^(vfat|fuseblk|ntfs|exfat|texfat|tntfs|ext2|ext3|ext4|sdfat)$/ { next }
		mp !~ /^\/(mnt|storage)\// { next }
		mp ~ /^\/mnt\/(sdcard|secure|asec|obb|shell|media_rw|runtime)/ { next }
		mp ~ /^\/storage\/(emulated|sdcard0|self)/ { next }
		!seen[mp]++ { print mp " " fs }
	'
}

# df output (toolbox style, sizes like 5.4G or 812.0M) on stdin, prints the
# free bytes of the last line. Busybox style (1K blocks) also works.
df_free_bytes() {
	tr -d '\r' | awk '
		function bytes(v,   n, u) {
			n = v + 0; u = substr(v, length(v), 1)
			if (u == "K") return n * 1024
			if (u == "M") return n * 1048576
			if (u == "G") return n * 1073741824
			if (u == "T") return n * 1099511627776
			return n * 1024
		}
		NF >= 4 && $1 != "Filesystem" { f = $4; if ($1 ~ /^\// && NF >= 6) f = $4 }
		END { if (f != "") printf "%.0f\n", bytes(f) }
	'
}

human_bytes() {
	awk -v b="$1" 'BEGIN {
		if (b >= 1073741824) printf "%.1f GB\n", b / 1073741824
		else if (b >= 1048576) printf "%.1f MB\n", b / 1048576
		else printf "%.0f KB\n", b / 1024
	}'
}

dev_free() {
	{ dsh "df $1" || true; } | df_free_bytes
}

# ---- library config ----------------------------------------------------------

lib_load() {
	local conf
	[ -n "$LO_LIB_ROOT" ] && return 0
	conf=$(dsh "cat $LO_LIB_CONF 2>/dev/null") || conf=''
	LO_LIB_ROOT=$(printf '%s\n' "$conf" | sed -n 's/^LIB_ROOT=//p' | head -n 1)
	LO_LIB_WRITE=$(printf '%s\n' "$conf" | sed -n 's/^LIB_WRITE=//p' | head -n 1)
	[ -n "$LO_LIB_WRITE" ] || LO_LIB_WRITE=adb
	[ -n "$LO_LIB_ROOT" ]
}

lib_need() {
	lib_load && return 0
	warn "no game library set up on this OUYA yet"
	ask "Set it up now?" || return 1
	library_setup && lib_load
}

# Run a shell snippet in the library, as root when the drive needs it.
lib_sh() {
	if [ "$LO_LIB_WRITE" = root ]; then
		root_job "$1" <<EOF
$2
EOF
	else
		act adb_dev shell "$2"
	fi
}

# lib_put <local file> <device dir> : copy one file into the library.
lib_put() {
	local f=$1 dir=$2 name
	name=$(basename -- "$f")
	if [ "$LO_LIB_WRITE" != root ]; then
		act_q adb_dev push "$f" "$dir/$name" || { err "push failed: $name"; return 1; }
		return 0
	fi
	# The drive is not writable by adb: stage on /data, copy as root.
	dpush "$f" "$LO_DEV_TMP/stage.bin" || return 1
	root_job "copy $name" <<EOF >/dev/null
mkdir -p $(shq "$dir")
cat $LO_DEV_TMP/stage.bin > $(shq "$dir/$name") || lo_fail "copy failed (drive full?)"
rm $LO_DEV_TMP/stage.bin
EOF
}

# lib_put_tree <local dir> <device dir> : copy a whole folder (multi-file games).
lib_put_tree() {
	local src=$1 dst=$2 f rel
	if [ "$LO_LIB_WRITE" != root ]; then
		act_q adb_dev push "$src" "$dst/$(basename -- "$src")" || return 1
		return 0
	fi
	while IFS= read -r f; do
		rel=${f#"$src"/}
		lib_put "$f" "$dst/$(basename -- "$src")/$(dirname -- "$rel")" || return 1
	done < <(find "$src" -type f)
}

library_setup() {
	local drives mp fs opts=() prepped=() pick base root free test sys prep=0
	need_ouya
	heading "Game library"
	say "One folder per system (nes, snes, psx, ...) plus a bios folder. RetroArch, PPSSPP and the"
	say "playlists all point at it. A USB drive is the way to go for big collections: the OUYA has"
	say "about 5 GB free inside, and a USB stick or drive formatted FAT32 just works."
	drives=$({ dsh mount || true; } | storage_parse_mounts)
	while IFS=' ' read -r mp fs; do
		[ -n "$mp" ] || continue
		free=$(dev_free "$mp")
		# A drive prepared on the PC (library prep-usb) goes to the top of the list.
		if { dsh "ls $mp/$LO_LIB_DIRNAME/$LO_LIB_MARK 2>/dev/null" || true; } | grep -q "$LO_LIB_MARK"; then
			prepped+=("$mp/$LO_LIB_DIRNAME (prepared on a PC, $fs, $(human_bytes "${free:-0}") free)")
		else
			opts+=("$mp ($fs, $(human_bytes "${free:-0}") free)")
		fi
	done <<<"$drives"
	free=$(dev_free /sdcard)
	opts=("${prepped[@]}" "${opts[@]}" "internal storage (/sdcard, $(human_bytes "${free:-0}") free)")
	[ -n "$drives" ] || say "No USB drive found. Plug one in and run this again to use it."
	[ "${#prepped[@]}" -gt 0 ] && ok "Found a USB drive prepared with ./LibreOuya.sh library prep-usb."
	pick=$(choose "Where should the games live?" "${opts[@]}") || return 0
	case $pick in
	internal*) base=/sdcard ;;
	*'prepared on a PC'*) base=${pick%% *} prep=1 ;;
	*) base=${pick%% *} ;;
	esac
	if [ "$prep" = 1 ]; then
		root=$base
	else
		root=$(prompt_value "Library folder" "$base/$LO_LIB_DIRNAME") || return 0
	fi
	root=${root%/}
	safe_value "$root" || die "keep the folder name to letters, digits and . _ - / (no spaces)"
	case $pick in
	*vfat* | *fuseblk*) say "FAT32 drives cap single files at 4 GB. Fine for nearly everything up to PSP." ;;
	esac
	test=$(dsh "mkdir -p $root 2>/dev/null; echo x > $root/.libreouya_test 2>/dev/null && rm $root/.libreouya_test && echo WRITE_OK") || true
	case $test in
	*WRITE_OK*) LO_LIB_WRITE=adb ;;
	*)
		warn "adb cannot write to $root; copies will go through root (slower, needs su)"
		need_su
		LO_LIB_WRITE=root
		;;
	esac
	LO_LIB_ROOT=$root
	if [ "$prep" = 1 ]; then
		ask "Use $root as the library (folders the PC made stay as they are, missing ones are added)?" || return 0
	else
		ask "Create $root with a folder per system and $root/bios?" || return 0
	fi
	{
		printf 'mkdir -p %s/bios' "$root"
		while IFS= read -r sys; do
			printf ' %s/%s' "$root" "$sys"
		done < <(sys_ids)
		printf '\n'
	} >"$LO_RUN/mkdirs.sh"
	lib_sh "create library folders" "$(cat "$LO_RUN/mkdirs.sh")" || return 1
	printf 'LIB_ROOT=%s\nLIB_WRITE=%s\n' "$root" "$LO_LIB_WRITE" >"$LO_RUN/library.conf"
	act_q adb_dev shell "mkdir -p $LO_DEV_SD"
	dpush "$LO_RUN/library.conf" "$LO_LIB_CONF" || return 1
	ok "Library: $root (settings saved to $LO_LIB_CONF)"
	if [ "$prep" = 1 ]; then
		say "Next: ./LibreOuya.sh library configure, cores, then library playlists for the games on the drive."
	else
		say "Next: ./LibreOuya.sh library sync <folder on this PC>, then library configure."
	fi
}

# ---- preparing a USB drive on the PC -------------------------------------------
# No OUYA needed: make the ROMs folder layout on a drive mounted on this PC, so
# games can be copied in with any file manager before the drive ever sees the
# OUYA. library setup on the OUYA recognises the drive by its marker file.

# bios_names <bios field> : one BIOS file name per line.
bios_names() {
	printf '%s\n' "$1" | awk '{ while (match($0, /:[0-9a-f-]+( |$)/)) { print substr($0, 1, RSTART - 1); $0 = substr($0, RSTART + RLENGTH) } }'
}

# sys_readme <system> : the README.txt that goes in a system's folder.
sys_readme() {
	local n
	sys_get "$1"
	printf '%s games go in this folder.\n\n' "$S_LABEL"
	printf 'File types: %s\n' "$(printf '%s' "$S_EXTS" | sed 's/,/, /g')"
	printf 'Emulator: RetroArch, %s core' "${S_CORES%%,*}"
	case $1 in
	psp) printf ' (or standalone PPSSPP)' ;;
	nds) printf ' (DraStic, if you install it, is much faster)' ;;
	n64) printf ' (or standalone Mupen64Plus AE)' ;;
	scummvm) printf ' (or standalone ScummVM; one folder per game)' ;;
	esac
	printf '\n'
	case $S_BIOS_NEED in
	required)
		printf 'BIOS needed in the bios folder (one of these, for your region):\n'
		bios_names "$S_BIOS" | while IFS= read -r n; do printf '  %s\n' "$n"; done
		;;
	optional)
		printf 'BIOS optional, in the bios folder:\n'
		bios_names "$S_BIOS" | while IFS= read -r n; do printf '  %s\n' "$n"; done
		;;
	esac
	case $1 in
	psx | segacd | pcenginecd) printf 'Keep each .cue next to its .bin tracks, or use .chd, which is one smaller file.\n' ;;
	esac
	printf 'Note: %s\n\n' "$S_NOTE"
	printf 'Only put games here that you own. Subfolders are fine for multi-file games.\n'
}

bios_readme() {
	local sys n
	printf 'BIOS files for every system go in this folder, all together, no subfolders.\n'
	printf 'Dump them from hardware you own. Names must match exactly.\n\n'
	while IFS= read -r sys; do
		sys_get "$sys"
		[ "$S_BIOS_NEED" = none ] && continue
		printf '%s (%s):\n' "$S_LABEL" "$S_BIOS_NEED"
		bios_names "$S_BIOS" | while IFS= read -r n; do printf '  %s\n' "$n"; done
	done < <(sys_ids)
	printf '\nCheck them from your PC with: ./LibreOuya.sh library check-usb <drive>\n'
}

top_readme() {
	printf 'LibreOuya game library\n\n'
	printf 'Put each game in the folder for its system (nes, snes, psx, ...), and BIOS files in bios.\n'
	printf 'Each folder has a README.txt saying what goes there.\n\n'
	printf 'Then plug this drive into the OUYA and run ./LibreOuya.sh emulation (or library setup,\n'
	printf 'library configure, cores and library playlists). Setup finds this folder by itself.\n'
	printf 'After adding more games later, run ./LibreOuya.sh library playlists again.\n\n'
	printf 'Do not rename the system folders; RetroArch playlists are built from them.\n'
}

# usb_root <dir> : the ROMs folder for a drive path, or the path itself when it
# already is one.
usb_root() {
	local d=${1%/}
	if [ -d "$d/$LO_LIB_DIRNAME" ]; then
		printf '%s\n' "$d/$LO_LIB_DIRNAME"
	elif [ "$(basename -- "$d")" = "$LO_LIB_DIRNAME" ] || [ -f "$d/$LO_LIB_MARK" ]; then
		printf '%s\n' "$d"
	else
		printf '%s\n' "$d/$LO_LIB_DIRNAME"
	fi
}

library_prep() {
	local dir=${1:-} root fstype sys
	[ -d "$dir" ] || die "usage: LibreOuya.sh library prep-usb <the USB drive's folder on this PC, e.g. /media/you/OUYAGAMES>"
	heading "Prepare a USB drive for the OUYA"
	if command -v findmnt >/dev/null 2>&1; then
		fstype=$(findmnt -n -o FSTYPE --target "$dir" 2>/dev/null) || fstype=''
		case $fstype in
		vfat | msdos) ok "$dir is FAT32" ;;
		'') ;;
		*) warn "$dir is on $fstype. The OUYA reliably mounts FAT32; see the README's USB section to format it" ;;
		esac
	fi
	[ -w "$dir" ] || die "cannot write to $dir (mounted read-only, or not your user's?)"
	root=$(usb_root "$dir")
	if [ -d "$root" ]; then
		say "$root is already there: missing folders are added and the README.txt files refreshed."
		say "Games already in it are not touched."
	else
		say "Makes $root with a folder per system, a bios folder, and a README.txt in each"
		say "saying which file types, emulator and BIOS files go there."
	fi
	ask "Go ahead?" || return 0
	if [ "$LO_DRY" = 1 ]; then
		say "(dry run: would create $root, $root/bios and $(sys_ids | wc -l | tr -d ' ') system folders)"
		return 0
	fi
	mkdir -p -- "$root/bios" || die "could not create $root"
	top_readme >"$root/README.txt"
	bios_readme >"$root/bios/README.txt"
	printf 'LibreOuya game library\n' >"$root/$LO_LIB_MARK"
	while IFS= read -r sys; do
		mkdir -p -- "$root/$sys"
		sys_readme "$sys" >"$root/$sys/README.txt"
	done < <(sys_ids)
	ok "Ready: $root with $(sys_ids | wc -l | tr -d ' ') system folders and bios."
	say "Copy your games into it, then check them with: ./LibreOuya.sh library check-usb $dir"
	say "Safely remove the drive before unplugging it (sync, or your file manager's eject)."
}

# library_check_usb <drive or ROMs folder on this PC> : games per system,
# files in the wrong place, BIOS check, missing required BIOS. Changes nothing.
library_check_usb() {
	local dir=${1:-} root sys f name games other ex total=0 bios_here
	[ -d "$dir" ] || die "usage: LibreOuya.sh library check-usb <the USB drive's folder on this PC>"
	root=$(usb_root "$dir")
	[ -d "$root" ] || die "no $LO_LIB_DIRNAME folder in $dir; run: ./LibreOuya.sh library prep-usb $dir"
	heading "Check $root"
	for f in "$root"/*; do
		[ -f "$f" ] || continue
		case $(basename -- "$f") in README.txt) continue ;; esac
		warn "$(basename -- "$f") sits in $LO_LIB_DIRNAME itself; move it into its system's folder"
	done
	bios_here=$(for f in "$root"/bios/*; do [ -f "$f" ] && basename -- "$f"; done)
	while IFS= read -r sys; do
		sys_get "$sys"
		[ -d "$root/$sys" ] || { warn "folder $sys is missing (library prep-usb adds it)"; continue; }
		games=0 other=0 ex=''
		for f in "$root/$sys"/*; do
			[ -e "$f" ] || continue
			name=$(basename -- "$f")
			case $name in README.txt | .*) continue ;; esac
			if [ -d "$f" ] || ext_ok "$name" "$S_EXTS"; then
				games=$((games + 1))
			else
				other=$((other + 1))
				[ -n "$ex" ] || ex=$name
			fi
		done
		[ "$games" -gt 0 ] || [ "$other" -gt 0 ] || continue
		total=$((total + games))
		say "  $(printf '%-13s %5d' "$sys" "$games")  $S_LABEL"
		case $sys in
		psx | segacd | pcenginecd) [ "$other" -gt 0 ] && say "                       plus $other track/other file(s), fine for .bin tracks next to .cue sheets" ;;
		*) [ "$other" -gt 0 ] && warn "$sys: $other file(s) RetroArch will not list, like $ex (types: $S_EXTS)" ;;
		esac
		if [ "$games" -gt 0 ] && [ "$S_BIOS_NEED" = required ] &&
			! printf '%s\n' "$bios_here" | grep -qxF -f <(bios_names "$S_BIOS"); then
			warn "$S_LABEL needs a BIOS in bios/: $(bios_names "$S_BIOS" | tr '\n' ' ')"
		fi
	done < <(sys_ids)
	say "Games: $total"
	if [ -n "$(printf '%s' "$bios_here" | grep -vxF README.txt)" ]; then
		say "BIOS files:"
		bios_check "$root/bios"
	fi
}

# One device call that lists every system folder:
#   == id
#   file names...
lib_listing() {
	local cmd='' sys
	while IFS= read -r sys; do
		cmd="$cmd echo '== $sys'; ls $LO_LIB_ROOT/$sys 2>/dev/null;"
	done < <(sys_ids)
	dsh "$cmd" || true
}

library_status() {
	local free
	need_ouya
	lib_need || return 1
	heading "Game library: $LO_LIB_ROOT"
	free=$(dev_free "$LO_LIB_ROOT")
	say "Free space: $(human_bytes "${free:-0}"), copies via: $LO_LIB_WRITE"
	lib_listing | awk -v f="$LO_SYSTEMS_FILE" '
		BEGIN { FS = "|"; while ((getline l < f) > 0) { if (l ~ /^[a-z0-9]/) { split(l, a, "|"); lab[a[1]] = a[2]; ord[++n] = a[1] } } FS = " " }
		/^== / { cur = $2; next }
		cur != "" && NF { c[cur]++ }
		END { for (i = 1; i <= n; i++) { s = ord[i]; if (c[s]) printf "    %-13s %5d  %s\n", s, c[s], lab[s] } }
	' | say_lines ''
	say "Empty systems are not listed. BIOS folder: $LO_LIB_ROOT/bios"
	bios_missing
}

# Remote listing of one folder as "size<TAB>name" (dirs get size -).
# toolbox ls -l: perms owner group [size] yyyy-mm-dd hh:mm name
remote_sizes() {
	{ dsh "ls -l $1 2>/dev/null" || true; } | ls_l_parse
}

ls_l_parse() {
	tr -d '\r' | awk '
		{
			if (!match($0, / [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9] /)) next
			name = substr($0, RSTART + RLENGTH)
			if ($1 ~ /^d/) size = "-"; else size = $4
			print size "\t" name
		}
	'
}

# library_sync <local dir> [system]
library_sync() {
	local src=${1:-} only=${2:-} d sys pairs=() p
	need_ouya
	[ -d "$src" ] || die "usage: LibreOuya.sh library sync <folder on this PC> [system]"
	lib_need || return 1
	heading "Copy games to $LO_LIB_ROOT"
	if [ -n "$only" ]; then
		sys_get "$only" || die "unknown system '$only' (see ./LibreOuya.sh library systems)"
		pairs+=("$only|$src")
	else
		say "Looking for system folders in $src (nes, snes, psx, genesis, ps1 and so on)."
		for d in "$src"/*/; do
			[ -d "$d" ] || continue
			d=${d%/}
			case $(basename -- "$d") in bios | BIOS | Bios) continue ;; esac
			sys=$(sys_from_name "$(basename -- "$d")")
			if [ -z "$sys" ]; then
				# Word splitting is intended: one option per system id.
				# shellcheck disable=SC2046
				sys=$(choose "Which system is the folder '$(basename -- "$d")'?" "skip this folder" $(sys_ids)) || continue
				[ "$sys" = "skip this folder" ] && continue
			fi
			pairs+=("$sys|$d")
		done
		[ "${#pairs[@]}" -gt 0 ] || die "no system folders in $src. Pass a system name: library sync <dir> psx"
		if [ -d "$src/bios" ] || [ -d "$src/BIOS" ]; then
			say "Found a bios folder too; run ./LibreOuya.sh library bios on it to check and copy it."
		fi
	fi
	for p in "${pairs[@]}"; do
		sync_one "${p%%|*}" "${p#*|}" || true
	done
}

# sync_one <system> <local dir>
sync_one() {
	local sys=$1 src=$2 dst f name sz rsz new=() other=() same=0 total=0 i=0 free
	sys_get "$sys"
	dst=$LO_LIB_ROOT/$sys
	say ""
	say "$S_LABEL: $src -> $dst"
	declare -A have=()
	while IFS=$'\t' read -r rsz name; do
		[ -n "$name" ] && have[$name]=$rsz
	done < <(remote_sizes "$dst")
	for f in "$src"/*; do
		[ -e "$f" ] || continue
		name=$(basename -- "$f")
		case $name in .* | *.txt | *.nfo | desktop.ini | Thumbs.db) continue ;; esac
		if [ -d "$f" ]; then
			if [ -n "${have[$name]+x}" ]; then same=$((same + 1)); else new+=("$f"); fi
			continue
		fi
		sz=$(size_of "$f")
		if [ "${have[$name]:-}" = "$sz" ]; then
			same=$((same + 1))
			continue
		fi
		if ext_ok "$name" "$S_EXTS"; then
			new+=("$f")
			total=$((total + sz))
		else
			other+=("$f")
		fi
	done
	if [ "${#other[@]}" -gt 0 ]; then
		say "  ${#other[@]} file(s) without a $S_LABEL extension ($S_EXTS), for example: $(basename -- "${other[0]}")"
		if ask "  Copy those too (cue sheets' .bin tracks, multi-file games)?"; then
			for f in "${other[@]}"; do
				new+=("$f")
				total=$((total + $(size_of "$f")))
			done
		fi
	fi
	say "  $same already there, ${#new[@]} to copy ($(human_bytes "$total"))"
	[ "${#new[@]}" -gt 0 ] || return 0
	free=$(dev_free "$LO_LIB_ROOT")
	if [ -n "$free" ] && [ "$total" -gt "$free" ]; then
		warn "that is more than the $(human_bytes "$free") free on the drive"
	fi
	ask "  Copy them? (only push games you own)" || return 0
	lib_sh "make $dst" "mkdir -p $dst" || return 1
	for f in "${new[@]}"; do
		i=$((i + 1))
		printf '  [%d/%d] %s\n' "$i" "${#new[@]}" "$(basename -- "$f")"
		if [ -d "$f" ]; then
			lib_put_tree "$f" "$dst" || warn "folder copy failed: $f"
		else
			lib_put "$f" "$dst" || warn "copy failed: $f"
		fi
	done
	ok "  $S_LABEL done"
}

# ---- BIOS --------------------------------------------------------------------

# bios_table : "name md5 system-label need" for every known BIOS file.
bios_table() {
	local id label pl exts cores need bios aliases note b
	while IFS='|' read -r id label pl exts cores need bios aliases note; do
		case $id in '' | '#'*) continue ;; esac
		[ "$bios" = - ] && continue
		# Names can hold spaces ("7800 BIOS (U).rom"), so split on the md5.
		printf '%s\n' "$bios" | awk -v lab="$label" -v need="$need" '
			{ while (match($0, /:[0-9a-f-]+( |$)/)) {
				name = substr($0, 1, RSTART - 1); md5 = substr($0, RSTART + 1, RLENGTH - 1)
				sub(/ $/, "", md5); printf "%s\t%s\t%s\t%s\n", name, md5, lab, need
				$0 = substr($0, RSTART + RLENGTH) } }'
	done <"$LO_SYSTEMS_FILE"
}

# bios_check <local dir> : prints a report, sets BIOS_OK (files worth pushing).
bios_check() {
	local dir=$1 f name md5 want lab need found
	BIOS_OK=()
	for f in "$dir"/*; do
		[ -f "$f" ] || continue
		name=$(basename -- "$f")
		case $name in README.txt | .*) continue ;; esac
		md5=$(md5_of "$f")
		found=$(bios_table | awk -F '\t' -v n="$name" 'tolower($1) == tolower(n)')
		if [ -z "$found" ]; then
			say "  ?  $name: not in LibreOuya's list, copied as-is"
			BIOS_OK+=("$f")
			continue
		fi
		IFS=$'\t' read -r _ want lab need <<<"$(printf '%s\n' "$found" | head -n 1)"
		if [ "$want" = - ] || [ "$want" = "$md5" ]; then
			say "  OK $name ($lab)"
			BIOS_OK+=("$f")
		else
			say "  !! $name ($lab): md5 $md5, expected $want. RetroArch may reject it; a bad dump is the usual cause"
			BIOS_OK+=("$f")
		fi
	done
}

library_bios() {
	local dir=${1:-} f
	need_ouya
	[ -d "$dir" ] || die "usage: LibreOuya.sh library bios <folder of BIOS files on this PC>"
	lib_need || return 1
	heading "BIOS files"
	bios_check "$dir"
	[ "${#BIOS_OK[@]}" -gt 0 ] || { say "No files in $dir."; return 0; }
	ask "Copy ${#BIOS_OK[@]} file(s) to $LO_LIB_ROOT/bios? (dump BIOS files from hardware you own)" || return 0
	lib_sh "make bios folder" "mkdir -p $LO_LIB_ROOT/bios" || return 1
	for f in "${BIOS_OK[@]}"; do
		lib_put "$f" "$LO_LIB_ROOT/bios" || warn "copy failed: $f"
	done
	ok "BIOS files copied."
	bios_missing
}

# Systems that have games on the OUYA but miss a required BIOS.
bios_missing() {
	local listing bios_list sys n
	listing=$(lib_listing)
	bios_list=$(dsh "ls $LO_LIB_ROOT/bios 2>/dev/null" || true)
	while IFS= read -r sys; do
		sys_get "$sys"
		[ "$S_BIOS_NEED" = required ] || continue
		n=$(printf '%s\n' "$listing" | awk -v s="$sys" '/^== / { c = ($2 == s); next } c && NF' | wc -l | tr -d ' ')
		[ "$n" -gt 0 ] || continue
		bios_names "$S_BIOS" >"$LO_RUN/want"
		if ! printf '%s\n' "$bios_list" | grep -qxFf "$LO_RUN/want"; then
			warn "$S_LABEL has $n game(s) but none of its BIOS files ($(tr '\n' ' ' <"$LO_RUN/want")) are in $LO_LIB_ROOT/bios"
		fi
	done < <(sys_ids)
}

# ---- RetroArch config --------------------------------------------------------

ra_detect() {
	local p
	[ -n "$LO_RA_PKG" ] && return 0
	for p in com.retroarch com.retroarch.ra32; do
		if { dsh "pm path $p" || true; } | grep -q '^package:'; then
			LO_RA_PKG=$p
			return 0
		fi
	done
	return 1
}

ra_find_cfg() {
	local c
	LO_RA_CFG=''
	for c in "/sdcard/Android/data/$LO_RA_PKG/files/retroarch.cfg" "$LO_RA_DIR/retroarch.cfg"; do
		if { dsh "ls $c 2>/dev/null" || true; } | grep -q 'retroarch\.cfg$'; then
			LO_RA_CFG=$c
			return 0
		fi
	done
	return 1
}

# Start an app by package name (no activity name needed).
app_launch() {
	act_q adb_dev shell monkey -p "$1" -c android.intent.category.LAUNCHER 1
}

ra_first_run() {
	say "RetroArch writes its settings file the first time it runs."
	if ask "Start RetroArch on the TV now?"; then
		app_launch "$LO_RA_PKG"
	fi
	say "Let it reach its main menu, then quit it (Main Menu > Quit RetroArch)."
	pause "RetroArch has been opened once and closed" || return 1
	ra_find_cfg || true
	if [ -z "$LO_RA_CFG" ] && [ "$LO_DRY" = 1 ]; then
		LO_RA_CFG=/sdcard/Android/data/$LO_RA_PKG/files/retroarch.cfg
	fi
	return 0
}

# cfg_set <file> <key> <value> : set key = "value" in a RetroArch-style config.
cfg_set() {
	local tmp
	tmp=$1.tmp
	awk -v k="$2" -v v="$3" '
		BEGIN { done = 0 }
		{ line = $0; key = line; sub(/[ \t]*=.*/, "", key); sub(/^[ \t]+/, "", key) }
		key == k && !done { print k " = \"" v "\""; done = 1; next }
		key == k { next }
		{ print }
		END { if (!done) print k " = \"" v "\"" }
	' "$1" >"$tmp" && mv -- "$tmp" "$1"
}

cfg_get() {
	awk -v k="$2" '
		{ key = $0; sub(/[ \t]*=.*/, "", key); sub(/^[ \t]+/, "", key) }
		key == k { v = $0; sub(/^[^=]*=[ \t]*/, "", v); gsub(/^"|"$/, "", v); print v; exit }
	' "$1"
}

# ini_set <file> <section> <key> <value> : PPSSPP-style ini.
ini_set() {
	local tmp=$1.tmp
	awk -v s="[$2]" -v k="$3" -v v="$4" '
		function flush() { if (insec && !done) { print k " = " v; done = 1 } }
		/^\[/ { flush(); insec = ($0 == s); print; next }
		insec { key = $0; sub(/[ \t]*=.*/, "", key); if (key == k) { if (!done) print k " = " v; done = 1; next } }
		{ print }
		END { flush(); if (!done) { print s; print k " = " v } }
	' "$1" >"$tmp" && mv -- "$tmp" "$1"
}

ra_cfg_plan() {
	# Prints "key<TAB>value" lines for the library layout.
	printf '%s\t%s\n' \
		rgui_browser_directory "$LO_LIB_ROOT" \
		system_directory "$LO_LIB_ROOT/bios" \
		savefile_directory "$LO_RA_DIR/saves" \
		savestate_directory "$LO_RA_DIR/states" \
		playlist_directory "$LO_RA_DIR/playlists" \
		thumbnails_directory "$LO_RA_DIR/thumbnails" \
		screenshot_directory "$LO_RA_DIR/screenshots" \
		sort_savefiles_enable true \
		sort_savestates_enable true \
		input_autodetect_enable true
}

ra_perf_plan() {
	# Settings that matter on a Tegra 3 with GLES 2.0.
	printf '%s\t%s\n' \
		video_threaded true \
		rewind_enable false \
		run_ahead_enabled false \
		video_shader_enable false \
		menu_show_core_updater true
}

library_configure() {
	local local_cfg k v old changes=0 menu ppsspp_ini
	need_ouya
	lib_need || return 1
	heading "Point the emulators at the library"
	if ra_detect; then
		if ! ra_find_cfg; then
			ra_first_run || return 0
			[ -n "$LO_RA_CFG" ] || {
				err "still no retroarch.cfg in /sdcard/Android/data/$LO_RA_PKG/files or $LO_RA_DIR."
				say "Open RetroArch, go to Main Menu > Configuration File > Save Current Configuration, quit, and run this again."
				return 1
			}
		fi
		say "RetroArch settings: ${LO_RA_CFG:-<written on first run>}"
		local_cfg=$LO_RUN/retroarch.cfg
		if [ "$LO_DRY" != 1 ]; then
			act_q adb_dev shell am force-stop "$LO_RA_PKG"
			adb_dev pull "$LO_RA_CFG" "$local_cfg" >/dev/null 2>&1 || die "could not read $LO_RA_CFG"
		else
			: >"$local_cfg"
		fi
		while IFS=$'\t' read -r k v; do
			old=$(cfg_get "$local_cfg" "$k")
			[ "$old" = "$v" ] && continue
			say "    $k: ${old:-unset} -> $v"
			cfg_set "$local_cfg" "$k" "$v"
			changes=$((changes + 1))
		done < <(ra_cfg_plan)
		if ask "Also apply the OUYA performance settings (threaded video on, rewind, run-ahead and shaders off)?"; then
			while IFS=$'\t' read -r k v; do
				[ "$(cfg_get "$local_cfg" "$k")" = "$v" ] && continue
				say "    $k -> $v"
				cfg_set "$local_cfg" "$k" "$v"
				changes=$((changes + 1))
			done < <(ra_perf_plan)
		fi
		if ask "Is the TV a plasma (or OLED)? Turns on RetroArch's menu screensaver after 2 minutes to avoid burn-in"; then
			for k in "menu_screensaver_timeout 120" "menu_screensaver_animation 0"; do
				[ "$(cfg_get "$local_cfg" "${k%% *}")" = "${k#* }" ] && continue
				say "    ${k%% *} -> ${k#* }"
				cfg_set "$local_cfg" "${k%% *}" "${k#* }"
				changes=$((changes + 1))
			done
		fi
		menu=$(choose "RetroArch menu style?" \
			"keep what it has" \
			"ozone (clean, made for TVs)" \
			"rgui (fastest, retro look)" \
			"xmb (PS3 style, heaviest on this GPU)") || menu=keep
		case $menu in
		keep*) ;;
		*)
			cfg_set "$local_cfg" menu_driver "${menu%% *}"
			changes=$((changes + 1))
			say "    menu_driver -> ${menu%% *}"
			;;
		esac
		if [ "$changes" -eq 0 ]; then
			ok "RetroArch already points at the library."
		elif ask "Write $changes change(s) to retroarch.cfg? (the current file is copied to $LO_DEV_SD/backup first)"; then
			act_q adb_dev shell "mkdir -p $LO_DEV_SD/backup; [ -e $LO_DEV_SD/backup/retroarch.cfg.orig ] || cat $LO_RA_CFG > $LO_DEV_SD/backup/retroarch.cfg.orig; cat $LO_RA_CFG > $LO_DEV_SD/backup/retroarch.cfg.prev"
			dpush "$local_cfg" "$LO_RA_CFG" || return 1
			act_q adb_dev shell "mkdir -p $LO_RA_DIR/saves $LO_RA_DIR/states $LO_RA_DIR/playlists $LO_RA_DIR/thumbnails $LO_RA_DIR/screenshots"
			ok "RetroArch now opens games from $LO_LIB_ROOT and finds BIOS files in $LO_LIB_ROOT/bios."
			say "Undo: copy $LO_DEV_SD/backup/retroarch.cfg.orig over $LO_RA_CFG."
		fi
	else
		say "RetroArch is not installed (./LibreOuya.sh retroarch), skipping it."
	fi
	# PPSSPP keeps its start folder in /sdcard/PSP/SYSTEM/ppsspp.ini.
	if { dsh 'pm path org.ppsspp.ppsspp' || true; } | grep -q '^package:'; then
		ppsspp_ini=$LO_RUN/ppsspp.ini
		if adb_dev pull /sdcard/PSP/SYSTEM/ppsspp.ini "$ppsspp_ini" >/dev/null 2>&1; then
			if ask "Set PPSSPP's start folder to $LO_LIB_ROOT/psp?"; then
				act_q adb_dev shell am force-stop org.ppsspp.ppsspp
				ini_set "$ppsspp_ini" General CurrentDirectory "$LO_LIB_ROOT/psp"
				dpush "$ppsspp_ini" /sdcard/PSP/SYSTEM/ppsspp.ini && ok "PPSSPP opens in $LO_LIB_ROOT/psp."
			fi
		else
			say "PPSSPP has not been opened yet; open it once and run this again to set its folder."
		fi
	fi
	say ""
	say "Standalone emulators that keep their folder inside the app, set them once on the TV:"
	say "  ScummVM: Add Game > $LO_LIB_ROOT/scummvm/<game>"
	say "  DraStic: pick $LO_LIB_ROOT/nds when it asks for the ROM folder"
	say "  Mupen64Plus AE: Library > scan $LO_LIB_ROOT/n64"
}

# ---- playlists ---------------------------------------------------------------

# lpl_build <system> <core path> <core name> : names on stdin, JSON on stdout.
lpl_build() {
	sys_get "$1"
	jq -R -s --arg root "$LO_LIB_ROOT/$1" --arg core "$2" --arg cname "$3" --arg db "$S_PLAYLIST.lpl" --arg exts ",$S_EXTS," '
		split("\n") | map(sub("\r$"; "")) | map(select(length > 0))
		| map(select((split(".") | if length > 1 then ("," + (last | ascii_downcase) + ",") else "/none/" end) as $e | $exts | contains($e)))
		| sort_by(ascii_downcase)
		| {
			version: "1.5",
			default_core_path: $core,
			default_core_name: $cname,
			label_display_mode: 0,
			right_thumbnail_mode: 0,
			left_thumbnail_mode: 0,
			sort_mode: 0,
			items: map({
				path: ($root + "/" + .),
				label: (sub("\\.[^.]*$"; "")),
				core_path: "DETECT",
				core_name: "DETECT",
				crc32: "DETECT",
				db_name: $db
			})
		}'
}

library_playlists() {
	local listing tmp sys core cname n made=0 plist
	need_ouya
	need_cmds jq
	lib_need || return 1
	ra_detect || die "RetroArch is not installed (./LibreOuya.sh retroarch)"
	heading "RetroArch playlists"
	plist=$LO_RA_DIR/playlists
	if ra_find_cfg && [ "$LO_DRY" != 1 ]; then
		adb_dev pull "$LO_RA_CFG" "$LO_RUN/ra.cfg" >/dev/null 2>&1 || true
		if [ -s "$LO_RUN/ra.cfg" ]; then
			case $(cfg_get "$LO_RUN/ra.cfg" playlist_directory) in
			/*) plist=$(cfg_get "$LO_RUN/ra.cfg" playlist_directory) ;;
			*)
				warn "RetroArch still uses its own playlist folder. Run ./LibreOuya.sh library configure first,"
				warn "or the playlists below land in $plist where RetroArch will not look."
				ask "Continue anyway?" || return 0
				;;
			esac
		fi
	fi
	listing=$(lib_listing)
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-lpl.XXXXXX") || die "mktemp failed"
	while IFS= read -r sys; do
		sys_get "$sys"
		core=${S_CORES%%,*}
		cname="$S_LABEL ($core)"
		printf '%s\n' "$listing" | awk -v s="$sys" '/^== / { c = ($2 == s); next } c' |
			lpl_build "$sys" "/data/data/$LO_RA_PKG/cores/${core}_libretro_android.so" "$cname" >"$tmp/$S_PLAYLIST.lpl"
		n=$(jq '.items | length' "$tmp/$S_PLAYLIST.lpl")
		if [ "$n" -eq 0 ]; then
			rm -f -- "$tmp/$S_PLAYLIST.lpl"
			continue
		fi
		say "    $S_PLAYLIST: $n game(s), default core $core"
		made=$((made + 1))
	done < <(sys_ids)
	if [ "$made" -eq 0 ]; then
		say "No games in $LO_LIB_ROOT yet. Copy some with ./LibreOuya.sh library sync <folder>."
		rm -rf -- "$tmp"
		return 0
	fi
	say "Each playlist launches with its system's recommended core (install them with ./LibreOuya.sh cores)."
	if ! ask "Write $made playlist(s) to $plist? (playlists of the same name are replaced)"; then
		rm -rf -- "$tmp"
		return 0
	fi
	act_q adb_dev shell "mkdir -p $(shq "$plist")"
	act_q adb_dev shell am force-stop "$LO_RA_PKG"
	for f in "$tmp"/*.lpl; do
		dpush "$f" "$plist/$(basename -- "$f")" || true
	done
	rm -rf -- "$tmp"
	ok "Playlists written. In RetroArch: Online Updater > Playlist Thumbnails Updater fetches box art."
}

cmd_library() {
	local action=${1:-}
	[ "$#" -gt 0 ] && shift
	case $action in
	setup) library_setup ;;
	prep-usb) library_prep "$@" ;;
	check-usb) library_check_usb "$@" ;;
	status) library_status ;;
	sync) library_sync "$@" ;;
	bios) library_bios "$@" ;;
	configure) library_configure ;;
	playlists) library_playlists ;;
	systems)
		heading "Systems"
		while IFS= read -r s; do
			sys_get "$s"
			say "  $(printf '%-13s' "$s") $S_LABEL: $S_NOTE"
		done < <(sys_ids)
		;;
	*) die "usage: LibreOuya.sh library setup|prep-usb DIR|check-usb DIR|status|sync DIR [SYSTEM]|bios DIR|configure|playlists|systems" ;;
	esac
}

# ---- saves -------------------------------------------------------------------

LO_SAVE_DIRS="$LO_RA_DIR/saves $LO_RA_DIR/states /sdcard/PSP/SAVEDATA /sdcard/PSP/PPSSPP_STATE"

cmd_saves() {
	local d dir pick base list=() f e
	need_ouya
	case ${1:-} in
	backup)
		heading "Back up saves"
		d=$LO_STATE/saves/$LO_SERIAL/$(date '+%Y-%m-%d_%H%M%S')
		ask "Copy RetroArch and PPSSPP saves and states to $d?" || return 0
		mkdir -p -- "$d"
		for dir in $LO_SAVE_DIRS; do
			if { dsh "ls $dir 2>/dev/null" || true; } | grep -q .; then
				act_q adb_dev pull "$dir" "$d/$(printf '%s' "${dir#/sdcard/}" | tr '/' '_')" || warn "could not pull $dir"
			fi
		done
		ok "Saves in $d"
		;;
	restore)
		heading "Restore saves"
		for f in "$LO_STATE"/saves/"$LO_SERIAL"/*/; do
			[ -d "$f" ] && list+=("$(basename -- "$f")")
		done
		[ "${#list[@]}" -gt 0 ] || die "no save backups for $LO_SERIAL in $LO_STATE/saves"
		pick=$(choose "Restore which backup?" "${list[@]}") || return 0
		base=$LO_STATE/saves/$LO_SERIAL/$pick
		ask "Copy $base back to the OUYA? Saves with the same name are overwritten." || return 0
		for dir in $LO_SAVE_DIRS; do
			f=$base/$(printf '%s' "${dir#/sdcard/}" | tr '/' '_')
			[ -d "$f" ] || continue
			act_q adb_dev shell mkdir -p "$dir"
			for e in "$f"/*; do
				[ -e "$e" ] || continue
				act_q adb_dev push "$e" "$dir/$(basename -- "$e")" || warn "could not push $e"
			done
		done
		ok "Saves restored."
		;;
	*) die "usage: LibreOuya.sh saves backup|restore" ;;
	esac
}
