# LibreOuya

LibreOuya is a set of bash scripts that turn an OUYA into an open box from your Linux PC over adb: rooted, set up as a retro console with a proper game library, able to run custom Android ROMs, and running real Linux (Alpine) next to Android if you want it.

Two ways to run it, same options in both:

- `./LibreOuya.sh` prints a numbered list of every option in the terminal. Type a number, answer the questions.
- `./LibreOuyaTUI.sh` shows the same list as a whiptail (or dialog) menu, with every question in a dialog box.

Every step asks before it does anything. Steps that can brick the box sit behind a typed `RISKY` or `DANGEROUS`. Nothing runs on its own.

New to this, or setting up an OUYA for the first time? [New_Ouya_Setup.md](New_Ouya_Setup.md) walks through every step from a sealed box to playing games, with every command explained.

## What it does

| Tier | What | Default |
| --- | --- | --- |
| Core | Status, firmware check and update to 1.2.1427, getting a fresh box past the setup wizard, root and unroot, APK installs, F-Droid app bundles (Moonlight for PC game streaming among them), root certificate update, network adb, init.d, USB swap, backups, logs | Each step asks |
| Games | Game library on internal storage or USB, incremental copies from the PC, BIOS checks, RetroArch with cores installed from the PC, RetroArch and PPSSPP pointed at the library, playlists, standalone emulators, save backups, console mode | Each step asks |
| Optional | Community store (ouya.cweiske.de, louyapi on the box, or your own stouyapi), LAN DNS blocker on the OUYA's built-in dnsmasq, Alpine Linux in a chroot with SSH | Off |
| RISKY | Boot, flash and restore a custom recovery (CWM 6.0.3.2 bundled), a catalog of known OUYA ROMs, sideload ROM zips through CWM in the right order | Typed `RISKY` |
| DANGEROUS | Guided Android 7.1 install, with fixes afterwards for Bluetooth, keylayouts and the launcher; `fastboot boot` a postmarketOS image (nothing written); notes on replacing the bootloader | Typed `DANGEROUS` |

What it does not do: unlock purchased games, download ROMs, games or BIOS files for you, or run GameCube. The Tegra 3 is too slow and its GPU too old for GameCube emulation.

## Prerequisites

- An OUYA, powered on, plugged into a TV.
- A micro USB cable that carries data. Plenty of cables only charge, and adb will just see nothing.
- A USB keyboard for the OUYA, only for firmware installs and recovery menus.
- Ethernet on the OUYA if you can. Its Wi-Fi works, but people have far fewer problems wired.
- A USB stick or drive for games, if your collection is bigger than about 4 GB. FAT32 is fine.
- A PC with bash 4.4 or newer, `adb`, `fastboot`, `curl`, `jq` and `unzip`. `openssl` for the certificate update and `tar` for Alpine Linux; most systems already have both.
- For the TUI: `whiptail` or `dialog`. Kubuntu and most Debian-based systems have whiptail already.

I'm on Kubuntu, so in my case that's:

```
sudo apt install adb fastboot curl jq unzip whiptail
```

It depends on your system: `android-tools` on Arch and Fedora, `android-tools` from Homebrew on macOS (plus `brew install bash`, since macOS ships bash 3.2), or whichever your package manager calls it. No adb package at all? `./LibreOuya.sh get-platform-tools` downloads Google's into the cache.

## Install

1. Get the files: `git clone` the repo, or download and unpack the release tarball.
2. `cd LibreOuya`
3. `chmod +x LibreOuya.sh LibreOuyaTUI.sh`, since uploads through GitHub's web UI drop the exec bit. (Or run them as `bash LibreOuya.sh`.)
4. `./LibreOuya.sh doctor` to check the PC side.

### Linux USB permissions

If `adb devices` says `no permissions`, add a udev rule so your user can talk to the OUYA:

```
sudo tee /etc/udev/rules.d/51-ouya.rules >/dev/null <<'EOF'
SUBSYSTEM=="usb", ATTR{idVendor}=="2836", MODE="0660", TAG+="uaccess"
SUBSYSTEM=="usb", ATTR{idVendor}=="0955", MODE="0660", TAG+="uaccess"
EOF
sudo udevadm control --reload-rules
```

`2836` is the OUYA's vendor ID in Android, `0955` is NVIDIA's, which the Tegra uses in fastboot. Check yours with `lsusb` with the OUYA plugged in, since I couldn't confirm both on real hardware.

## The two front ends

### `./LibreOuya.sh`: the list

Run it with no arguments and you get every option, numbered and grouped (Start here, Firmware, Setup wizard, Root, Games and emulators, Apps, Tweaks, Backup and logs, the optional sections, RISKY, DANGEROUS). Type a number and Enter. Questions are `[y/N]`, so Enter alone means no. After each step it waits for Enter and shows the list again. `q` quits.

### `./LibreOuyaTUI.sh`: the TUI

