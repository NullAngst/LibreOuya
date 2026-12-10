#!/usr/bin/env bash
# LibreOuya: Alpine Linux in a chroot on the OUYA, next to Android.
# Real Linux userland with apk and thousands of packages, SSH from the PC,
# and a static BusyBox for the rest of LibreOuya. Android keeps running.

LO_LINUX_HOME=/data/local/libreouya
LO_LINUX_SH=$LO_LINUX_HOME/linux.sh
LO_LINUX_CONF=$LO_LINUX_HOME/linux.conf
LO_LINUX_ROOT_DEFAULT=$LO_LINUX_HOME/linux/rootfs
LO_ALPINE_BASE=https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/armv7
LO_DEV_BB=$LO_LINUX_HOME/bin/busybox

# alpine_pick : latest-releases.yaml on stdin, prints "file sha256" of the
# mini root filesystem.
alpine_pick() {
	awk '
		function emit() { if (fl == "alpine-minirootfs" && file != "" && sha != "") { print file " " sha; found = 1 } }
		/^-/ { if (!found) emit(); fl = ""; file = ""; sha = ""; next }
		{ k = $1; sub(/:$/, "", k); v = $2; gsub(/"/, "", v) }
		k == "flavor" { fl = v }
		k == "file" { file = v }
		k == "sha256" { sha = v }
		END { if (!found) emit() }
	' | head -n 1
}

# linux_path_ok <path> : 0 for a plain path at least three levels deep.
linux_path_ok() {
	local slashes=${1//[!\/]/}
	safe_value "$1" || return 1
	case $1 in /*) ;; *) return 1 ;; esac
	case $1 in *..* | *//* | */) return 1 ;; esac
	[ "${#slashes}" -ge 3 ]
}

linux_installed() {
	{ dsh "ls $LO_LINUX_SH 2>/dev/null" || true; } | grep -q 'linux\.sh$'
}

# linux_run "command" : run a command inside Alpine as root, output shown.
linux_run() {
	root_job "in Alpine: $1" <<EOF
sh $LO_LINUX_SH run $(shq "$1") 2>&1 | while IFS= read -r l; do lo_say "\$l"; done
EOF
}

linux_conf_write() {
	# linux_conf_write <rootfs> <ssh 0|1> <port>
	local f
	f=$(mktemp "${TMPDIR:-/tmp}/libreouya-lconf.XXXXXX") || die "mktemp failed"
	printf 'R=%s\nSSH=%s\nSSH_PORT=%s\n' "$1" "$2" "$3" >"$f"
	push_device_lib
	dpush "$f" "$LO_DEV_TMP/linux.conf" || { rm -f -- "$f"; return 1; }
	rm -f -- "$f"
	root_job "write $LO_LINUX_CONF" <<EOF
mkdir -p $LO_LINUX_HOME
cat $LO_DEV_TMP/linux.conf > $LO_LINUX_CONF || lo_fail "write failed"
rm $LO_DEV_TMP/linux.conf
EOF
}

linux_conf_get() {
	# linux_conf_get KEY DEFAULT
	local v
	v=$(root_job "read $LO_LINUX_CONF" <<EOF 2>/dev/null | sed -n "s/^    $1=//p" | head -n 1
[ -f $LO_LINUX_CONF ] && while IFS= read -r l; do lo_say "\$l"; done < $LO_LINUX_CONF
EOF
	) || true
	printf '%s\n' "${v:-$2}"
}

linux_setup() {
	local root free yaml pick file sha tmp
	need_ouya
	need_su
	need_cmds tar
	heading "Alpine Linux on the OUYA"
	say "Installs Alpine Linux (armv7) in a folder and runs it in a chroot next to Android: a real"
	say "shell with apk, so you can install servers, tools and languages. Android keeps running."
	say "Why Alpine: it uses musl, which runs on this 3.1 kernel. Debian, Ubuntu and other glibc"
	say "distros need kernel 3.2 or newer and refuse to start."
	if linux_installed; then
		ok "Alpine is already set up. ./LibreOuya.sh linux status, linux enter or linux remove."
		return 0
	fi
	root=$(prompt_value "Folder for Alpine (keep it on /data; FAT32 drives cannot hold Linux files and Android does not mount ext4 drives itself)" "$LO_LINUX_ROOT_DEFAULT") || return 0
	root=${root%/}
	safe_value "$root" || die "keep the path to letters, digits and . _ - /"
	case $root in
	/sdcard* | /mnt/sdcard* | /storage/emulated*) die "$root is FAT/fuse storage without Linux permissions; use /data or an ext4 drive" ;;
	esac
	# A folder of its own, never a drive's top level: linux remove deletes it.
	linux_path_ok "$root" || die "use a folder of its own at least three levels deep, like /mnt/usbdrive/alpine/rootfs"
	free=$({ dsh "df ${root%/*} 2>/dev/null || df /data" || true; } | df_free_bytes)
	say "Free there: $(human_bytes "${free:-0}"). Alpine starts at about 10 MB and grows with what you install."
	ask "Download the latest Alpine mini root filesystem for armv7?" || return 0
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/libreouya-alpine.XXXXXX") || die "mktemp failed"
	act curl -fsSL --retry 2 --connect-timeout 20 -o "$tmp/latest.yaml" -- "$LO_ALPINE_BASE/latest-releases.yaml" || { rm -rf -- "$tmp"; return 1; }
	if [ "$LO_DRY" = 1 ]; then
		say "(dry run: would download the rootfs, unpack it on the OUYA and test it)"
		rm -rf -- "$tmp"
		return 0
	fi
	pick=$(alpine_pick <"$tmp/latest.yaml")
	[ -n "$pick" ] || { rm -rf -- "$tmp"; die "could not find the minirootfs in Alpine's latest-releases.yaml"; }
	file=${pick% *}
	sha=${pick#* }
	say "Latest: $file"
	fetch_url "$LO_ALPINE_BASE/$file" "$file" "$sha" || { rm -rf -- "$tmp"; return 1; }
	# Unpack on the PC only to pull out the loader and BusyBox, which then unpack
	# the real thing on the OUYA (Android 4.1 has no tar).
	mkdir -p -- "$tmp/x" "$tmp/boot"
	tar -xzf "$LO_FETCHED" -C "$tmp/x" 2>/dev/null || { rm -rf -- "$tmp"; die "could not unpack $file on this PC"; }
	cp -L -- "$tmp/x/lib/ld-musl-armhf.so.1" "$tmp/boot/ld-musl-armhf.so.1" || { rm -rf -- "$tmp"; die "no musl loader in $file"; }
	cp -L -- "$tmp/x/lib/ld-musl-armhf.so.1" "$tmp/boot/libc.musl-armv7.so.1"
	cp -L -- "$tmp/x/bin/busybox" "$tmp/boot/busybox" || { rm -rf -- "$tmp"; die "no busybox in $file"; }
	ask "Unpack Alpine to $root on the OUYA?" || { rm -rf -- "$tmp"; return 0; }
	push_device_lib
	dsh "rm -r $LO_DEV_TMP/alpine-boot 2>/dev/null" >/dev/null || true
	dpush "$LO_FETCHED" "$LO_DEV_TMP/alpine.tar.gz" || { rm -rf -- "$tmp"; return 1; }
	dpush "$tmp/boot" "$LO_DEV_TMP/alpine-boot" || { rm -rf -- "$tmp"; return 1; }
	dpush "$LO_ROOT/device/linux.sh" "$LO_DEV_TMP/linux.sh" || { rm -rf -- "$tmp"; return 1; }
	rm -rf -- "$tmp"
	root_job "unpack Alpine to $root" <<EOF || return 1
B=$LO_DEV_TMP/alpine-boot
mkdir -p $root || lo_fail "cannot create $root"
chmod 0755 \$B/ld-musl-armhf.so.1 \$B/busybox
\$B/ld-musl-armhf.so.1 --library-path \$B \$B/busybox tar -xzf $LO_DEV_TMP/alpine.tar.gz -C $root || lo_fail "unpacking failed (space? a kernel that cannot run armv7 hard-float?)"
mkdir -p $LO_LINUX_HOME/bin
cat $LO_DEV_TMP/linux.sh > $LO_LINUX_SH || lo_fail "could not install linux.sh"
chmod 0700 $LO_LINUX_SH
echo "R=$root" > $LO_LINUX_CONF
rm -r \$B
rm $LO_DEV_TMP/alpine.tar.gz $LO_DEV_TMP/linux.sh
lo_say "unpacked to $root"
EOF
	# Android only lets members of group 3003 open sockets. Root always can;
	# these names let other Alpine users join.
	linux_run "grep -q '^aid_inet:' /etc/group || printf 'aid_inet:x:3003:root\naid_net_raw:x:3004:root\n' >> /etc/group; cat /etc/alpine-release" || {
		err "Alpine did not start. Check the log; ./LibreOuya.sh linux remove cleans up."
		return 1
	}
	ok "Alpine runs."
	if ask "Update its package list and packages now (apk update && apk upgrade)?"; then
		linux_run "apk update && apk upgrade" || warn "apk had problems; check the network on the OUYA"
	fi
	if ask "Install a static BusyBox for Android too ($LO_DEV_BB; the swap step uses it)?"; then
		linux_busybox || true
	fi
	say "Enter it: ./LibreOuya.sh linux enter    SSH from this PC: ./LibreOuya.sh linux ssh on"
}

linux_busybox() {
	need_ouya
	need_su
	linux_installed || die "set up Alpine first: ./LibreOuya.sh linux setup"
	linux_run "apk add busybox-static" || return 1
	root_job "copy static BusyBox to $LO_DEV_BB" <<EOF
R=\$(sed -n 's/^R=//p' $LO_LINUX_CONF 2>/dev/null)
[ -n "\$R" ] || R=$LO_LINUX_ROOT_DEFAULT
mkdir -p $LO_LINUX_HOME/bin
cat \$R/bin/busybox.static > $LO_DEV_BB.lotmp || lo_fail "no busybox.static in Alpine"
chmod 0755 $LO_DEV_BB.lotmp
mv $LO_DEV_BB.lotmp $LO_DEV_BB
lo_say "\$($LO_DEV_BB | head -n 1)"
EOF
}

linux_enter() {
	need_ouya
	need_su
	linux_installed || die "set up Alpine first: ./LibreOuya.sh linux setup"
	say "Entering Alpine as root. Type exit to come back."
	case $LO_SU_METHOD in
	dashc) adb_dev_tty shell "su -c 'sh $LO_LINUX_SH enter'" ;;
	aosp) adb_dev_tty shell "su 0 sh $LO_LINUX_SH enter" ;;
	shell) adb_dev_tty shell "sh $LO_LINUX_SH enter" ;;
	*)
		say "This su only takes commands on stdin, so open a shell and start it yourself:"
		say "  ./LibreOuya.sh shell, then: su, then: sh $LO_LINUX_SH enter"
		;;
	esac
}

