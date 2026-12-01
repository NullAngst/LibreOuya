#!/usr/bin/env bash
# LibreOuya game file helpers: understand games the way people keep them.
# Shared by library check-usb (a drive on this PC), library sync and library
# bios (over adb) and the playlist builder.
#
# - BIOS files are identified by md5 and get the names the emulators look for,
#   whatever they were called (SCPH-1001.bin -> scph1001.bin).
# - Games can sit in their own folders, any depth, as .cue with many .bin
#   tracks, .chd, .pbp and so on.
# - Multi-disc games get an .m3u, so RetroArch lists them once and can swap
#   discs.

skip_name() {
	case $1 in
	.* | README.txt | readme.txt | *.nfo | Thumbs.db | desktop.ini | *.sfv | *.md5) return 0 ;;
	esac
	return 1
}

# bios_identify <file> : "dest<TAB>verdict<TAB>label" where verdict is
#   ok       known BIOS under the right name
#   renamed  known BIOS (by md5) under another name; dest is the right name
#   bad      a known name with the wrong md5, kept as-is
#   unknown  not in the list; PlayStation-style names are lowercased and the
#            hyphen dropped (SCPH-7003.bin -> scph7003.bin), since PCSX
#            ReARMed falls back to any scph* file
bios_identify() {
	local f=$1 name md5 hit dest label
	name=$(basename -- "$f")
	md5=$(md5_of "$f")
	hit=$(bios_table | awk -F '\t' -v m="$md5" '$2 == m { print; exit }')
	if [ -n "$hit" ]; then
		IFS=$'\t' read -r dest _ label _ <<<"$hit"
		if [ "$dest" = "$name" ]; then
			printf '%s\tok\t%s\n' "$dest" "$label"
		else
			printf '%s\trenamed\t%s\n' "$dest" "$label"
		fi
		return 0
	fi
	hit=$(bios_table | awk -F '\t' -v n="$name" 'tolower($1) == tolower(n) && $2 != "-" { print; exit }')
	if [ -n "$hit" ]; then
		IFS=$'\t' read -r _ _ label _ <<<"$hit"
		printf '%s\tbad\t%s\n' "$name" "$label"
		return 0
	fi
	hit=$(bios_table | awk -F '\t' -v n="$name" 'tolower($1) == tolower(n) { print; exit }')
	if [ -n "$hit" ]; then
		IFS=$'\t' read -r dest _ label _ <<<"$hit"
		printf '%s\tok\t%s\n' "$dest" "$label"
		return 0
	fi
	dest=$name
	case $(printf '%s' "$name" | tr '[:upper:]' '[:lower:]') in
	scph*.bin | dtlh*.bin) dest=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]' | tr -d '-') ;;
	esac
	printf '%s\tunknown\t-\n' "$dest"
}

# bios_report [verb] : BIOS file paths on stdin. Prints what each one is and
# sets BIOS_PLAN to "file|dest" pairs, one dest name each. verb is what
# happens to a file under another name ("copied as" or "renamed to").
bios_report() {
	local f dest verdict label seen=' ' verb=${1:-copied as}
	BIOS_PLAN=()
	while IFS= read -r f; do
		[ -f "$f" ] || continue
		skip_name "$(basename -- "$f")" && continue
		IFS=$'\t' read -r dest verdict label <<<"$(bios_identify "$f")"
		case $seen in *" $dest "*)
			say "  =  $(basename -- "$f"): same as an earlier file, skipped"
			continue
			;;
		esac
		seen="$seen$dest "
		case $verdict in
		ok) say "  OK $dest ($label)" ;;
		renamed) say "  OK $(basename -- "$f") is $dest ($label), $verb $dest" ;;
		bad) say "  !! $dest ($label): md5 does not match a known good dump; RetroArch may reject it" ;;
		*)
			if [ "$dest" = "$(basename -- "$f")" ]; then
				say "  ?  $dest: not in LibreOuya's list, copied as-is"
			else
				say "  ?  $(basename -- "$f"): not in LibreOuya's list, $verb $dest"
			fi
			;;
		esac
		BIOS_PLAN+=("$f|$dest")
	done
}

