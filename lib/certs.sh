#!/usr/bin/env bash
# LibreOuya: bring the OUYA's system CA store up to date.
# Android 4.1 does not trust ISRG Root X1 (Let's Encrypt) or other roots
# added since 2012. Since Let's Encrypt dropped its cross-signed chain in 2024,
# apps on the OUYA that use the system store fail on a large part of the web.
# This adds every root from Mozilla's bundle that the OUYA lacks. Nothing that
# is already there is changed or removed.

LO_CACERT_URL=https://curl.se/ca/cacert.pem
LO_CERTS_DIR=/system/etc/security/cacerts
LO_ISRG_X1=96:BC:EC:06:26:49:76:F3:74:60:77:9A:CF:28:C5:A7:CF:E8:A3:C0:AA:E1:1A:8F:FC:EE:05:C0:BD:DF:08:C6

cert_fp() {
	openssl x509 -in "$1" -noout -fingerprint -sha256 2>/dev/null | sed 's/^[^=]*=//'
}

# certs_split <bundle> <out dir> : one PEM file per certificate.
certs_split() {
	awk -v d="$2" '
		/-----BEGIN CERTIFICATE-----/ { n++; f = sprintf("%s/c%04d.pem", d, n) }
		f != "" { print > f }
		/-----END CERTIFICATE-----/ { close(f); f = "" }
	' "$1"
}

# certs_device_fps <dir of device certs> : one fingerprint per line.
certs_device_fps() {
	local f
	for f in "$1"/*; do
		[ -f "$f" ] && cert_fp "$f"
	done
}

# certs_plan <device dir> <split dir> <out dir> : copies each missing cert to
# out dir as <subject_hash_old>.<n>, Android's naming. Prints "name subject".
certs_plan() {
	local dev=$1 split=$2 out=$3 f fp h n have
	have=$(certs_device_fps "$dev")
	for f in "$split"/*.pem; do
		fp=$(cert_fp "$f")
		[ -n "$fp" ] || continue
		printf '%s\n' "$have" | grep -qxF "$fp" && continue
		h=$(openssl x509 -in "$f" -noout -subject_hash_old 2>/dev/null) || continue
		n=0
		while [ -e "$dev/$h.$n" ] || [ -e "$out/$h.$n" ]; do
			n=$((n + 1))
		done
		openssl x509 -in "$f" -outform PEM >"$out/$h.$n" 2>/dev/null || continue
		printf '%s.%s %s\n' "$h" "$n" "$(openssl x509 -in "$f" -noout -subject 2>/dev/null | sed 's/^subject= *//')"
	done
}

certs_pull() {
	show_cmd adb_dev pull "$LO_CERTS_DIR" "$1"
	adb_dev pull "$LO_CERTS_DIR" "$1" >/dev/null 2>&1 || die "could not read $LO_CERTS_DIR"
}

certs_status() {
	local tmp n
	need_ouya
	need_cmds openssl
	heading "CA certificates"
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-ca.XXXXXX") || die "mktemp failed"
	certs_pull "$tmp/dev"
	n=$(find "$tmp/dev" -type f | wc -l | tr -d ' ')
	say "System store: $n certificates"
	if certs_device_fps "$tmp/dev" | grep -qxF "$LO_ISRG_X1"; then
		ok "ISRG Root X1 (Let's Encrypt) is trusted"
	else
		warn "ISRG Root X1 (Let's Encrypt) is missing; sites using it fail in apps that use the system store"
	fi
	if { dsh "ls $LO_DEV_SD/state/cacerts.added 2>/dev/null" || true; } | grep -q added; then
		say "LibreOuya added certificates before; ./LibreOuya.sh certs restore takes them out."
	fi
	rm -rf -- "$tmp"
}

certs_update() {
	local tmp want have plan n
	need_ouya
	need_su
	need_cmds openssl
	heading "Update the CA certificate store"
	say "Adds root certificates from Mozilla's bundle (via curl.se) that this OUYA lacks, so apps"
	say "that use Android's store can reach sites on Let's Encrypt and other newer CAs."
	say "Nothing already on the OUYA is changed. Firefox keeps its own store and does not need this."
	say "Older apps can still fail on sites that require TLS 1.2, since Android 4.1 leaves it off by default."
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-ca.XXXXXX") || die "mktemp failed"
	ask "Download $LO_CACERT_URL and its sha256?" || { rm -rf -- "$tmp"; return 0; }
	act curl -fsSL --retry 2 --connect-timeout 20 -o "$tmp/cacert.pem" -- "$LO_CACERT_URL" || { rm -rf -- "$tmp"; return 1; }
	act curl -fsSL --retry 2 --connect-timeout 20 -o "$tmp/cacert.pem.sha256" -- "$LO_CACERT_URL.sha256" || { rm -rf -- "$tmp"; return 1; }
	[ "$LO_DRY" = 1 ] && { rm -rf -- "$tmp"; return 0; }
	want=$(cut -d ' ' -f 1 <"$tmp/cacert.pem.sha256")
	have=$(sha256_of "$tmp/cacert.pem")
	[ -n "$want" ] && [ "$want" = "$have" ] || { rm -rf -- "$tmp"; die "cacert.pem sha256 $have does not match the published $want"; }
	ok "Bundle verified ($have)"
	certs_pull "$tmp/dev"
	mkdir -p -- "$tmp/split" "$tmp/new"
	certs_split "$tmp/cacert.pem" "$tmp/split"
	plan=$(certs_plan "$tmp/dev" "$tmp/split" "$tmp/new")
	n=$(printf '%s\n' "$plan" | grep -c . || true)
	if [ "$n" -eq 0 ]; then
		ok "The OUYA already trusts every root in Mozilla's bundle."
		rm -rf -- "$tmp"
		return 0
	fi
	say "$n root(s) to add:"
	printf '%s\n' "$plan" | say_lines '    '
	if ! ask "Add them to $LO_CERTS_DIR? (./LibreOuya.sh certs restore takes exactly these back out)"; then
		rm -rf -- "$tmp"
		return 0
	fi
	(cd "$tmp/new" && for f in *; do printf '%s %s\n' "$f" "$(md5_of "$f")"; done) >"$tmp/new/md5list"
	push_device_lib
	dsh "rm -r $LO_DEV_TMP/cacerts 2>/dev/null" >/dev/null || true
	show_cmd adb_dev push "$tmp/new" "$LO_DEV_TMP/cacerts"
	adb_dev push "$tmp/new" "$LO_DEV_TMP/cacerts" >/dev/null 2>&1 || { rm -rf -- "$tmp"; die "push failed"; }
	rm -rf -- "$tmp"
	root_job "add CA certificates" <<EOF || return 1
lo_add_files $LO_DEV_TMP/cacerts $LO_CERTS_DIR cacerts
rm -r $LO_DEV_TMP/cacerts
EOF
	ok "Certificates added. Reboot so every app picks them up."
	reboot_device || true
}

certs_restore() {
	need_ouya
	need_su
	ask "Remove the certificates LibreOuya added to $LO_CERTS_DIR?" || return 0
	root_job "remove added CA certificates" <<EOF
lo_remove_added $LO_CERTS_DIR cacerts
EOF
}

cmd_certs() {
	case ${1:-} in
	status) certs_status ;;
	update) certs_update ;;
	restore) certs_restore ;;
	*) die "usage: LibreOuya.sh certs status|update|restore" ;;
	esac
}
