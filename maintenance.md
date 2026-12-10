# Maintenance

A check-up to run every couple of months. Most of what LibreOuya depends on is frozen (the OUYA, its firmware, the su binaries), so the work is mostly confirming the outside world hasn't moved.

## 1. Run the checks

```
bash tests/run.sh
python3 tests/tui_test.py whiptail   # needs pexpect (python3-pexpect)
python3 tests/tui_test.py dialog
python3 tests/tui_test.py list
shellcheck -x LibreOuya.sh LibreOuyaTUI.sh tests/run.sh tests/fakebin/adb tests/fakebin/fastboot
shellcheck -s sh device/lib.sh device/dns.sh device/linux.sh
checkbashisms device/lib.sh device/dns.sh device/linux.sh
```

All of it should be clean. The same runs in GitHub Actions on every push to main.

## 2. Community server address

The server has moved three times (83.169.45.222, 178.254.13.17 in April 2023, 159.195.22.112 in January 2026).

```
getent ahostsv4 ouya.cweiske.de | head -n 1
```

If it no longer prints `159.195.22.112`, update `LO_SERVER_IP_DEFAULT` in `lib/net.sh` and the IP in `README.md`. LibreOuya already warns users at run time when the two differ, so this only matters for people who can't resolve the name.

Also open https://cweiske.de/tagebuch/ouya-oobe-network.htm; its "IP history" at the bottom is where moves get announced.

## 3. Download sources still alive

```
for u in \
  https://ouya.cweiske.de/api/v1/status \
  https://statics.ouya.world/su_community \
  https://statics.ouya.world/su_stock \
  https://archive.org/download/ouya_firmwarepackages/RC-OUYA-1.2.1427-r1_ota.zip \
  https://raw.githubusercontent.com/EldonMcGuinness/OUYA-ReRoot/master/reroot/bin/su/su \
  https://f-droid.org/repo/index-v2.json \
  https://f-droid.org/archive/index-v2.json \
  https://buildbot.libretro.com/stable/ \
  https://dl.google.com/android/repository/platform-tools-latest-linux.zip \
  https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts \
  https://buildbot.libretro.com/nightly/android/latest/armeabi-v7a/snes9x2010_libretro_android.so.zip \
  https://buildbot.libretro.com/assets/frontend/info.zip \
  https://curl.se/ca/cacert.pem \
  https://curl.se/ca/cacert.pem.sha256 \
  https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/armv7/latest-releases.yaml; do
  printf '%s %s\n' "$(curl -s -o /dev/null -I -L -w '%{http_code}' "$u")" "$u"
done
```

Anything that isn't 200: find the new location and update `manifest.tsv`, `lib/fetch.sh`, `lib/dns.sh`, `lib/emu.sh` (`LO_CORE_URL`, `LO_INFO_URL`), `lib/certs.sh` (`LO_CACERT_URL`) or `lib/linux.sh` (`LO_ALPINE_BASE`). If statics.ouya.world goes away for good, the community and stock su become unavailable; the bundled Koush su and on-device backups still cover root and unroot.

## 4. Firmware hashes (first time, then only if archive.org changes)

The firmware hashes in `manifest.tsv` were copied from archive.org's metadata and haven't been checked against a real download yet. Confirm once:

```
curl -s https://archive.org/metadata/ouya_firmwarepackages/files | jq -r '.result[] | select(.name=="RC-OUYA-1.2.1427-r1_ota.zip") | [.size, .md5, .sha1] | @tsv'
```

Compare with the `firmware_1427` line in `manifest.tsv`. After your first real download, also add the sha256 (`sha256sum ~/.cache/libreouya/files/RC-OUYA-1.2.1427-r1_ota.zip`) in the sha256 column.

## 5. F-Droid index format

Bundles and the F-Droid RetroArch build read `index-v2.json`. If F-Droid changes the format, `fdroid_pick` in `lib/fetch.sh` returns nothing and bundles report "no installable build". Check:

```
curl -s https://f-droid.org/repo/index-v2.json | jq '.packages["org.videolan.vlc"].versions | to_entries[0].value | {file, manifest: {versionCode: .manifest.versionCode, usesSdk: .manifest.usesSdk, nativecode: .manifest.nativecode}}'
```

The fields used are `file.name`, `file.sha256`, `file.size`, `manifest.versionCode`, `manifest.versionName`, `manifest.usesSdk.minSdkVersion` and `manifest.nativecode`. Update the jq filter and `tests/fixtures/index-v2.json` together if they move.