# ---- multi-disc games ----------------------------------------------------------

# m3u_plan <entry>... : for game entries (files or folders) as they sit in one
# system folder, prints "m3u path<TAB>line" pairs for every multi-disc game
# that has no .m3u yet. Paths are relative to the system folder. Discs are
# matched on "(Disc N)" / "(CD N)" in file names, across folders too.
m3u_plan() {
	local e base f
	for e in "$@"; do
		base=$(basename -- "$e")
		if [ -d "$e" ]; then
			# A game that already has an .m3u is left alone.
			[ -n "$(find "$e" -type f -name '*.[mM]3[uU]' | head -n 1)" ] && continue
			find "$e" -type f | while IFS= read -r f; do
				printf '%s/%s\n' "$base" "${f#"$e"/}"
			done
		else
			printf '%s\n' "$base"
		fi
	done | awk '
		function prio(x) { return x == "chd" ? 1 : x == "cue" ? 2 : x == "pbp" ? 3 : x == "ccd" ? 4 : x == "iso" ? 5 : x == "img" ? 6 : 0 }
		{
			rel = $0; n = split(rel, parts, "/"); file = parts[n]
			dot = 0; for (i = length(file); i > 0; i--) if (substr(file, i, 1) == ".") { dot = i; break }
			if (!dot) next
			ext = tolower(substr(file, dot + 1))
			if (ext == "m3u") { have[tolower(rel)] = 1; next }
			p = prio(ext); if (!p) next
			stem = substr(file, 1, dot - 1); low = tolower(stem)
			if (!match(low, /[ _]*\((disc|cd) ?[0-9]+( of [0-9]+)?\)/)) next
			tag = substr(low, RSTART, RLENGTH); gsub(/[^0-9 ]/, " ", tag); split(tag, nums, " ")
			for (k in nums) if (nums[k] != "") { disc = nums[k] + 0; break }
			key = substr(stem, 1, RSTART - 1) substr(stem, RSTART + RLENGTH)
			gsub(/^[ _-]+|[ _-]+$/, "", key); gsub(/  +/, " ", key)
			id = tolower(key) SUBSEP disc
			if (!(id in best) || p < bestp[id]) { best[id] = rel; bestp[id] = p }
			names[tolower(key)] = key; discs[tolower(key), disc] = 1
		}
		END {
			for (id in best) { split(id, kd, SUBSEP); count[kd[1]]++ }
			for (k in count) {
				if (count[k] < 2) continue
				# Discs in order, and the folder they all share.
				m = 0
				for (d = 1; d <= 20; d++) if ((k, d) in discs) list[++m] = best[k SUBSEP d]
				common = ""
				n = split(list[1], a, "/")
				for (i = 1; i < n; i++) {
					seg = a[i]; okk = 1
					for (j = 2; j <= m; j++) { split(list[j], b, "/"); if (b[i] != seg) okk = 0 }
					if (!okk) break
					common = common seg "/"
				}
				if (!(tolower(common names[k] ".m3u") in have))
					for (j = 1; j <= m; j++) print common names[k] ".m3u\t" substr(list[j], length(common) + 1)
				delete list
			}
		}
	' | sort
}

# m3u_write <plan file> <dir> : writes each planned .m3u under dir (a system
# folder on this PC), skipping any that already exist. Prints the paths made.
m3u_write() {
	local plan=$1 dir=$2 m line last=''
	while IFS=$'\t' read -r m line; do
		[ -n "$m" ] || continue
		if [ "$m" != "$last" ]; then
			last=$m
			[ -e "$dir/$m" ] && { last="skip:$m"; continue; }
			mkdir -p -- "$(dirname -- "$dir/$m")"
			: >"$dir/$m"
			printf '%s\n' "$m"
		fi
		[ "$last" = "skip:$m" ] && continue
		printf '%s\n' "$line" >>"$dir/$m"
	done <"$plan"
}