linux_ssh() {
	local key ip port f
	need_ouya
	need_su
	linux_installed || die "set up Alpine first: ./LibreOuya.sh linux setup"
	case ${1:-} in
	on)
		heading "SSH into Alpine"
		for f in "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_ecdsa.pub" "$HOME/.ssh/id_rsa.pub"; do
			[ -f "$f" ] && { key=$f; break; }
		done
		key=$(prompt_value "Public key to allow (password logins stay off)" "${key:-}") || return 0
		[ -f "$key" ] || die "no key at $key. Make one with: ssh-keygen -t ed25519"
		IFS= read -r f <"$key" || true
		case $f in ssh-* | ecdsa-* | sk-*) ;; *) die "$key does not look like a public key" ;; esac
		port=$(prompt_value "Port" 2222) || return 0
		case $port in '' | *[!0-9]*) die "not a port: $port" ;; esac
		say "Anyone on your LAN can reach this port, but only your key gets in. Never forward it to the internet."
		ask "Install dropbear in Alpine and start it on port $port?" || return 0
		linux_run "apk add dropbear" || return 1
		push_device_lib
		dpush "$key" "$LO_DEV_TMP/key.pub" || return 1
		root_job "allow $(basename -- "$key")" <<EOF || return 1
R=\$(sed -n 's/^R=//p' $LO_LINUX_CONF 2>/dev/null)
[ -n "\$R" ] || R=$LO_LINUX_ROOT_DEFAULT
mkdir -p \$R/root/.ssh
touch \$R/root/.ssh/authorized_keys
k=\$(cat $LO_DEV_TMP/key.pub)
found=0
while IFS= read -r l; do [ "\$l" = "\$k" ] && found=1; done < \$R/root/.ssh/authorized_keys
[ \$found = 1 ] || echo "\$k" >> \$R/root/.ssh/authorized_keys
chmod 0700 \$R/root/.ssh
chmod 0600 \$R/root/.ssh/authorized_keys
rm $LO_DEV_TMP/key.pub
lo_say "key allowed"
EOF
		linux_conf_write "$(linux_conf_get R "$LO_LINUX_ROOT_DEFAULT")" 1 "$port" || return 1
		root_job "start dropbear" <<EOF || return 1
