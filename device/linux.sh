#!/system/bin/sh
# LibreOuya Alpine Linux chroot helper, runs ON the OUYA as root.
# Alpine uses musl, which runs on the OUYA's 3.1.10 kernel (glibc distros need
# 3.2 or newer and refuse to start). The rootfs's own BusyBox is started
# through musl's loader, so stock Android needs no extra binaries for this.
#
# Usage: sh /data/local/libreouya/linux.sh \
#          mount|umount|enter|run CMD|ssh-start|ssh-stop|boot|status|mounts

D=/data/local/libreouya
R=$D/linux/rootfs
SSH=0
SSH_PORT=2222
# linux.conf is written by ./LibreOuya.sh linux setup and linux ssh.
# shellcheck source=/dev/null
[ -f "$D/linux.conf" ] && . "$D/linux.conf"
CPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

bb() {
	"$R/lib/ld-musl-armhf.so.1" --library-path "$R/lib:$R/usr/lib" "$R/bin/busybox" "$@"
}

is_mounted() {
	bb grep -q " $1 " /proc/mounts
}

# Every mount point under the rootfs, deepest first.
under_root() {
	# $2 is awk's, not the shell's.
	# shellcheck disable=SC2016
	bb awk -v r="$R" 'index($2, r "/") == 1 { print $2 }' /proc/mounts | bb sort -r
}

do_mount() {
	[ -f "$R/bin/busybox" ] || { echo "no Alpine rootfs at $R"; return 1; }
	is_mounted "$R/proc" || bb mount -t proc proc "$R/proc" || return 1
	is_mounted "$R/sys" || bb mount -t sysfs sysfs "$R/sys" || return 1
	is_mounted "$R/dev" || bb mount -o bind /dev "$R/dev" || return 1
	if [ -d /dev/pts ]; then
		is_mounted "$R/dev/pts" || bb mount -o bind /dev/pts "$R/dev/pts"
	fi
	sd=$(bb readlink -f /sdcard 2>/dev/null)
	if [ -n "$sd" ] && [ -d "$sd" ]; then
		bb mkdir -p "$R/mnt/sdcard"
		is_mounted "$R/mnt/sdcard" || bb mount -o bind "$sd" "$R/mnt/sdcard"
	fi
	# Android keeps DNS servers in properties, not resolv.conf.
	d1=$(getprop net.dns1)
	d2=$(getprop net.dns2)
	{
		[ -n "$d1" ] && echo "nameserver $d1"
		[ -n "$d2" ] && echo "nameserver $d2"
		[ -z "$d1$d2" ] && echo "nameserver 9.9.9.9"
	} >"$R/etc/resolv.conf"
	return 0
}

do_umount() {
	for m in $(under_root); do
		bb umount "$m" 2>/dev/null || bb umount -l "$m"
	done
	if [ -n "$(under_root)" ]; then
		echo "still mounted under $R:"
		under_root
		return 1
	fi
	echo "nothing mounted under $R"
}

in_root() {
	bb chroot "$R" /usr/bin/env -i HOME=/root TERM="${TERM:-linux}" PATH="$CPATH" "$@"
}

ssh_running() {
	[ -f "$R/run/dropbear.pid" ] && [ -d "/proc/$(cat "$R/run/dropbear.pid")" ]
}

ssh_start() {
	do_mount || return 1
	if ssh_running; then
		echo "dropbear already running on port $SSH_PORT"
		return 0
	fi
	[ -x "$R/usr/sbin/dropbear" ] || { echo "dropbear is not installed in Alpine"; return 1; }
	bb mkdir -p "$R/etc/dropbear" "$R/run"
	# -R makes host keys on first start, -s turns password logins off.
	in_root /usr/sbin/dropbear -R -s -p "$SSH_PORT" -P /run/dropbear.pid || return 1
	echo "dropbear listening on port $SSH_PORT"
}

ssh_stop() {
	if ssh_running; then
		kill "$(cat "$R/run/dropbear.pid")"
		rm "$R/run/dropbear.pid"
		echo "dropbear stopped"
	else
		echo "dropbear not running"
	fi
}

case "$1" in
mount) do_mount && echo "mounted" ;;
umount) do_umount ;;
mounts) under_root ;;
enter)
	do_mount || exit 1
	echo "Alpine $(cat "$R/etc/alpine-release" 2>/dev/null). Type exit to leave."
	in_root /bin/sh -l
	;;
run)
	shift
	do_mount || exit 1
	in_root /bin/sh -lc "$*"
	;;
ssh-start) ssh_start ;;
ssh-stop) ssh_stop ;;
boot)
	# From the init.d hook: wait for the network, then start what is on.
	i=0
	while [ "$(getprop sys.boot_completed)" != 1 ] && [ $i -lt 90 ]; do
		sleep 2
		i=$((i + 1))
	done
	do_mount
	[ "$SSH" = 1 ] && ssh_start
	;;
status)
	echo "rootfs: $R"
	echo "Alpine: $(cat "$R/etc/alpine-release" 2>/dev/null || echo missing)"
	echo "mounted: $(under_root | bb wc -l) mount(s) under the rootfs"
	if ssh_running; then echo "ssh: running on port $SSH_PORT"; else echo "ssh: off"; fi
	echo "space: $(bb du -sh "$R" 2>/dev/null | bb cut -f 1) used"
	;;
*)
	echo "usage: $0 mount|umount|mounts|enter|run CMD|ssh-start|ssh-stop|boot|status"
	exit 1
	;;
esac