# ---- FAT32 checks ------------------------------------------------------------

# fat_problems <path>... : files FAT32 cannot hold (4 GB or bigger, or names
# with characters FAT forbids). Prints one line per problem.
fat_problems() {
	local p
	for p in "$@"; do
		find "$p" -type f -size +4294967295c -exec printf 'over 4 GB: %s\n' {} \;
		find "$p" -name '*[:*?"<>|\\]*' -exec printf 'name FAT32 cannot store: %s\n' {} \;
	done
}

# local_listing <ROMs folder> : the same "== id" plus relative paths that
# lib_listing gives for the OUYA, for a drive mounted on this PC.
local_listing() {
	local root=${1%/} sys
	while IFS= read -r sys; do
		printf '== %s\n' "$sys"
		[ -d "$root/$sys" ] || continue
		find "$root/$sys" | awk -v b="$root/$sys" 'index($0, b "/") == 1 { print substr($0, length(b) + 2) }'
	done < <(sys_ids)
}

# local_m3u_refs <ROMs folder> <listing> : what lib_m3u_refs gives, from files.
local_m3u_refs() {
	local root=${1%/} sys rel d l
	printf '%s\n' "$2" | awk '/^== / { s = $2; next } tolower($0) ~ /\.m3u$/ { print s "\t" $0 }' |
		while IFS=$'\t' read -r sys rel; do
			d=$(dirname -- "$rel")
			tr -d '\r' <"$root/$sys/$rel" | while IFS= read -r l; do
				case $l in '' | '#'*) continue ;; esac
				l=${l#./}
				if [ "$d" = . ]; then printf '%s\t%s\n' "$sys" "$l"; else printf '%s\t%s/%s\n' "$sys" "$d" "$l"; fi
			done
		done
}

# ---- CD games as CHD -------------------------------------------------------------
# CHD packs a disc's .cue and every .bin track into one compressed file. MAME's
# chdman does the work; LibreOuya only finds the games, checks each result
# and tidies up after it.

LO_CHD_SYSTEMS="psx segacd pcenginecd"

