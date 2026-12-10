# Changes

2026.12.10 - Feature expansion: Android 7.1 and PC game streaming

* New `streaming` bundle: Moonlight from F-Droid, which lands on 12.1 on stock firmware (it runs on Android 4.1), for playing games streamed from a PC running Sunshine
* README streaming section split into video and PC games, with Sunshine pairing steps and settings that suit the OUYA (H.264, 720p60, about 10 Mbps, Ethernet over its 2.4 GHz Wi-Fi); the setup guide's app step mentions it
* `android7 install DIR` (DANGEROUS): guided install of decatf's Android 7.1 AOSP port from i12bretro's extracted image on a USB stick. Checks the stick for the TWRP, bootmenu and keylayouts zips and the TWRP backup, needs boot and recovery backups on the PC, copies the zips to the PC, then walks through CWM (backup, sideload TWRP and the bootmenu), the TWRP restore, and the second flash from the stick or by sideload
* `android7 fixes`: Bluetooth on at every boot through an init service (`/system/etc/init/libreouya_bt.rc`, in the `su` SELinux domain; a one-time switch-on when that domain is missing), the OUYA controller keylayouts from `ouya-keylayouts.zip` when the ROM lacks them, and a TV launcher (TV Launcher, Couchy or KISS from F-Droid, or your own APK such as Projectivy) set as Home. `android7 remove-fixes` takes them back out
* Root through `adb root` on debuggable custom ROMs: when adb already runs as root, root jobs and `linux enter` use the shell directly
* ROM catalog: a `guided` install method for ROMs with their own command; `roms` and `rom --from` know it
* CWM start and sideload steps shared between `rom` and `android7 install`
* Version 1.3.0
* Tests: an `a71` mode in the fake adb (API 25, adb as root), the zip order and backup lookup on a fake stick, the init service text, the boot script under mksh, the fixes run without a terminal, setting the Home app

Reasons for changes: 7.1 is the newest Android the OUYA's Tegra 3 can run, and it opens up apps that need 5.0 to 7.1, but its install was a Windows script and its known problems (Bluetooth off at boot, a phone launcher) had no fix. Streaming covers the games that will never run on the OUYA itself, and Moonlight still has a build for stock firmware.

2026.11.30 - Controls and CHD conversion

* `library configure` explains the OUYA controller's controls (RetroArch's built-in profile: Start is R3, Select is L3, the OUYA button opens the menu) and offers "hold Start for 2 seconds" as a menu shortcut for other controllers, which get none on Android; L3 + R3 is avoided since that is Select + Start on the OUYA pad
* A prepared drive's top README.txt lists those controls; README and New_Ouya_Setup.md have a Controls table
* `library chd DIR` (on the PC): converts PlayStation, Sega CD and PC Engine CD .cue/.bin games to .chd with MAME's chdman, verifies each with `chdman verify` before touching the originals, optionally deletes the .cue and every .bin it lists, points .m3u files at the new .chd files, and skips games with missing tracks
* `check-usb` offers the conversion when chdman is installed and says how to get it when not
* Playlists list a .chd and hide the .cue it was made from when both are kept
* Tests: a fake chdman covers conversion, a failed verify, deletion, .m3u updates and the playlist rule

Reasons for changes: the OUYA controller has no Start or Select, which is the first thing anyone hits in a SNES or PS1 game, and RetroArch's labels for them are swapped. CHD turns a .cue with ten .bin tracks into one smaller file and removes the most common reason a CD game will not start.

2026.11.30 - Documentation

* New `New_Ouya_Setup.md`: a step-by-step guide from a new or freshly reset OUYA to playing games from a USB drive, with every command, what it does, the questions LibreOuya asks and what to answer, how to find device names, mount points, serials and IP addresses, and troubleshooting
* Package lines for Debian/Ubuntu, Fedora, Arch, openSUSE and Gentoo, and a udev rule for systems without systemd-logind or elogind
* README links to the guide

Reasons for changes: the README explains what LibreOuya does; people setting up their first OUYA also need the exact order, every command, and what each question means.

2026.11.29 - Feature expansion: games, certificates, Alpine Linux, ROM catalog