sh $LO_LINUX_SH ssh-start 2>&1 | while IFS= read -r l; do lo_say "\$l"; done
EOF
		if initd_active; then
			if ask "Start Alpine's SSH at every boot (init.d script)?"; then
				f=$(mktemp "${TMPDIR:-/tmp}/libreouya-linit.XXXXXX") || die "mktemp failed"
				printf '#!/system/bin/sh\n# libreouya linux\nsh %s boot >/dev/null 2>&1\n' "$LO_LINUX_SH" >"$f"
				initd_script 92libreouya-linux "$f"
				rm -f -- "$f"
			fi
		else
			say "No init.d hook, so SSH stops at reboot. ./LibreOuya.sh initd on, then run this again."
		fi
		ip=$(dns_device_ip | head -n 1 | cut -d ' ' -f 2)
		ok "From this PC: ssh -p $port root@${ip:-<ouya-ip>}"
		;;
	off)
		ask "Stop SSH in Alpine and keep it off at boot?" || return 0
		root_job "stop dropbear" <<EOF
sh $LO_LINUX_SH ssh-stop 2>&1 | while IFS= read -r l; do lo_say "\$l"; done
EOF
		linux_conf_write "$(linux_conf_get R "$LO_LINUX_ROOT_DEFAULT")" 0 "$(linux_conf_get SSH_PORT 2222)" || true
		if { dsh 'ls /system/etc/init.d/92libreouya-linux 2>/dev/null' || true; } | grep -q 92libreouya; then
			initd_script 92libreouya-linux -remove || true
		fi
		;;
	*) die "usage: LibreOuya.sh linux ssh on|off" ;;
	esac
}