Same list, same steps, drawn with whiptail (or dialog if that's what you have; `LIBREOUYA_TUI=dialog ./LibreOuyaTUI.sh` picks it when both are installed).

- Arrow keys move, Enter picks. The list starts on the step you last ran.
- Every question opens a box that also shows what the step printed since the last question, so "Write this hosts file?" shows you the file. Questions start on No; press Left (or Tab) to reach Yes. Same safe default as the list.
- RISKY and DANGEROUS steps open a box where you type the word.
- When a step finishes, its full output opens in a scrollable box. Enter goes back to the menu.
- Long running output (downloads, sideload progress) prints to the terminal behind the boxes while it runs.

Both take the same options: `-n` for a dry run, `-s SERIAL` for a device. Dry run and the device can also be switched from the list itself.

## First run on a fresh OUYA

1. Plug in the cable and power the OUYA on. adb is enabled on an OUYA out of the box. If not, it's under Manage > System > Development.
2. Start `./LibreOuyaTUI.sh` or `./LibreOuya.sh` and pick "Show OUYA status" to see what you've got: system, firmware, su, store config, hosts entries.
3. "Guided setup" walks through the rest one question at a time. Or pick the steps yourself, in this order:
4. "Check firmware" checks for 1.2.1427 and offers the update if it's older, since anything below 1.0.138 ignores the store config file entirely.
5. "Get past the setup wizard network check" gets a freshly reset box past the network screen. Do this BEFORE pairing a controller on a fresh flash; people who pair first report setup going sideways.
6. "Root" swaps in a Superuser-compatible su so apps can ask for root, and installs the Superuser app.
7. "Root certificates: add the missing ones", so apps can reach sites on Let's Encrypt again.
8. "Boot-time scripts (init.d): on", which console mode, the DNS blocker and Alpine's SSH use to start at boot.
9. "Guided emulation setup" for the games side: library, RetroArch, cores, emulators, your games, playlists.
10. "Install an app bundle" for the essentials (file manager, launcher, browser), media (VLC), games and tools.
11. "Back up device info, boot and recovery images" saves them to your PC. Worth doing before anything RISKY.

Everything in the menus is also a command, for scripts or quick jobs: `./LibreOuya.sh status`, `./LibreOuya.sh library sync ~/roms` and so on. Commands still ask their questions. `./LibreOuyaTUI.sh root` runs one command with TUI boxes.

Add `-n` for a dry run: it prints every command and every device job, and changes nothing. The only thing it still writes is a small su probe file in `/data/local/tmp/libreouya`.

Logs of every run, including every command and every answer you gave, land in `~/.local/state/libreouya/runs/`.

## Commands

`./LibreOuya.sh -h` has the full list. With no command you get the menu.

| Command | Does |
| --- | --- |
| `status` | What's on the OUYA right now, including whether it runs stock firmware or a ROM |
| `setup` | Guided path, one question per step |
| `firmware`, `flash-stock` | Check the version, install 1.2.1427 through recovery sideload |
| `oobe` | Past the setup wizard's `devs.ouya.tv` check |
| `root`, `unroot` | Superuser su and app, or the original su back |
| `install APK\|DIR` | Install APKs, with plain errors like "needs a newer Android than this OUYA runs" |
| `bundle [NAME]` | F-Droid sets; no name lists them |
| `certs status\|update\|restore` | Root certificates Android 4.1 lacks |
| `emulation` | Guided games setup, start to finish |
| `library prep-usb DIR`, `library check-usb DIR`, `library chd DIR` | On the PC: make a USB drive's `ROMs` folders, check what's been copied onto it, convert CD games to `.chd` |
| `library setup\|status\|sync DIR [SYSTEM]\|bios DIR\|configure\|playlists\|systems` | The game library on the OUYA |
| `retroarch`, `cores [SYSTEM...]`, `emulators` | RetroArch, its cores, standalone emulators |
| `saves backup\|restore`, `console on\|off` | Saves to and from the PC, RetroArch at boot |
| `push-roms DIR SYSTEM`, `push-bios DIR` | Short forms of `library sync` and `library bios` |
| `netadb on\|off`, `initd on\|off`, `swap on\|off` | Tweaks |
| `hosts show\|restore` | View or roll back `/system/etc/hosts` |
| `backup`, `logs`, `logcat`, `shell`, `reboot` | Housekeeping |
| `store on\|off` | Optional community store |
| `dns ...` | Optional DNS blocker |
| `linux setup\|enter\|run CMD\|ssh on\|off\|busybox\|status\|remove` | Optional Alpine Linux |
| `android7 fixes [--launcher APK] [--keylayouts ZIP]`, `android7 remove-fixes` | After the Android 7.1 ROM: Bluetooth at boot, keylayouts, a TV launcher |
| `recovery boot\|flash\|restore`, `roms`, `rom ZIP...`, `rom --from DIR` | RISKY |
| `android7 install DIR`, `pmos-boot IMG`, `uboot` | DANGEROUS |

Options: `-s SERIAL` picks a device when more than one is attached, `-n` is a dry run, `-a` allows a device that doesn't identify as an OUYA, `-t` is TUI mode (what `LibreOuyaTUI.sh` does).

## How it works on the box

Android 4.1's adb doesn't pass exit codes back and sends Windows line endings, so every remote command gets a marker that LibreOuya reads instead. Anything that changes `/system` is pushed as a small script that sources `device/lib.sh` and runs as root. That library:

- checks the md5 of the staged file before it touches anything,
- saves the original to `/sdcard/libreouya/backup/<name>.orig` (once) and the version before each change to `<name>.prev`,
- writes to a temp name, sets owner and mode, renames it into place, remounts read-only,
- checks the md5 again afterwards.

Undo commands use those backups. If a file didn't exist before LibreOuya, undoing removes it. Sets of new files, like added certificates, are recorded by name so undo takes exactly those back out.

LibreOuya also checks what the OUYA runs before stock-only steps. On CyanogenMod, LineageOS or another ROM, `firmware`, `oobe` and `store` say they don't apply, `root` leaves the ROM's own su alone unless you insist, and app installs pick F-Droid builds for the ROM's Android version instead of 4.1's.

## Root

The OUYA ships with an su that works from adb but that apps can't use. `root` replaces `/system/xbin/su` with Koush's Superuser su (bundled, from OUYA-ReRoot) or ConnectYA's community su, optionally links `/system/bin/su`, and installs the Superuser 1.0.3.0 app. `unroot` puts back the exact su that was there before, or the stock one if no backup exists.

If su doesn't work from adb at all, nothing can replace it; reflash with `flash-stock`.

On CyanogenMod and LineageOS, root is built in: Settings > Developer options > Root access, set to "Apps and ADB".

## Getting past the setup wizard

The OUYA's setup app opens a connection to `devs.ouya.tv` port 80 and won't finish without it. That name has been dead since 2019. `oobe` either adds one hosts line pointing it at the community server (permanent, uses su, which works on a stock box), or jumps to the home screen (nothing written, comes back after a reboot). Neither turns on the store.

## Root certificates

Android 4.1 trusts the root certificates of 2012. Let's Encrypt's own root, ISRG Root X1, isn't among them, and since Let's Encrypt stopped serving its old cross-signed chain in 2024, apps on a stock OUYA that use Android's certificate store fail on a big part of the web.

`certs update` downloads Mozilla's root bundle from curl.se, checks it against the published sha256, compares it with what's on the OUYA, and adds only the roots the OUYA lacks to `/system/etc/security/cacerts`, named the way Android expects. Nothing already there is changed. `certs status` tells you whether ISRG Root X1 is trusted, and `certs restore` removes exactly the files LibreOuya added.

What it can't fix: Android 4.1 leaves TLS 1.2 off by default, so some older apps still fail on servers that demand it. Firefox carries its own certificate store and TLS code and doesn't need any of this; the essentials bundle's browser is the one to use.

## Games and emulators

`./LibreOuya.sh emulation` walks through all of this in order. The pieces:

### The game library

`library setup` lists internal storage and any USB drive the OUYA has mounted, with free space, and makes one folder per system plus a `bios` folder under the one you pick, for example `/mnt/usbdrive/ROMs/snes`. The choice is saved on the OUYA in `/sdcard/libreouya/library.conf`, so every other step knows where the games are. The OUYA has about 5 GB free inside, so for anything past the 8 and 16-bit systems, use a USB drive (see "Using a USB drive for games" below for what to buy and how to format it).

If adb can't write to the drive (some firmwares mount USB for the system user only), LibreOuya notices and copies through root instead. Slower, same result.

`library systems` lists the systems, their cores and what to expect. The list lives in `data/systems.list`: one line per system with its folder name, playlist name, file types, cores, BIOS files and folder aliases. Add a system by adding a line.

### Using a USB drive for games

The OUYA has about 5 GB free inside, which is plenty for the 8 and 16-bit systems and not much else. A USB drive holds the rest, and LibreOuya treats it the same as internal storage once `library setup` points at it. Saves and states stay on internal storage either way, so pulling the drive never takes your progress with it.

What to buy:

| | Recommendation | Why |
| --- | --- | --- |
| Type | A name-brand USB flash drive, or a small USB SSD | No spin-up, low power, quick random reads when RetroArch scans and loads |
| Speed | Any USB 2.0 or 3.x drive | The OUYA's port is USB 2.0, so it tops out around 30 to 35 MB/s; a USB 3 drive works, just at 2.0 speed |
| Size | 32 to 64 GB for everything up to PlayStation; 128 GB or more for big PS1, PSP or arcade sets | 8 and 16-bit sets fit in a few GB; a PS1 game is up to 700 MB (less as CHD); a PSP game is up to 1.8 GB (less as CSO) |
| Power | Bus-powered flash drive or SSD; a 2.5" hard drive only through a powered USB hub | A spinning drive can pull more at spin-up than the port gives |
| Format | FAT32, one partition, MBR partition table | The filesystem stock Android 4.1 mounts reliably. Stock 4.1 does not mount exFAT, and I couldn't confirm NTFS on the OUYA |

Skip no-name drives from marketplaces: fake-capacity drives are common, and they corrupt files silently once you go past their real size. On Linux, `f3write` and `f3read` (package `f3`) check a drive's real capacity before you trust it.

FAT32 caps single files at 4 GB. Almost nothing on this list goes past that. Convert CD games to CHD (`chdman` from MAME) and PSP games to CSO to save space; PCSX ReARMed, Genesis Plus GX, Beetle PCE Fast and PPSSPP all read those directly.

Setting it up, the way I'd do it: prep and fill the drive on the PC, then hand it to the OUYA. No games go over the network or the cable, and nothing has to be online except the OUYA fetching its apps.

1. Find the drive on your PC. I'm on Kubuntu, so in my case that's `lsblk -o NAME,SIZE,MODEL,TRAN`, and the drive shows up as `sdb` or similar with `TRAN` = `usb`. It depends on your system; `sudo fdisk -l` works too.
2. Format it. THIS ERASES THE WHOLE DRIVE, SO TRIPLE-CHECK THE DEVICE NAME. Replace `sdX` with yours:

   ```
   sudo umount /dev/sdX?*
   sudo parted /dev/sdX --script mklabel msdos mkpart primary fat32 1MiB 100%
   sudo mkfs.vfat -F 32 -n OUYAGAMES /dev/sdX1
   ```

   `mkfs.vfat` comes from `dosfstools`, or whichever package your distro calls it. It formats drives over 32 GB as FAT32 just fine; that limit is only in Windows' format dialog.
3. Unplug and replug it so your desktop mounts it (Kubuntu puts it at `/media/<you>/OUYAGAMES`), then prep it:

   ```
   ./LibreOuya.sh library prep-usb /media/<you>/OUYAGAMES
   ```

   That makes a `ROMs` folder in the drive's root with a folder for every system LibreOuya supports (`nes`, `snes`, `gb`, `gbc`, `gba`, `n64`, `nds`, `megadrive`, `mastersystem`, `gamegear`, `segacd`, `sega32x`, `pcengine`, `pcenginecd`, `psx`, `psp`, `arcade`, `mame2003`, `neogeo`, `atari2600`, `atari7800`, `lynx`, `ngp`, `wonderswan`, `dos`, `scummvm`) plus `bios`. Each folder gets a `README.txt` saying which file types go there, which emulator runs them and which BIOS files that system wants. No OUYA needed for this step. Running it again later adds any missing folders and leaves your games alone.
4. Copy your games into their folders with any file manager, and BIOS files into `ROMs/bios`. Keep games the way you already have them: a folder per game is fine, so are discs a folder deeper, a `.cue` with a pile of `.bin` tracks, `.chd` and the rest. BIOS files can keep whatever names they came with; the next step sorts that out.
5. Check the drive before it leaves the PC:

   ```
   ./LibreOuya.sh library check-usb /media/<you>/OUYAGAMES
   ```

   It reports, per system, how many games RetroArch's playlists will show, and flags anything that won't work:

   - files RetroArch won't list (wrong extension, or sitting loose in `ROMs` instead of a system folder)
   - `.cue` sheets that name a track file that isn't next to them, usually from renamed `.bin` files
   - files FAT32 can't hold (4 GB or bigger, or names with `: * ? " < > | \`)
   - multi-disc games without an `.m3u`
   - BIOS files: each one is identified by its md5, so a dump called `SCPH-1001.bin` is recognised as `scph1001.bin`, the name the emulator looks for; a known name with the wrong md5 is flagged as a bad dump
   - systems that have games but are missing a BIOS they need

   At the end it offers to fix what it can on the drive: write the missing `.m3u` files and rename BIOS files to the names the emulators look for. Say no and it changes nothing.
6. Eject the drive properly (your file manager's eject, or `sync` then `umount`), and plug it into the OUYA's USB port. If you also need the keyboard plugged in, use a hub (a powered one for hard drives).
7. `./LibreOuya.sh emulation` and say yes to the steps. Step 1 finds the prepared drive and offers it first; steps 6 and 7 (copying games and BIOS over the cable) can be skipped, since they're already on the drive. Or run the pieces yourself: `library setup`, `library configure`, `cores`, `library playlists`.

Adding games later: plug the drive back into the PC, copy them into their folders, run `library check-usb`, plug it back into the OUYA, and run `./LibreOuya.sh library playlists` so they show up in RetroArch's playlists. `library sync ~/roms` over the cable also works for a handful of games.

Quit RetroArch before you unplug the drive, and plug it back into the same port before starting RetroArch, or its playlists point at games that aren't there.

### Games in folders, multi-file and multi-disc games

Put games in a system's folder however you keep them. All of these work:

```
ROMs/psx/Crash Bandicoot (USA).chd
ROMs/psx/Army Men - Sarge's Heroes (USA)/Army Men - Sarge's Heroes (USA).cue + .bin
ROMs/psx/Fifth Element, The (USA)/Fifth Element, The (USA).cue + (Track 01).bin to (Track 10).bin
ROMs/psx/RE2/Resident Evil 2 (USA) (Disc 1)/... and RE2/Resident Evil 2 (USA) (Disc 2)/...
ROMs/psx/Final Fantasy VII (USA) (Disc 1)/... (Disc 2)/... (Disc 3)/...
```

When LibreOuya builds playlists, it looks inside folders at any depth. Each `.cue` (or `.chd`, `.pbp`, `.iso` and so on) is one entry, and the `.bin` tracks under a `.cue` never show up on their own. An `.iso` or `.img` sitting next to a `.cue` is taken as that cue's data track. Labels come from the file name, so "Resident Evil 2 (USA)" shows up, not "RE2".

Multi-disc games are matched on "(Disc 1)", "(Disc 2)" and so on in the file names, whether the discs share a folder, sit in subfolders of one game folder, or are separate top-level folders. Each set gets an `.m3u` listing its discs in order, placed in the folder the discs share. That way the game shows up once in RetroArch, and Disc Control in the quick menu swaps discs when the game asks. A game that already has an `.m3u` is left alone. `check-usb` writes them for a drive filled on the PC, and `library sync` writes them when it copies over the cable.

### CD games as CHD

`library chd <drive>` converts `.cue`/`.bin` games for PlayStation, Sega CD and PC Engine CD to `.chd`. That's one compressed file per disc, usually a good deal smaller, with no track files to get renamed or lost. It runs on your PC and uses MAME's `chdman` to do the work (`mame-tools` on Debian, Ubuntu, Fedora and Arch, or whichever your distro calls it).

- Each new `.chd` is verified with `chdman verify` before anything else happens. One that fails is removed, and its `.cue`/`.bin` files are left alone.
- It asks whether to delete the `.cue` and `.bin` files after a successful conversion. If you keep them, playlists list only the `.chd`.
- `.m3u` files for multi-disc games are updated to point at the new `.chd` files.
- Games whose `.cue` names a missing track are skipped; `check-usb` lists those.

`check-usb` offers the same conversion at the end when `chdman` is installed. It takes a while: each disc is a few minutes of CPU time.

### Copying games over the cable

`library sync ~/roms` copies from a folder with one subfolder per system. Folder names are matched loosely, so `Genesis`, `megadrive` and `md` all land in `megadrive`, and `PS1` lands in `psx`. Folders it doesn't recognise get a chooser. One system's games without subfolders: `library sync ~/roms/snes snes`.

Only new and changed files are copied (compared by name and size), so running it again after adding a few games is quick. Files with an extension the system doesn't use get one question per system; say yes for the `.bin` tracks next to `.cue` sheets. Folders (multi-file games, DOS games, ScummVM games) are copied whole the first time and left alone after.

Only copy games you own.

### BIOS files

`library bios ~/bios` checks each file against the md5s from the libretro docs and tells you, per file, whether it's a known good dump, a known dump under another name (copied under the right one: `SCPH-1001.bin` becomes `scph1001.bin`), a known name with the wrong md5 (usually a bad dump; RetroArch may refuse it), or not in the list. PlayStation BIOS files that aren't in the list still get lowercased with the hyphen dropped (`SCPH-7003.bin` becomes `scph7003.bin`), since PCSX ReARMed falls back to any file named `scph*`. Then it copies them to the library's `bios` folder and warns about systems that have games but are missing a BIOS they need (Sega CD, PC Engine CD, Lynx, Neo Geo).

Dump BIOS files from hardware you own.

### RetroArch

`retroarch` installs the F-Droid build (hash checked against F-Droid's index; still supports Android 4.1 as of 1.22) or libretro's latest stable 32-bit build (no published hash, so it shows you one and asks).

`library configure` then rewrites RetroArch's settings so it opens games from the library and finds BIOS files in its `bios` folder, keeps saves and states on internal storage in `/sdcard/RetroArch` (so pulling the USB drive doesn't eat your saves), and turns on controller autodetection. It offers the settings that matter on a Tegra 3 (threaded video on; rewind, run-ahead and shaders off) and a menu style: ozone looks best on a TV, rgui is the fastest. RetroArch has to have run once so its settings file exists; the step offers to start it on the TV for you. The settings file is copied to `/sdcard/libreouya/backup/retroarch.cfg.orig` first.

It also asks whether the TV is a plasma (or OLED). Say yes and it turns on RetroArch's menu screensaver after 2 minutes of no input, a black screen, so a menu left up doesn't burn into the panel. It only runs while the menu is up, so if you step away mid-game, open RetroArch's quick menu and let it kick in.

PPSSPP gets its start folder set to the library's `psp` folder the same way, once it has been opened once.

### Cores

`cores` downloads the recommended core for each system from libretro's buildbot (armeabi-v7a builds) and installs them into `/data/data/com.retroarch/cores`, the only folder Android lets RetroArch load them from. That folder belongs to the app, which is why this needs root. Without root, RetroArch's own Online Updater does the same thing from the TV. `cores psx snes` installs just those. If a system's first-choice core is missing from the buildbot, the next one in `data/systems.list` is tried. The buildbot publishes no hashes, so LibreOuya shows each core's sha256 and asks once. It also offers the core info files, which give cores their proper names in RetroArch's menus.

Downloaded cores are cached for 30 days, then fetched again, so they stay current without pinning anything.

### Playlists

`library playlists` builds a RetroArch playlist for every system that has games on the OUYA, looking inside game folders as described above, named after libretro's database so the Playlist Thumbnails Updater in RetroArch finds box art. Each playlist starts its games with that system's recommended core, so picking a game with the controller is all it takes. Run it again after copying more games.

### Standalone emulators

`emulators` installs the F-Droid ones from `bundles/emulators.list`: PPSSPP (the picker lands on 1.19.x, the last release for Android 4.x, since 1.20 needs Android 5) and Mupen64Plus AE. Then it offers to install APKs you bring yourself:

- ScummVM: the armeabi-v7a Android APK from scummvm.org still supports Android 4.1, but their site doesn't allow automated downloads.
- DraStic for DS: free since 2024, but off the Play Store and the developer's site is gone. Only use an APK you trust.

### What runs

![Expected emulator performance on the OUYA](docs/emulator-performance.svg)

These are my expectations for a Tegra 3 with OpenGL ES 2.0, not measurements yet. The chart is drawn by `docs/performance_chart.py`; when real results come in, edit the ratings there and run `python3 docs/performance_chart.py`.

| System | Emulator LibreOuya sets up | Expect | Notes |
| --- | --- | --- | --- |
| NES, SNES, Game Boy, Game Boy Color | FCEUmm, Snes9x 2010, Gambatte | Full speed | Snes9x 2010 trades a little accuracy for speed on this CPU |
| Mega Drive, Master System, Game Gear | Genesis Plus GX | Full speed | |
| PC Engine, Atari 2600/7800/Lynx, Neo Geo Pocket, WonderSwan | Beetle PCE Fast, Stella 2014, ProSystem, Handy, Beetle NGP, Beetle WSwan | Full speed | Lynx needs `lynxboot.img` |
| ScummVM adventures | ScummVM (core or standalone) | Full speed | |
| Game Boy Advance | mGBA | Full speed for most games | Switch a slow game to gpSP |
| PlayStation | PCSX ReARMed | Full speed for most games | Works without a BIOS; a real one fixes some games |
| Sega CD, 32X, PC Engine CD | Genesis Plus GX, PicoDrive, Beetle PCE Fast | Full speed for most games | Sega CD and PC Engine CD need their BIOS |
| Arcade, Neo Geo | FinalBurn Neo, MAME 2003-Plus | Full speed for most games | CPS1/CPS2 and Neo Geo are fine; late 90s 3D boards are not. Romsets must match the core's version |
| DOS | DOSBox Pure | Lighter games | Early to mid 90s 2D games |
| Nintendo 64 | Mupen64Plus-Next | Slow, a few games playable | The GLES3 and Vulkan builds won't run on this GPU |
| Nintendo DS | DraStic (bring your own APK), DeSmuME 2015 | Slow, a few games playable | DraStic is much faster than the core |
| PSP | PPSSPP 1.19 | Slow, a few games playable | 2D and light 3D titles |
| Dreamcast | none | Not worth it | Flycast needs OpenGL ES 3.0 |
| GameCube, Wii | none | Not possible | |

### Controls

RetroArch has a built-in profile for the OUYA controller and applies it by itself:

| OUYA controller | In games |
| --- | --- |
| O, U, Y, A | The face buttons, laid out like a SNES pad (O is B, A is A, U is Y, Y is X) |
| Click the right stick (R3) | Start |
| Click the left stick (L3) | Select |
| OUYA button | Opens RetroArch's menu (save states, disc swap, quit) |

The OUYA controller has no Start or Select buttons, so the sticks stand in for them. RetroArch's input screen labels them the other way round; the table above is what they do.

Other USB or Bluetooth controllers get no menu button on Android. `library configure` offers to let holding Start for 2 seconds open the menu, so any controller has a way back. (Not L3 + R3, the usual choice: on the OUYA controller that's Select + Start, which plenty of games use.)

### Saves and console mode

`saves backup` copies RetroArch's saves and states and PPSSPP's saves to `~/.local/state/libreouya/saves/<serial>/<date>/` on your PC. `saves restore` puts one of those back.

`console on` adds an init.d script that opens RetroArch once the OUYA has booted, so it behaves like a console. Quitting RetroArch drops you on the normal home screen. Needs `initd on` first. `console off` removes it.

## App bundles

Bundles live in `bundles/*.list`. Each line is `fdroid <package>[|<fallback>...] <label>`. LibreOuya downloads F-Droid's index (repo first, then the archive of old versions), picks the newest build for the OUYA's Android version (API 16 on stock, higher on a ROM) with 32-bit ARM or no native code, and checks it against the index's sha256. No versions are pinned, so nothing needs bumping. Add your own `.list` file the same way.

| Bundle | What |
| --- | --- |
| `essentials` | File manager, launcher, Firefox |
| `media` | VLC |
| `games` | Light open-source games that work with a controller |
| `emulators` | PPSSPP, Mupen64Plus AE |
| `tools` | Terminal Emulator, primitive ftpd (copy games over Wi-Fi) |
| `streaming` | Moonlight (play games streamed from your PC) |

## Streaming

### Video

Plex is out: its Android app has needed Android 5.0 or newer for years, and the OUYA has 4.1. The `media` bundle installs the newest VLC that still supports 4.1, which browses DLNA/UPnP shares on your network.

### PC games with Moonlight

Some games will never run on the OUYA: anything that needs OpenGL ES 3, 64-bit ARM, or more than its 1 GB of RAM. Most PC games and plenty of newer Android ports are in that pile. Your PC can run them and stream the picture to the OUYA, with the controller input going back the other way.

1. On the PC, install [Sunshine](https://github.com/LizardByte/Sunshine) (or whichever your distro packages) and open its web page, `https://localhost:47990`, to set a username and password.
2. `./LibreOuya.sh bundle streaming` installs Moonlight. On stock firmware that's 12.1, which runs on Android 4.1.
3. Open Moonlight on the OUYA. It finds the PC on your network; pick it and it shows a PIN.
4. Type that PIN into Sunshine's web page under PIN. Now the PC's apps show up in Moonlight.

Settings that suit the OUYA: H.264 only (Tegra 3 has no HEVC decoder), 720p at 60 FPS, and around 10 Mbps to start. Raise the bitrate until the picture breaks up, then back off a step. Use the OUYA's Ethernet port if you can, since its Wi-Fi is 2.4 GHz only and that band is where every neighbor's network lives too. The PC should be wired to the router either way.

## Optional: the community store

`store on` writes `/sdcard/ouya_config.properties` and, if you agree, maps `devs.ouya.tv`, `status.ouya.tv` and `ouya-updates.s3.amazonaws.com` in the hosts file. Choices:

- `ouya.cweiske.de`, the public community server.
- louyapi, a server app that runs on the OUYA itself. Grab the APK from [cweiske/louyapi releases](https://github.com/cweiske/louyapi/releases) and give LibreOuya its path.
- Your own stouyapi URL.

Then on the OUYA: "Existing account", any username, empty password, skip the card. `store off` removes the config (a copy is kept) and cuts the hosts file back to the wizard entry or restores a saved one.

The server's IP has changed three times, most recently to `159.195.22.112` in January 2026. LibreOuya looks it up when it runs and tells you if it moved. Guides that still say `178.254.13.17` are out of date, and that's behind a lot of "stuck on Unable to connect" posts.

## Optional: DNS blocker

The OUYA can answer DNS for your LAN with a blocklist, using the dnsmasq that Android already includes for Wi-Fi tethering. It's a fun use for an old box.

1. "Boot-time scripts (init.d): on" (`./LibreOuya.sh initd on`) if you want it to start at boot (optional, but without it you start it by hand after each reboot).
2. "Set up the DNS blocker" (`./LibreOuya.sh dns setup`) installs it to `/data/local/libreouya/dns`, asks for upstream servers and cache size, builds the blocklist and starts it.
3. Give the OUYA a fixed address with a DHCP reservation on your router, wired if possible.
4. "Test the OUYA's DNS from this PC" (`./LibreOuya.sh dns test`) queries it from your PC.
5. Point a client, or your router's DNS, at the OUYA's address.

### Adding blocklists

Lists are plain URLs, one per line, in `~/.config/libreouya/blocklists.txt` (created on first run with StevenBlack's unified hosts list):

```
https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts
https://example.org/another-list.txt
```

Hosts-format lists (`0.0.0.0 domain` or `127.0.0.1 domain`), plain domain-per-line lists and adblock-style `||domain^` lines all work. Domains you never want blocked go in `~/.config/libreouya/allowlist.txt`, one per line. After editing either file, run "Rebuild and push the blocklist" (`./LibreOuya.sh dns update`); it downloads every list, merges and dedupes them on your PC, pushes the result and tells dnsmasq to reload.

Other controls: `dns start`, `dns stop`, `dns restart`, `dns status`, `dns remove`. Settings are in `/data/local/libreouya/dns/dns.conf` on the OUYA (`UPSTREAMS`, `CACHE`, `EXTRA`). If dnsmasq won't stay up, try `EXTRA=""` there.

Be honest with yourself about the risks: if the OUYA hangs, everything using it loses DNS until it's back, so keep a second DNS server on the router. Its firmware gets no security updates, so it stays LAN-only. Never forward port 53 to it.

Why dnsmasq and not Pi-hole or AdGuard Home: the OUYA's kernel is Linux 3.1.10. Current Go builds (AdGuard Home, Blocky) need 3.2 or newer, and Pi-hole needs a regular Linux distro. If you'd rather run Unbound, it installs fine inside Alpine (below).

## Optional: Alpine Linux

`linux setup` installs Alpine Linux for armv7 in a folder on the OUYA and runs it in a chroot next to Android. That's a real Linux userland with `apk` and Alpine's whole package repository: servers, compilers, Python, whatever fits in RAM. Android keeps running the whole time.

Why Alpine and not Debian: Alpine uses musl, which runs on the OUYA's 3.1.10 kernel. Debian, Ubuntu and every other glibc distro need kernel 3.2 or newer and refuse to start with "FATAL: kernel too old".

How it gets there without anything extra on Android: LibreOuya downloads the latest Alpine mini root filesystem on your PC (checked against the sha256 in Alpine's release list), pulls Alpine's own musl loader and BusyBox out of it, pushes the lot, and has that BusyBox unpack the rest on the OUYA. The default folder is `/data/local/libreouya/linux/rootfs`, and that's the one to use. FAT32 can't hold Linux files, and stock Android doesn't mount ext4 USB drives by itself, so a drive only works if you mount it yourself before every use.

- `linux enter` opens a root shell in Alpine. `exit` comes back.
- `linux run 'apk add htop'` runs one command.
- `linux ssh on` installs dropbear in Alpine, allows your PC's public key (`~/.ssh/id_ed25519.pub` or whichever you have), starts it on port 2222 with password logins off, and with init.d on, starts it at boot. Then `ssh -p 2222 root@<ouya-ip>` from your PC. Keep it on your LAN; never forward the port.
- `linux busybox` installs a static BusyBox to `/data/local/libreouya/bin/busybox` for Android itself. The swap step uses it, since stock Android has no `mkswap`.
- `linux status` and `linux remove`. Remove unmounts everything first and refuses to delete while anything is still mounted under the rootfs, since deleting with `/sdcard` or `/dev` still bound inside would delete those too.

Android only lets processes in group 3003 open network sockets. Root is exempt, and setup adds `aid_inet` (3003) to Alpine's groups so you can add other users to it.

## RISKY: custom recovery and ROMs

`recovery boot` starts the bundled CWM 6.0.3.2 straight from fastboot and writes nothing. Try that first.

`recovery flash` writes a recovery image, but only after a backup of your stock recovery partition (`SOS`) is on your PC. `recovery restore` writes that backup back. On stock firmware, `install-recovery.sh` can rewrite the stock recovery at every boot; `initd on` offers to stop that.

`roms` lists the ROMs known to boot on the OUYA, from `data/roms.list`: what Android version each gives you, what zips it needs in what order, and where the community keeps the files. LibreOuya doesn't download ROMs.

| ROM | Android | Install |
| --- | --- | --- |
| LineageOS 11 / CyanogenMod 11 (milaq) | 4.4.4 | Zips through CWM, automated. The best supported one |
| CyanogenMod 12 (unofficial) | 5.0 | Zips through CWM, automated |
| i12bretro LineageOS image | 7.1 | CWM backup restored from USB, by hand |
| Android 7.1 AOSP (decatf, packaged by i12bretro) | 7.1 | Guided: `android7 install`, DANGEROUS, highest brick risk |

`rom --from ~/Downloads/ouya-lineage` takes a folder with a ROM's zips, asks which ROM it is, picks the files and the order (recovery, bootmenu, ROM, keylayouts), and sideloads them. For Lineage 11 that matters: the bootmenu needs a newer CWM than the bundled 6.0.3.2, so the first zip upgrades the recovery to 6.0.4.8, and LibreOuya stops and tells you to restart into the new recovery before sending the rest. `rom a.zip b.zip c.zip` does the same with zips you list in order. Either way it boots CWM, has you make a CWM backup first, and asks before each zip.

A ROM gets you apps that need Android 4.4 or 5.0. It costs you the OUYA launcher and store integration. After it boots, `status` shows the new system, and bundles and emulators pick builds for it automatically. To go back: restore the CWM backup, or `recovery restore` then `flash-stock`.

## DANGEROUS: Android 7.1

Android 7.1 is as new as the OUYA gets. Community ROMs for the Nexus 7 (2012), which has the same Tegra 3 chip, stopped at 7.1 too, so do not expect 8 or later. This is decatf's AOSP port, packaged by i12bretro as a prebuilt image. What it gets you: apps that need Android 5.0 to 7.1, like Projectivy Launcher and newer F-Droid builds. What it costs: the OUYA launcher and store, a riskier install than Lineage 11, and some rough edges.

The install follows i12bretro's [tutorial](https://i12bretro.github.io/tutorials/0075.html), without the Windows script and driver steps:

1. Download `i12bretro_OUYA_Android7_image.zip` from the tutorial, format a USB stick as FAT32, and extract the zip to the stick's root.
2. `./LibreOuya.sh backup`, so the boot and recovery partitions are on your PC.
3. `./LibreOuya.sh android7 install /media/you/STICK`, or wherever your stick is mounted. It checks the stick has the TWRP zip, the bootmenu, the keylayouts and the TWRP backup, copies the zips to the PC, then asks you to move the stick to the OUYA through a hub along with a USB keyboard and mouse.
4. Step 1, in CWM: a CWM backup, then TWRP and the OUYA bootmenu are sideloaded from the PC. The bootmenu is what gets you back into recovery if Android stops booting, so LibreOuya stops if you say it didn't install cleanly.
5. Step 2, in TWRP with the mouse: restore the backup from the stick, ticking System, Cache and Data. THIS WIPES EVERY APP AND SETTING ON THE OUYA.
6. Step 3: flash TWRP, the bootmenu and the keylayouts again, from the stick in TWRP or sideloaded from the PC, then reboot.

The TWRP in that image swaps the system and cache partitions, since system (512 MB) is too small for 7.1 and cache (768 MB) is not. Every recovery that does not know about the swap will see the wrong partitions, so stay with that TWRP while you're on 7.1.

After the first boot, turn on USB debugging (Settings > About tablet, tap Build number 7 times, then Settings > Developer options), and run `./LibreOuya.sh android7 fixes`. It needs root, from su or, on a debuggable build, `adb root`. It asks about three things:

- **Bluetooth at boot.** The ROM starts with Bluetooth off every time. The fix adds `/system/etc/init/libreouya_bt.rc`, an init service that runs once boot finishes and switches Bluetooth on through the Bluetooth manager service. Android 7's init refuses to start a service without its own SELinux domain, so this needs the `su` domain a userdebug build has. If root runs anywhere else, LibreOuya says so and only switches Bluetooth on for that boot.
- **Controller keylayouts.** If `/system/usr/keylayout/Vendor_2836_Product_0001.kl` is missing, it takes `ouya-keylayouts.zip` from your PC and adds the `.kl` files the ROM lacks.
- **A TV launcher.** TV Launcher or Couchy Launcher from F-Droid, KISS, or an APK you give it, such as Projectivy Launcher (APKs on the Releases page of [spocky/miproja1](https://github.com/spocky/miproja1); free with paid extras, closed source, needs Android 6.0). It then sets the launcher as Home, or opens Android's Home chooser if that fails.

`./LibreOuya.sh android7 remove-fixes` takes the Bluetooth fix and the added keylayouts back out.

Known problems that no fix here touches: the OUYA controller can drop out on this ROM, which is down to the old 3.1 kernel. A wired pad is steadier. Bluetooth pads that pair as classic HID devices work; pads that only speak Bluetooth Low Energy may or may not. LibreOuya was written against the tutorial and the AOSP 7.1 sources, not tested on this ROM, so read every step on the TV before you confirm it.

To go back to stock: boot CWM with `./LibreOuya.sh recovery boot` and restore the CWM backup from step 1, or `recovery restore` then `flash-stock`.

## DANGEROUS: mainline Linux and the bootloader

`pmos-boot boot.img` boots a postmarketOS image built with `pmbootstrap` for `ouya-ouya` using `fastboot boot`. Nothing is written; power-cycling returns to Android. postmarketOS has both the downstream 3.1 kernel and a close-to-mainline one for the OUYA, and its mainline kernel has no CPU frequency scaling, so expect it to be slow and to lack hardware support. For daily Linux use, Alpine in a chroot (above) is the practical route.

Replacing the bootloader with mainline U-Boot erases the whole eMMC, stops stock Android from booting, and needs your device's secure boot key, a testpad on the board, and the fusee-tools and re-crypt projects. LibreOuya documents it (`./LibreOuya.sh uboot`) and stops there. Read the [U-Boot OUYA page](https://docs.u-boot-project.org/en/latest/board/ouya/ouya.html) if you want to go that far.

## Rolling back

| Change | Undo | Backups |
| --- | --- | --- |
| Firmware update | Downgrades need CWM, not automated | n/a |
| Setup wizard hosts entry, store hosts entries | `hosts restore` (original or previous) | `/sdcard/libreouya/backup/etc_hosts.*` |
| Store config | `store off` | `/sdcard/libreouya/backup/ouya_config.properties.prev` |
| Root | `unroot` | `/sdcard/libreouya/backup/xbin_su.orig` |
| Root certificates | `certs restore` | Names recorded in `/sdcard/libreouya/state/cacerts.added` |
| RetroArch settings | Copy the backup over `retroarch.cfg` | `/sdcard/libreouya/backup/retroarch.cfg.orig` and `.prev` |
| Cores, playlists | Delete them in RetroArch | n/a |
| Console mode | `console off` | n/a |
| Network adb | `netadb off` | `/sdcard/libreouya/backup/build_prop.*` |
| init.d hook | `initd off` | `/sdcard/libreouya/backup/install_recovery.*` |
| Swap, DNS, Alpine | `swap off`, `dns remove`, `linux remove` | n/a |
| Custom recovery | `recovery restore` | `~/.local/state/libreouya/backups/<serial>/*/parts/SOS.img` |
| Custom ROM | CWM backup restore, or `recovery restore` + `flash-stock` | CWM backup on the OUYA |
| Android 7.1 fixes | `android7 remove-fixes` | `/sdcard/libreouya/state/a7_*`, keylayout names in `a7_keylayouts.added` |

`backup` copies `/sdcard/libreouya` to the PC too. A factory reset wipes `/sdcard`, so pull it (and `saves backup`) before you reset.

## Troubleshooting

- **No device:** charge-only cable, OUYA not booted, or the udev rule. `adb devices` should list it.
- **unauthorized:** accept the adb prompt on the TV.
- **A Superuser prompt on the TV:** allow it; on a rooted box, the shell has to ask like any app.
- **Stuck on "Unable to connect" during setup:** run `oobe`, then press Continue on the OUYA. If an old guide put `178.254.13.17` in your hosts file, `oobe` replaces it.
- **Store installs nothing:** reboot once after `store on` during first-run setup.
- **An app can't reach a website:** `certs status`. If ISRG Root X1 is missing, `certs update`.
- **RetroArch doesn't see the games:** `library configure`, then in RetroArch, Load Content opens in the library. Playlists only show games that were on the OUYA when you last ran `library playlists`.
- **A game won't start:** check the core is installed (`cores`), and for CD systems that the BIOS is in place (`library bios`).
- **Anything else:** "Save a log snapshot" (`./LibreOuya.sh logs`) saves a snapshot to your PC. Nothing is uploaded anywhere.

## Credits

Christian Weiske's stouyapi and louyapi keep the OUYA store alive. The OUYA Saviors community runs statics.ouya.world. OUYA-ReRoot (EldonMcGuinness) is the source of the bundled su, Superuser app and CWM image; see `mirror/NOTICE.md`. Koush wrote Superuser, milaq the CyanogenMod and Lineage ports and the bootmenu, i12bretro the later ROM images, and the postmarketOS and U-Boot projects did the mainline work. libretro makes RetroArch and the cores, the Alpine Linux project the rootfs, and curl.se publishes Mozilla's root bundle. ConnectYA showed which steps people need.

## Making a release

Nothing gets built, so a release is just a tag:

1. Add an entry to `changes.md` and bump `LO_VERSION` in `LibreOuya.sh` (minor bump, like 1.2.0 to 1.3.0).
2. Push to main and check the `checks` workflow passed.
3. On GitHub, go to Releases, draft a new release, create a new tag (like `v1.3.0`) on main, and publish it. GitHub attaches the source tarballs itself.

## License

GPL-3.0-or-later, see `LICENSE`. Mirrored third-party files keep their own licenses, listed in `mirror/NOTICE.md`.

Now the OUYA is rooted, playing games from a library RetroArch knows how to find, trusting today's certificates, and everything LibreOuya changed can be put back. Tinker with the systems list, bundles and blocklists as you see fit.