## 6. RetroArch

- `curl -s https://buildbot.libretro.com/stable/ | grep -o 'href="[^"]*"' | tail` should still list version folders. If the page layout changes, fix the sed in `latest_retroarch_stable` (`lib/apps.sh`).
- Check whether RetroArch still lists Android 4.1 as its minimum (F-Droid page for `com.retroarch`). When it drops API 16, the F-Droid picker falls back to the archive automatically; the buildbot path will need a version cap.

## 6.5 Cores and the systems table

The buildbot drops or renames cores now and then. Check every core in the table still exists for armeabi-v7a:

```
sed -n '/^[a-z0-9]/p' data/systems.list | cut -d '|' -f 5 | tr ',' '\n' | sort -u | while IFS= read -r c; do
  printf '%s %s\n' "$(curl -s -o /dev/null -I -w '%{http_code}' "https://buildbot.libretro.com/nightly/android/latest/armeabi-v7a/${c}_libretro_android.so.zip")" "$c"
done
```

Anything that isn't 200: swap in a replacement core in `data/systems.list`. LibreOuya already falls back to the next core in the list, so a missing first choice only costs a warning.

Also check the F-Droid pages for RetroArch, PPSSPP and Mupen64Plus AE: when one of them drops Android 4.1, the picker falls back to older builds by itself, but the README's "What runs" notes may need a line.

## 6.55 Controller profile and chdman

- Check the OUYA profile RetroArch ships still maps Select to `106` (L3), Start to `107` (R3) and the menu to `82`: `android/OUYA.cfg` in github.com/libretro/retroarch-joypad-autoconfig. If it changes, update the Controls tables in README.md and New_Ouya_Setup.md and the text in `library_configure` and `top_readme`.
- `input_menu_toggle_gamepad_combo = 7` is "hold Start (2 seconds)". The numbers are listed in the sample `retroarch.cfg` in the RetroArch repo; check them if RetroArch adds or reorders combos.
- `chdman createcd -i X.cue -o X.chd` and `chdman verify -i X.chd` are what `library chd` runs. Run `chdman` with no arguments after a MAME update to make sure both are still there.

## 6.6 Root certificates and Alpine

- `curl -s https://curl.se/ca/cacert.pem.sha256` should print a hash and `cacert.pem`. If the format changes, fix the `cut` in `certs_update` (`lib/certs.sh`).
- `curl -s https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/armv7/latest-releases.yaml | grep -A12 minirootfs` should still show `flavor`, `file` and `sha256` keys. If the layout changes, fix `alpine_pick` (`lib/linux.sh`) and its test.
- If Alpine ever drops armv7, pin `LO_ALPINE_BASE` to the last release branch that had it and note it in `changes.md`.

## 6.65 Performance chart

The README chart is `docs/emulator-performance.svg`, drawn from the ratings in `docs/performance_chart.py`. When hardware results contradict a rating (or a new core changes things), edit `RATINGS` there, run `python3 docs/performance_chart.py`, keep the README table in step, and commit both files.

## 6.7 ROM catalog

`data/roms.list` only holds names, file patterns and where the community keeps the files. Once a year, check the links in the last field still lead somewhere, and add any new OUYA ROM people report working.

## 6.75 Android 7.1 and Moonlight

Every few months:

- Open i12bretro's tutorial (`i12bretro.github.io/tutorials/0075.html`) and compare its file names and steps with the `android7` line in `data/roms.list` and with `android7_install` in `lib/android7.sh`. If the image's TWRP, bootmenu or keylayouts zip is renamed, update the patterns in the catalog line; the tests in `tests/run.sh` use the current names.
- Check the launchers in `LO_A7_LAUNCHERS` (`lib/android7.sh`) are still on F-Droid with an armeabi-v7a build for Android 7.1 or lower. Replace any that disappeared with another open-source launcher that declares a Home activity.
- Check F-Droid's Moonlight page (`com.limelight`). If a new release drops Android 4.1, nothing needs changing: the picker keeps choosing the newest build that fits. If Sunshine stops pairing with that build, say so in the README's streaming section.

The Bluetooth fix relies on two things in AOSP 7.1: init reading `/system/etc/init/*.rc` after `mount_all`, and `IBluetoothManager` transactions 5 (`isEnabled`) and 6 (`enable`). Both are fixed for 7.1, so they only need a look if someone runs the fix on a different Android version.

## 6.8 The setup guide