* New game library: `library setup` picks internal storage or a USB drive and makes a folder per system plus `bios`; the choice is saved on the OUYA so every step finds it; copies go through root when adb cannot write to the drive
* `library sync` copies games from the PC, only what is new or changed, matches folder names loosely (Genesis, md, megadrive) and asks about unknown folders and odd extensions
* `library bios` checks BIOS files against the libretro md5s, copies them and warns about systems missing a required BIOS
* `library configure` points RetroArch (rom browser, BIOS, saves, states, playlists, thumbnails) and PPSSPP at the library, with an optional Tegra 3 performance preset and menu style choice; the settings file is backed up first
* `library playlists` builds RetroArch playlists named after libretro's databases, each with its system's recommended core as the default
* `library systems` and `data/systems.list`: 26 systems with folders, extensions, cores, BIOS md5s and aliases in one editable table
* `cores` installs RetroArch cores for armeabi-v7a from libretro's buildbot into the app's core folder through root, with fallbacks per system and the core info files; cached for 30 days, no pinned versions
* `emulators` installs PPSSPP and Mupen64Plus AE from F-Droid (new `emulators` bundle) and takes your own ScummVM or DraStic APKs
* `emulation`: guided path through library, RetroArch, configure, cores, emulators, games, BIOS, playlists and console mode
* `saves backup|restore` for RetroArch and PPSSPP saves and states
* `console on|off`: RetroArch opens at every boot through init.d
* `certs status|update|restore`: adds the root certificates Android 4.1 lacks (ISRG Root X1 and the rest of Mozilla's bundle) to the system store, verified, add-only, with exact undo
* Optional Alpine Linux: `linux setup` unpacks the latest armv7 minirootfs using Alpine's own musl loader and BusyBox, so stock Android needs nothing extra; `linux enter`, `linux run`, `linux ssh on|off` (dropbear, key-only, optional start at boot), `linux busybox`, `linux status`, `linux remove` that refuses to delete while anything is mounted inside
* `swap` now finds the static BusyBox from `linux busybox` when Android has none
* ROM catalog in `data/roms.list` and `roms`; `rom --from DIR` picks a ROM's zips and their order, and `rom` stops after a recovery zip so CWM can restart into the new recovery, which Lineage 11's bootmenu needs
* LibreOuya now knows when the OUYA runs a custom ROM: `status` shows it, `firmware`, `oobe` and `store` say they do not apply, `root` leaves the ROM's su alone unless you insist, and F-Droid picks use the ROM's Android version instead of API 16
* New `tools` bundle: Terminal Emulator and primitive ftpd
* README: expected emulator performance chart (`docs/emulator-performance.svg`, drawn by `docs/performance_chart.py`) with a per-system table of emulators and notes
* README: using a USB drive for games, with recommended drive type, size, power and format, Linux formatting steps, CHD/CSO tips and filling the drive on the PC
* `library prep-usb DIR` (on the PC, no OUYA needed): makes a `ROMs` folder in a USB drive's root with a folder per supported system plus `bios`, each with a README.txt naming its file types, emulator and BIOS files; safe to rerun
* `library check-usb DIR` (on the PC): counts games per system, flags files RetroArch will not list or that sit outside a system folder, checks BIOS md5s, warns about missing required BIOS
* Games kept in folders work everywhere: playlists look inside folders at any depth, list each .cue/.chd/.pbp and so on once, never the .bin tracks, skip an .iso/.img next to a .cue, and label entries by file name
* Multi-disc games ("(Disc N)" in the names, in one folder, subfolders or separate folders) get an .m3u in the folder their discs share; playlists show the .m3u and hide its discs; `check-usb` offers to write them on a drive, `library sync` writes them over the cable
* BIOS files are identified by md5 and copied (`library bios`) or renamed (`check-usb`) to the names the emulators look for, so `SCPH-1001.bin` becomes `scph1001.bin`; unknown PS1-style names are lowercased with the hyphen dropped; added scph5500.bin and scph5502.bin to the PlayStation list
* `check-usb` counts games the way the playlists will list them, checks every .cue for missing tracks, and flags files FAT32 cannot hold
* `library sync` counts folder sizes, and copies whole game folders as before
* `library setup` on the OUYA spots a prepared drive, lists it first and uses its folders as they are; the default library folder name is now `ROMs`
* `library configure` offers RetroArch's menu screensaver for plasma and OLED TVs
* BIOS checks no longer use `find -maxdepth`, which is not POSIX
* README and the Alpine prompt now say to keep Alpine on /data, since stock Android does not mount ext4 USB drives on its own
* Removed the stale `libreouya` script, a 1.0.0 copy of `LibreOuya.sh`
* `push-roms` and `push-bios` now go through the library
* Dry run shows every adb command the new steps would run
* Tests: systems and ROM tables, folder aliases, mount, df and ls parsers, config and ini editing, playlist output, Alpine release parsing, ROM file matching, certificate planning with generated certs, custom ROM detection through the fake adb, the new device library functions under mksh; the menu walk-through reads positions from `lib/menu.sh`

Reasons for changes: the goal is one tool that makes an OUYA worth owning in 2026. That means games set up properly from the PC instead of by hand on the TV, a working web stack again, Linux for anything Android cannot do, and custom ROMs without guessing which zip goes first.

2026.11.18 - UX overhaul

* `libreouya` is now `LibreOuya.sh`, which shows a numbered list of every option, grouped by section, when run with no arguments
* New `LibreOuyaTUI.sh`: the same options in a whiptail or dialog menu; `LIBREOUYA_TUI=dialog` picks dialog when both are installed
* One shared menu table (`lib/menu.sh`) feeds both front ends, so they always offer the same steps; entries now include every subcommand, the reboot targets, all DNS controls, device selection and a dry run switch
* In the TUI every question, chooser, value prompt and typed RISKY/DANGEROUS word is a dialog box that also shows what the step printed since the last question, and each finished step opens its full output in a scrollable box
* Questions still default to No in both front ends; the TUI starts on the No button and the result box starts on "Back to menu"
* Steps run in a subshell so a failed step returns to the menu instead of exiting
* Tests: every menu entry must map to a real command, both front ends fail closed without a terminal, and a pexpect walk-through drives the TUI under whiptail and dialog in CI

Reasons for changes: running everything from one interactive list or TUI is easier than remembering subcommands, and keeping both front ends on one table stops them drifting apart.

2026.11.18 - Initial release

* Entry script with a menu, a guided `setup` path and subcommands
* Every step asks first; RISKY and DANGEROUS steps need a typed word; `-n` dry run prints every command and device job without running them
* OUYA detection by model, refusal on other devices unless `-a`, `-s` required when more than one device is attached
* adb plumbing for Android 4.1: sentinel exit codes, CRLF stripping, su method detection (stdin, `-c`, AOSP form), device jobs pushed as files
* Device-side library for mksh/toolbox: atomic `/system` writes, md5 verification before and after, `.orig` and `.prev` backups on `/sdcard/libreouya`, restore that also removes files that did not exist before
* Firmware check and update to 1.2.1427 through recovery sideload, with sideload-state polling and hash checks on the 131 MB download
* Setup wizard fix: hosts entry for the `devs.ouya.tv` connectivity check, or the home screen skip
* Root and unroot with bundled Koush su and Superuser 1.0.3.0, or ConnectYA's community su
* APK installs with readable errors, F-Droid bundles (essentials, media, games) picked for API 16 and 32-bit ARM from F-Droid's index with its sha256, RetroArch from F-Droid or libretro's latest stable 32-bit build
* ROM and BIOS pushes to `/sdcard/RetroArch`
* Tweaks: permanent network adb, init.d through the `install-recovery.sh` hook, USB swap when BusyBox is present
* Optional community store toggle: ouya.cweiske.de, louyapi or a custom stouyapi URL, with the server address looked up at run time
* Optional DNS blocker on the OUYA's built-in dnsmasq, blocklists built on the PC from a list of URLs with an allowlist
* Backups of device info and the boot and recovery partitions to the PC, log snapshots, live logcat with temporary `DEBUG=1`
* RISKY: boot, flash and restore a custom recovery (CWM 6.0.3.2 bundled), sideload ROM zips through CWM
* DANGEROUS: `fastboot boot` a postmarketOS image; U-Boot notes only
* Tests with a fake adb and fastboot, device library tests under mksh, GitHub Actions lint and test workflow

Reasons for changes: ConnectYA, the only maintained-looking OUYA tool, is Windows-first, ignores adb results, keeps going after hash mismatches and has a hosts writer its own comments call broken. The community server also moved to a new IP in January 2026, which stale guides still point at.