# cue_tracks <cue> : the track file names a .cue lists, one per line.
cue_tracks() {
	tr -d '\r' <"$1" | awk '
		toupper($1) == "FILE" {
			l = $0; sub(/^[ \t]*[Ff][Ii][Ll][Ee][ \t]+/, "", l)
			if (substr(l, 1, 1) == "\"") { l = substr(l, 2); sub(/".*$/, "", l) } else sub(/[ \t].*$/, "", l)
			print l
		}'
}

# chd_candidates <dir> : every .cue under dir with all its tracks present and
# no .chd of the same name next to it yet.
chd_candidates() {
	local cue d t ok
	find "$1" -type f -name '*.[cC][uU][eE]' | sort | while IFS= read -r cue; do
		[ -e "${cue%.*}.chd" ] && continue
		d=$(dirname -- "$cue")
		ok=1
		while IFS= read -r t; do
			[ -e "$d/$t" ] || ok=0
		done < <(cue_tracks "$cue")
		[ "$ok" = 1 ] && printf '%s\n' "$cue"
	done
}

# chd_dirs <dir> : where to look. A drive or ROMs folder means its CD systems'
# folders; any other folder is searched as it is.
chd_dirs() {
	local root s
	root=$(usb_root "$1")
	if [ -d "$root" ]; then
		for s in $LO_CHD_SYSTEMS; do
			[ -d "$root/$s" ] && printf '%s\n' "$root/$s"
		done
	else
		printf '%s\n' "${1%/}"
	fi
}

# m3u_use_chd <dir> : point .m3u lines at a disc's .chd once it exists.
m3u_use_chd() {
	local m d l changed
	find "$1" -type f -name '*.[mM]3[uU]' | while IFS= read -r m; do
		d=$(dirname -- "$m")
		changed=0
		while IFS= read -r l || [ -n "$l" ]; do
			l=${l%$'\r'}
			case $l in
			*.[cC][uU][eE])
				if [ -e "$d/${l%.*}.chd" ]; then
					l=${l%.*}.chd
					changed=1
				fi
				;;
			esac
			printf '%s\n' "$l"
		done <"$m" >"$m.lotmp"
		if [ "$changed" = 1 ]; then
			mv -- "$m.lotmp" "$m"
			say "  updated $(basename -- "$m") to use the .chd files"
		else
			rm -f -- "$m.lotmp"
		fi
	done
}

library_chd() {
	local dir=${1:-} d cues=() cue n=0 i=0 ok_n=0 fail=0 del=0 kb=0 stem t
	[ -d "$dir" ] || die "usage: LibreOuya.sh library chd <the USB drive's folder, a ROMs folder, or a folder of .cue/.bin games>"
	if ! command -v chdman >/dev/null 2>&1; then
		err "chdman is not installed. It comes with MAME's tools: the mame-tools package on Debian, Ubuntu, Fedora and Arch, or whichever your distro calls it."
		return 1
	fi
	heading "Convert .cue/.bin games to .chd"
	say "CHD packs a disc's .cue and all its .bin tracks into one compressed file, usually a good deal"
	say "smaller, with nothing left to get renamed or lost. PCSX ReARMed (PlayStation), Genesis Plus GX"
	say "(Sega CD) and Beetle PCE Fast (PC Engine CD) read it directly."
	while IFS= read -r d; do
		while IFS= read -r cue; do
			[ -n "$cue" ] && cues+=("$cue")
		done < <(chd_candidates "$d")
	done < <(chd_dirs "$dir")
	n=${#cues[@]}
	if [ "$n" -eq 0 ]; then
		say "Nothing to convert: no .cue games without a .chd (games with missing tracks are skipped; check-usb lists those)."
		return 0
	fi
	for cue in "${cues[@]}"; do
		say "    ${cue#"${dir%/}"/}"
		d=$(dirname -- "$cue")
		kb=$((kb + $(cue_tracks "$cue" | while IFS= read -r t; do du -sk -- "$d/$t" | cut -f 1; done | awk '{ s += $1 } END { print s + 0 }')))
	done
	say "$n game(s), $(human_bytes $((kb * 1024))) of .cue/.bin. Each one takes a while; chdman uses every CPU core."
	ask "Convert them? (the .cue/.bin files stay unless you say otherwise next)" || return 0
	if ask "Delete each game's .cue and .bin files once its .chd is made and verified? (no keeps both; playlists then use the .chd)"; then
		del=1
	fi
	for cue in "${cues[@]}"; do
		i=$((i + 1))
		stem=${cue%.*}
		say "  [$i/$n] $(basename -- "$stem")"
		if ! act chdman createcd -i "$cue" -o "$stem.chd"; then
			warn "chdman failed on $(basename -- "$cue"); its files are untouched"
			rm -f -- "$stem.chd"
			fail=$((fail + 1))
			continue
		fi
		[ "$LO_DRY" = 1 ] && continue
		if ! chdman verify -i "$stem.chd" >/dev/null 2>&1; then
			warn "$(basename -- "$stem").chd did not verify, removed it; the .cue/.bin files are untouched"
			rm -f -- "$stem.chd"
			fail=$((fail + 1))
			continue
		fi
		ok_n=$((ok_n + 1))
		if [ "$del" = 1 ]; then
			d=$(dirname -- "$cue")
			while IFS= read -r t; do
				rm -f -- "$d/$t"
			done < <(cue_tracks "$cue")
			rm -f -- "$cue"
		fi
	done
	[ "$LO_DRY" = 1 ] && return 0
	while IFS= read -r d; do
		m3u_use_chd "$d"
	done < <(chd_dirs "$dir")
	sync
	ok "Converted $ok_n of $n game(s)$([ "$fail" -gt 0 ] && printf ', %s failed (see above)' "$fail")."
	say "After the drive is back in the OUYA: ./LibreOuya.sh library playlists"
}