`New_Ouya_Setup.md` quotes LibreOuya's questions word for word. When a prompt, menu label or step order changes, search the guide for the old wording and update it in the same commit. A quick way to list every question the code asks:

```
grep -hn 'ask "\|choose "\|confirm_word \|pause "\|prompt_value "' lib/*.sh
```

Package names in its step 2 change rarely; check them when a distro renames one (for example a whiptail or android-tools split).

## 7. adb and platform-tools

New platform-tools releases occasionally change how `adb install` or `adb sideload` talk to old devices. LibreOuya installs with `push` + `pm install` to stay clear of that, but after a platform-tools update, run `./LibreOuya.sh -n status` against a real OUYA and one real `install` to confirm.

## 8. whiptail and dialog

Both change slowly, but after a distro upgrade run `tests/tui_test.py` for each. The two behaviours the TUI depends on: whiptail's `--scrolltext` boxes only take Enter when focus starts on a button (hence `--defaultno` on the result and pause boxes), and item text starting with `--` is read as an option (hence the `== Section ==` headers).

## 9. Hardware checklist (whenever there's a real OUYA to test on)

Run these in order on a box you don't mind reflashing, and note the results in `changes.md` when anything changes:

1. `status`: model, device name, firmware, su md5 all read correctly. Record `ro.product.device` and the firmware props in `tests/fakebin/adb` if they differ from the fake.
2. `flash-stock` from an older firmware, then `oobe` on the fresh box.
3. `root`, confirm `status` shows Koush su, then `unroot` and confirm the stock md5 is back.
4. `store on` / `store off`, and `hosts restore`.
5. `retroarch` and each bundle.
6. `netadb on`, reboot, `connect <ip>`.
7. `initd on`, reboot, check `/system/etc/init.d` scripts ran. If `/init.rc` has no `install-recovery.sh` service, document that here.
8. `dns setup`, `dns test`, reboot, `dns status`.
9. `backup` produces `LNX.img` and `SOS.img`.
10. `recovery boot` (writes nothing), then `recovery flash` and `recovery restore`.
11. `lsusb` in Android and in fastboot mode: confirm the vendor IDs in the README's udev rule (`2836` and `0955`).
12. `certs update`, reboot, open a Let's Encrypt site in an app that uses the system store; `certs status` shows ISRG Root X1.
13. `library setup` on a FAT32 USB drive: note whether adb can write to it or LibreOuya falls back to root copies, and the drive's mount point and filesystem name in `mount`. Update `storage_parse_mounts` if it is missed.
14. Format a USB stick the way the README says and confirm the OUYA mounts it; try an NTFS and an exFAT stick too and note in the README whether either mounts.
15. `./LibreOuya.sh shell`, then `ls -R /mnt/usbdrive/ROMs/psx`: the playlist builder relies on toolbox `ls -R` printing a `/path:` line before each folder's names. If it doesn't, fix `ls_r_parse` (`lib/library.sh`).
16. `retroarch`, open it once, `library configure`, `cores`, `library sync`, `library playlists`: games launch from the playlists with the right core. Note where `retroarch.cfg` lives on this firmware and whether `/data/data/com.retroarch` is the app's data folder.
17. `console on`, reboot: RetroArch opens by itself.
18. `linux setup`, `linux enter` (`cat /etc/alpine-release`, `apk add htop`), `linux ssh on` and log in from the PC, reboot with init.d on and log in again, `linux busybox` then `swap on`, `linux remove` and check `/sdcard` is untouched.
19. On a ROM (Lineage 11): `rom --from` with the zips, then `status` shows LineageOS and API 19, and a bundle picks newer builds.
20. Android 7.1: `android7 install` from the extracted image, then `status` shows API 25. `android7 fixes`: note whether root came from su or `adb root`, whether the job ran in the `su` SELinux domain, and whether Bluetooth is on after a reboot (`logcat | grep libreouya_bt` shows init starting it). Check `cmd package set-home-activity` worked or the chooser opened. Then `android7 remove-fixes`. Record the ROM's `ro.build.type`, `ro.product.device` and `getenforce` in `tests/fakebin/adb`'s `a71` mode if they differ.
21. `bundle streaming` on stock firmware installs Moonlight 12.1; pair it with Sunshine and play something at 720p60.

## 10. Release

Bump `LO_VERSION` in `LibreOuya.sh` (minor version, 1.2.0 to 1.3.0), add a `changes.md` entry in the usual format, then follow "Making a release" in the README.
