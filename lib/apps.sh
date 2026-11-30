#!/usr/bin/env bash
# LibreOuya: APK installs, bundles, RetroArch, content pushes.

cmd_install() {
	local p f
	need_ouya
	[ "$#" -gt 0 ] || die "usage: LibreOuya.sh install <file.apk|folder> ..."
	for p in "$@"; do
		if [ -d "$p" ]; then
			for f in "$p"/*.apk; do
				[ -f "$f" ] || continue
				ask "Install $(basename -- "$f")?" && install_apk "$f"
			done
		elif [ -f "$p" ]; then
			ask "Install $(basename -- "$p")?" && install_apk "$p"
		else
			err "not found: $p"
		fi
	done
}

# Bundle files: one entry per line, "fdroid <pkg>[|<pkg>...] <label>".
# Alternatives separated by | are tried in order until one has a build
# for Android 4.1.
cmd_bundle() {
	local name=${1:-} file kind pkgs label pkg done_one
	if [ -z "$name" ]; then
		say "Bundles:"
		for file in "$LO_ROOT"/bundles/*.list; do
			say "  $(basename -- "$file" .list): $(sed -n 's/^# //p' "$file" | head -n 1)"
		done
		return 0
	fi
	file=$LO_ROOT/bundles/$name.list
	[ -f "$file" ] || die "no bundle '$name' (run ./LibreOuya.sh bundle to list them)"
	need_ouya
	need_cmds jq
	heading "Bundle: $name"
	while IFS=' ' read -r kind pkgs label; do
		case $kind in
		'' | '#'*) continue ;;
		fdroid) ;;
		*) warn "unknown bundle line: $kind $pkgs"; continue ;;
		esac
		if ! ask "Install $label?"; then
			continue
		fi
		done_one=0
		for pkg in ${pkgs//|/ }; do
			if fdroid_get "$pkg"; then
				install_apk "$LO_FETCHED" && done_one=1
				break
			fi
		done
		[ "$done_one" = 1 ] || warn "$label: no installable build found"
	done <"$file"
}

latest_retroarch_stable() {
	local v best=''
	while IFS= read -r v; do
		if [ -z "$best" ] || ver_ge "$v" "$best"; then
			best=$v
		fi
	done < <(curl -fsL --connect-timeout 20 https://buildbot.libretro.com/stable/ |
		sed -n 's/.*href="\(\/stable\/\)\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\/".*/\2/p')
	printf '%s\n' "$best"
}

cmd_retroarch() {
	local src ver
	need_ouya
	heading "RetroArch"
	say "Runs well for 8/16-bit systems, arcade and most PS1. N64 is light games only."
	say "GameCube/Wii are not possible on this hardware."
	src=$(choose "Which build?" \
		"F-Droid build (hash checked against F-Droid's index, recommended)" \
		"libretro's 32-bit build, latest stable (no published hash, you check it)") || return 0
	case $src in
	F-Droid*)
		need_cmds jq
		fdroid_get com.retroarch || return 1
		;;
	*)
		ver=$(latest_retroarch_stable)
		[ -n "$ver" ] || die "could not read the stable list from buildbot.libretro.com"
		say "Latest stable on buildbot: $ver"
		ask "Download RetroArch_ra32.apk $ver?" || return 0
		fetch_url "https://buildbot.libretro.com/stable/$ver/android/RetroArch_ra32.apk" \
			"RetroArch_ra32-$ver.apk" - || return 1
		;;
	esac
	install_apk "$LO_FETCHED" || return 1
	LO_RA_PKG=''
	say "Next: ./LibreOuya.sh library configure points it at your games and BIOS folder,"
	say "./LibreOuya.sh cores installs cores, or ./LibreOuya.sh emulation walks through all of it."
}

# Kept for scripts written against 1.1: both now go through the game library.
cmd_push_roms() {
	[ -d "${1:-}" ] && [ -n "${2:-}" ] || die "usage: LibreOuya.sh push-roms <local folder> <system, e.g. psx>"
	library_sync "$1" "$2"
}

cmd_push_bios() {
	library_bios "${1:-}"
}