linux_status() {
	need_ouya
	need_su
	linux_installed || { say "Alpine is not set up (./LibreOuya.sh linux setup)."; return 0; }
	root_job "Alpine status" <<EOF
sh $LO_LINUX_SH status 2>&1 | while IFS= read -r l; do lo_say "\$l"; done
EOF
}

linux_remove() {
	local root
	need_ouya
	need_su
	linux_installed || { say "Alpine is not set up."; return 0; }
	root=$(linux_conf_get R "$LO_LINUX_ROOT_DEFAULT")
	linux_path_ok "$root" || die "unexpected rootfs path in $LO_LINUX_CONF: $root"
	case $root in
	/data/local/libreouya/* | /mnt/* | /storage/*) ;;
	*) die "refusing to delete $root: not under /data/local/libreouya or a drive" ;;
	esac
	ask "Stop Alpine, unmount everything and delete $root with everything installed in it?" || return 0
	# Bind mounts first: deleting with /sdcard or /dev still bound would delete
	# those too. The job refuses if anything is still mounted under the rootfs.
	root_job "remove Alpine" <<EOF || return 1
sh $LO_LINUX_SH ssh-stop >/dev/null 2>&1
sh $LO_LINUX_SH umount 2>&1 | while IFS= read -r l; do lo_say "\$l"; done
m=\$(sh $LO_LINUX_SH mounts)
[ -z "\$m" ] || lo_fail "still mounted under $root, not deleting: \$m"
[ -f "$root/etc/alpine-release" ] || lo_fail "no Alpine install at $root, not deleting"
"$root/lib/ld-musl-armhf.so.1" --library-path "$root/lib" "$root/bin/busybox" rm -rf "$root" || lo_fail "delete failed"
rm $LO_LINUX_SH $LO_LINUX_CONF
lo_say "removed $root"
EOF
	if { dsh 'ls /system/etc/init.d/92libreouya-linux 2>/dev/null' || true; } | grep -q 92libreouya; then
		initd_script 92libreouya-linux -remove || true
	fi
	say "The static BusyBox at $LO_DEV_BB stays, since the swap step may use it."
}

cmd_linux() {
	local action=${1:-}
	[ "$#" -gt 0 ] && shift
	case $action in
	setup) linux_setup ;;
	enter) linux_enter ;;
	ssh) linux_ssh "$@" ;;
	busybox) linux_busybox ;;
	status) linux_status ;;
	remove) linux_remove ;;
	run)
		need_ouya
		need_su
		[ "$#" -gt 0 ] || die "usage: LibreOuya.sh linux run 'command'"
		linux_run "$*"
		;;
	*) die "usage: LibreOuya.sh linux setup|enter|run CMD|ssh on|off|busybox|status|remove" ;;
	esac
}
