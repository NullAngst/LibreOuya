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
