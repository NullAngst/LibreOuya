# New OUYA Setup

This walks through taking an OUYA from out of the box (or freshly reset) to rooted, up to date, and playing games from a USB drive with LibreOuya, one step at a time. Every command is here, along with what it does and how to find the details your setup needs.

You run LibreOuya on a Linux PC. The PC talks to the OUYA over a USB cable using adb (Android Debug Bridge), the standard tool for sending commands to Android devices. Nothing is installed on the PC except the tools listed below.

How to read this:

- Lines in grey boxes are commands to type into a terminal on your PC, then press Enter.
- Text in quotes like "Show OUYA status" is the name of a menu entry in LibreOuya.
- Quoted questions like `Root this OUYA? [y/N]` are what LibreOuya asks you. `[y/N]` means type `y` and Enter for yes; Enter alone means no.
- Anything in angle brackets, like `<your-username>`, is a placeholder: replace the whole thing, brackets included, with your own value.

Allow about two hours the first time. Most of that is downloads and the firmware install.

## Contents

1. [What you need](#1-what-you-need)
2. [Install the tools on your PC](#2-install-the-tools-on-your-pc)
3. [Get LibreOuya](#3-get-libreouya)
4. [Let your user talk to the OUYA over USB](#4-let-your-user-talk-to-the-ouya-over-usb)
5. [Check the PC is ready](#5-check-the-pc-is-ready)
6. [Prepare the USB drive for games](#6-prepare-the-usb-drive-for-games)
7. [Connect the OUYA](#7-connect-the-ouya)
8. [Make sure adb sees the OUYA](#8-make-sure-adb-sees-the-ouya)
9. [Start LibreOuya](#9-start-libreouya)
10. [Read the OUYA's status](#10-read-the-ouyas-status)
11. [Update the firmware](#11-update-the-firmware)
12. [Get past the setup wizard](#12-get-past-the-setup-wizard)
13. [Back up the OUYA](#13-back-up-the-ouya)
14. [Root](#14-root)
15. [Update the root certificates](#15-update-the-root-certificates)
16. [Turn on boot-time scripts](#16-turn-on-boot-time-scripts)
17. [Set up emulation](#17-set-up-emulation)
18. [Install apps](#18-install-apps)
19. [Optional: network adb](#19-optional-network-adb)
20. [Using it day to day](#20-using-it-day-to-day)
21. [Troubleshooting](#21-troubleshooting)

## 1. What you need

Hardware:

- **The OUYA** with its power brick and an HDMI cable to a TV.
- **A micro USB cable that carries data.** This connects the OUYA's micro USB port (on the back) to your PC. Lots of micro USB cables only carry power and will make the OUYA invisible to the PC. If you're not sure, a cable that came with an Android phone or a USB hard drive almost always carries data.
- **A USB keyboard.** Needed for the recovery menu during the firmware update and handy for the setup wizard. A wireless keyboard with its own USB receiver (including keyboard and touchpad combos) works too. Bluetooth-only keyboards won't work in recovery.
- **An ethernet cable** to your router. The OUYA's Wi-Fi works, but setup goes much more smoothly wired.
- **A USB stick or drive for games**, if you want more than a few gigabytes of games. See the README's "Using a USB drive for games" section for what to buy.
- **A small USB hub.** The OUYA has one full-size USB port, and you'll want the keyboard and the game drive plugged in at the same time. Use a powered hub if the game drive is a spinning hard drive.
- **2 AA batteries** for the OUYA controller.

A PC running Linux with:

- bash 4.4 or newer (every current distro has this; check with `bash --version`)
- an internet connection
- about 1 GB of free space for downloads (firmware, apps, cores)

macOS works for most of this too (install `bash` and `jq` from Homebrew and run `./LibreOuya.sh get-platform-tools` for adb), but the drive formatting commands in step 6 are for Linux.

## 2. Install the tools on your PC

LibreOuya uses tools your distro already packages. Install them with your package manager. Pick the line for your distro:

Debian, Ubuntu, Linux Mint, Pop!_OS, Kubuntu and other Debian-based systems:

```
sudo apt install adb fastboot curl jq unzip whiptail dosfstools parted
```

Fedora:

```
sudo dnf install android-tools curl jq unzip newt dosfstools parted
```

Arch, Manjaro, EndeavourOS:

```
sudo pacman -S android-tools curl jq unzip libnewt dosfstools parted
```

openSUSE:

```
sudo zypper install android-tools curl jq unzip newt dosfstools parted
```

Gentoo:

```
sudo emerge --ask dev-util/android-tools net-misc/curl app-misc/jq app-arch/unzip dev-libs/newt sys-fs/dosfstools sys-block/parted
```

On Gentoo, if `emerge` refuses a package because of keywords, accept it in `/etc/portage/package.accept_keywords` and run the command again.

What each one is for:

| Tool | Used for |
| --- | --- |
| `adb`, `fastboot` | Talking to the OUYA (both come in `android-tools` on most distros) |
| `curl` | Downloading firmware, apps and cores |
| `jq` | Reading F-Droid's app index and writing RetroArch playlists |
| `unzip` | Unpacking RetroArch cores |
| `whiptail` (from `newt`) | The menus in `LibreOuyaTUI.sh` (`dialog` works too) |
| `dosfstools`, `parted` | Formatting the game drive |
| `chdman` (optional, from `mame-tools`) | Shrinking `.cue`/`.bin` CD games into `.chd` files in step 6.6 |

`openssl` and `tar` are needed too, and every distro already ships them.

No adb package for your system, or would rather not install it? Skip `adb` and `fastboot` above, and after step 3 run `./LibreOuya.sh get-platform-tools`, which downloads Google's own copies into LibreOuya's cache folder.

## 3. Get LibreOuya

With git:

```
git clone https://github.com/NullAngst/LibreOuya.git
cd LibreOuya
```

`git clone` downloads the whole project into a new folder called `LibreOuya`, and `cd` moves you into it. Every command from here on is run from inside that folder.

Without git: on the [GitHub page](https://github.com/NullAngst/LibreOuya), click Code, then Download ZIP, unpack it, and open a terminal in the unpacked folder.

Then make the two entry scripts runnable:

```
chmod +x LibreOuya.sh LibreOuyaTUI.sh
```

`chmod +x` marks a file as a program you can run. Downloads from GitHub's ZIP button lose that mark. If you skip this, run everything as `bash LibreOuya.sh` instead of `./LibreOuya.sh`.

## 4. Let your user talk to the OUYA over USB

By default, Linux only lets root talk to USB devices it doesn't know. A udev rule tells it your user may talk to the OUYA. udev is the part of Linux that sets up devices when they're plugged in.

First, find out whether your system uses systemd-logind or elogind (most desktops do):

```
loginctl --version
```

If that prints a version number, use this rule:

```
sudo tee /etc/udev/rules.d/51-ouya.rules >/dev/null <<'EOF'
SUBSYSTEM=="usb", ATTR{idVendor}=="2836", MODE="0660", TAG+="uaccess"
SUBSYSTEM=="usb", ATTR{idVendor}=="0955", MODE="0660", TAG+="uaccess"
EOF
sudo udevadm control --reload-rules
```

If it says `command not found`, your system doesn't hand out device access by login session, so use a group instead:

```
sudo groupadd -f plugdev
sudo gpasswd -a "$USER" plugdev
sudo tee /etc/udev/rules.d/51-ouya.rules >/dev/null <<'EOF'
SUBSYSTEM=="usb", ATTR{idVendor}=="2836", MODE="0660", GROUP="plugdev"
SUBSYSTEM=="usb", ATTR{idVendor}=="0955", MODE="0660", GROUP="plugdev"
EOF
sudo udevadm control --reload-rules
```

Then log out and back in, since group changes only apply to new logins.

What the rule says: any USB device from vendor `2836` (OUYA, when Android is running) or `0955` (NVIDIA, the maker of the OUYA's chip, used in fastboot mode) gets permissions your user can use. `udevadm control --reload-rules` makes udev read the new rule without a reboot.

## 5. Check the PC is ready

```
./LibreOuya.sh doctor
```

This lists each tool LibreOuya uses and whether it was found. Anything marked missing: go back to step 2 for it. The warnings for `unzip`, `tar` and `openssl` say which steps need them, if you want to skip those steps.

## 6. Prepare the USB drive for games

You can fill the game drive on any Linux PC, before the OUYA is even out of the box. Your games stay off the network: they go from your PC to the drive, and the drive goes to the OUYA.

### 6.1 Find the drive's device name

Plug the drive into the PC and run:

```
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINT
```

`lsblk` lists every disk. Look for the line where `TRAN` says `usb` and the `SIZE` and `MODEL` match your drive. Its `NAME` is something like `sdb` or `sdc`. Partitions on it show up indented under it as `sdb1`, `sdb2` and so on. Write the name down. The rest of this section calls it `sdX`.

`TRAN usb` matters: your PC's own disks show `sata` or `nvme`, or nothing for `nvme` on some systems. Never pick a disk that isn't `usb`.

### 6.2 Format it as FAT32

THIS ERASES EVERYTHING ON THE DRIVE. CHECK THE NAME TWICE: THE WRONG `sdX` WIPES THE WRONG DISK.

Replace `sdX` with your drive's name from 6.1, in all three lines:

```
sudo umount /dev/sdX?*
sudo parted /dev/sdX --script mklabel msdos mkpart primary fat32 1MiB 100%
sudo mkfs.vfat -F 32 -n OUYAGAMES /dev/sdX1
```

Line by line:

1. `umount` unmounts any partitions your desktop already opened on the drive. "not mounted" errors are fine.
2. `parted` writes a new MBR partition table (`msdos`) with one partition filling the drive. MBR and FAT32 are what the OUYA's Android 4.1 reliably reads.
3. `mkfs.vfat -F 32` formats that partition as FAT32 and names it `OUYAGAMES`. Drives bigger than 32 GB format fine this way; the 32 GB limit only exists in Windows' format dialog.

FAT32 can't hold a single file of 4 GB or more. Almost no retro game comes close; step 6.5 warns you if one does.

### 6.3 Find where the drive is mounted

Unplug the drive and plug it back in. Most desktops open it automatically. Find the folder it opened at:

```
lsblk -o NAME,LABEL,MOUNTPOINT
```

The `MOUNTPOINT` next to `OUYAGAMES` is what you need, usually `/media/<your-username>/OUYAGAMES` or `/run/media/<your-username>/OUYAGAMES`. If it's empty, your desktop didn't mount it; open it in your file manager once, or mount it yourself:

```
sudo mkdir -p /mnt/ouyagames
sudo mount -o uid="$(id -u)",gid="$(id -g)" /dev/sdX1 /mnt/ouyagames
```

The `uid` and `gid` options make the files yours, so you can copy games without `sudo`.

### 6.4 Make the folders

Replace the path with your mount point from 6.3:

```
./LibreOuya.sh library prep-usb /media/<your-username>/OUYAGAMES
```

Answer `y` to `Go ahead?`. This makes a `ROMs` folder at the top of the drive with a folder for each system LibreOuya supports (`nes`, `snes`, `gb`, `gbc`, `gba`, `n64`, `psx`, `megadrive` and so on) plus `bios`. Each folder gets a `README.txt` saying which file types go there, which emulator runs them, and which BIOS files the system wants. No OUYA is needed for this step.

`./LibreOuya.sh library systems` prints the full list with what to expect from each system on the OUYA.

### 6.5 Copy your games and BIOS files

Use any file manager, or `cp`/`rsync` in a terminal:

- Games go in their system's folder: SNES games in `ROMs/snes`, PlayStation games in `ROMs/psx`, and so on.
- Keep games the way you have them. A folder per game is fine. So are discs a folder deeper, a `.cue` with many `.bin` track files, `.chd` files, zips for cartridge systems, and so on.
- BIOS files go in `ROMs/bios`, all together, with no subfolders. Their names don't matter yet; the next step identifies them.

Only copy games you own, and BIOS files dumped from hardware you own.

### 6.6 Check the drive

```
./LibreOuya.sh library check-usb /media/<your-username>/OUYAGAMES
```

This reads the drive and reports, without changing anything:

- how many games each system has, counted the way RetroArch's playlists will show them
- files RetroArch won't list (wrong file type, or sitting loose in `ROMs` instead of a system folder)
- `.cue` files that name a track file that isn't next to them (usually renamed `.bin` files; the `.cue` is a text file you can open and fix)
- files FAT32 can't hold
- multi-disc games without an `.m3u` file
- each BIOS file: a known good dump, a known dump under the wrong name, a bad dump, or not in LibreOuya's list
- systems with games but missing a BIOS they need (Sega CD, PC Engine CD, Lynx, Neo Geo)

At the end it asks `Fix it on the drive: write N .m3u file(s) for multi-disc games and give N BIOS file(s) the names the emulators look for?`. Answer `y`. An `.m3u` is a small text list of a game's discs, so the game shows up once in RetroArch and can swap discs. The BIOS renames give files the exact names the emulators search for, for example `SCPH-1001.bin` becomes `scph1001.bin`.

If `chdman` is installed (it comes in the `mame-tools` package on Debian, Ubuntu, Fedora and Arch), it then offers to convert `.cue`/`.bin` PlayStation, Sega CD and PC Engine CD games into `.chd` files: `Convert them now with chdman?`. A `.chd` holds a whole disc in one compressed file, usually a good deal smaller. If you say yes, it asks whether to delete each game's `.cue` and `.bin` files once its `.chd` is made and checked. Saying no keeps both, and the playlists use the `.chd`. Each disc takes a few minutes. You can also run it on its own any time:

```
./LibreOuya.sh library chd /media/<your-username>/OUYAGAMES
```

Run `check-usb` again until it reports nothing you care about.

### 6.7 Eject the drive

Use your file manager's eject or "safely remove", or in a terminal:

```
sync
sudo umount /dev/sdX1
```

`sync` makes sure everything copied has actually reached the drive. Pulling a FAT32 drive without this can corrupt files.

## 7. Connect the OUYA

1. Put the OUYA near the TV and connect HDMI.
2. Plug the ethernet cable into the OUYA.
3. Plug the USB hub into the OUYA's full-size USB port, and the keyboard (or its receiver) into the hub. Leave the game drive out for now; it goes in at step 17.
4. Connect the micro USB cable from the OUYA's micro USB port to your PC.
5. Put the batteries in the controller but don't pair it yet. On a fresh OUYA, the network step should come before controller pairing; people who pair first report the setup wizard going wrong.
6. Plug in the power brick and turn the OUYA on with the button on top.

The TV shows the OUYA logo, then the setup wizard. Leave it on whatever screen it reaches. On an OUYA that has never been updated, it will usually get stuck on a network screen, because the servers it checks have been gone since 2019. Step 12 fixes that.

## 8. Make sure adb sees the OUYA

```
adb devices
```

`adb devices` lists every Android device connected to this PC. The first run also starts the adb server in the background, which prints a couple of `daemon started` lines. You want to see:

```
List of devices attached
015d2994ec2c0e0f	device
```

The long code is the OUYA's serial number. The word after it is what matters:

| Shows | Means | Fix |
| --- | --- | --- |
| `device` | Ready | Carry on |
| nothing under the header | The PC doesn't see it | Different cable (it's probably charge-only), different USB port, OUYA fully booted, step 4 done and logged back in |
| `no permissions` | The udev rule isn't active | Redo step 4, log out and in, unplug and replug the cable |
| `unauthorized` | Android is waiting for approval | Look at the TV and accept the prompt |
| `offline` | adb is confused | Unplug and replug the cable, or run `adb kill-server` and try again |

If other Android devices (a phone) are plugged in, unplug them for now. With more than one device, LibreOuya makes you pick one with `-s <serial>`.

## 9. Start LibreOuya

Two ways to use it, with the same options:

```
./LibreOuyaTUI.sh
```

opens a full-screen menu. Arrow keys move, Enter picks. Questions open in boxes that start on No: press Left (or Tab) to move to Yes, then Enter. When a step finishes, its output shows in a scrollable box; Enter goes back to the menu.

```
./LibreOuya.sh
```

prints a numbered list in the terminal instead. Type a number and Enter. Questions are `[y/N]`: type `y` and Enter for yes. After each step, Enter goes back to the list. `q` quits.

Every menu entry is also a command you can type directly, like `./LibreOuya.sh status`. This guide gives both the menu name and the command for each step.

Two things worth knowing before you start:

- **Dry run.** `./LibreOuya.sh -n <command>` (or "Turn dry run on or off" in the menu) shows every command a step would run and changes nothing. Use it whenever you want to see what a step does first.
- **Logs.** Every run is logged, including every command and every answer you gave, in `~/.local/state/libreouya/runs/`. If something goes wrong, the newest folder there has the full story.

Steps marked RISKY or DANGEROUS make you type that word to continue. Nothing in this guide uses them.

## 10. Read the OUYA's status

Menu: "Show OUYA status". Command:

```
./LibreOuya.sh status
```

This only reads; it changes nothing. What the lines mean:

| Line | What to look for |
| --- | --- |
| `Model` | `OUYA Console`. Anything else: you're talking to the wrong device |
| `Build`, `Android API` | API 16 is Android 4.1, the OUYA's stock system |
| `System` | `stock OUYA firmware`. Steps 11 and 12 are only for stock |
| `Firmware` | The latest is `1.2.1427`. Older means step 11 matters |
| `su` | `stock OUYA su` on an un-rooted box |
| `Root from adb shell` | Should say `works`; LibreOuya needs this for rooting |
| `hosts entries` | `none` on a fresh box, which is why the setup wizard is stuck |
| `Space on /data` | Free space for apps |

The OUYA's own screen shows the firmware too, once it's past setup: Manage > System.

## 11. Update the firmware

Skip this if `status` already says `Firmware: 1.2.1427 (latest)`.

Why: firmware below 1.0.138 ignores the community server settings that later steps rely on, and 1.2.1427 is the last official release. Updating keeps your data.

Menu: "Check firmware, offer the update to 1.2.1427". Command:

```
./LibreOuya.sh firmware
```

What happens, in order:

1. It shows the current version and asks `Update to 1.2.1427 now through recovery (the next steps explain each part)?`. Answer `y`.
2. It asks you to type `FLASH`. This is a deliberate speed bump: the message explains that the install itself keeps your data, and only the optional factory reset at the end wipes anything. Type `FLASH` exactly, in capitals, and Enter.
3. `Run a backup first (device info, boot/recovery images)?`: `y` is a good idea. It's the same backup as step 13; see there for the questions it asks. Afterwards it asks `Continue with the firmware install?`: `y`.
4. It needs the firmware file, `RC-OUYA-1.2.1427-r1_ota.zip` (about 126 MB), from the Internet Archive: `Download it from https://archive.org/...?`. Answer `y`. The download is checked against its known size, md5 and sha1, and refused if anything doesn't match. It's kept in `~/.cache/libreouya/files/` so a second run doesn't download it again.
5. `Reboot the OUYA into recovery now?`: `y`. The OUYA restarts into its recovery mode, a small separate system for installing updates.
6. On the TV: the OUYA logo with a red exclamation mark. That's normal; recovery shows that when it's idle.
7. On the OUYA's keyboard, press the **Home** key. A text menu appears.
8. Use the arrow keys to select **apply update from ADB** and press Enter. The screen says something like "Now send the package you want to apply to the device".
9. No menu after Home? Hold **Alt** and **PrtScn** (also labelled SysRq) together, and tap **i** every couple of seconds until the OUYA restarts into recovery, then try Home again. Some wireless keyboards don't send that combination; a wired one does.
10. Back on the PC, press Enter at `When the OUYA is waiting for the package [Enter to continue, q to stop]`. LibreOuya waits (up to 5 minutes) for the OUYA to show up in sideload mode.
11. `Send RC-OUYA-1.2.1427-r1_ota.zip to the OUYA now? (do not unplug until it finishes)`: `y`. DO NOT UNPLUG THE CABLE OR THE POWER WHILE THIS RUNS. The PC shows transfer progress, then the TV shows the install progress. It takes several minutes.
12. When the TV shows the recovery menu again, the install is done.
13. Optional: **wipe data/factory reset**, then **Yes**. This erases everything on the OUYA. A new-in-box OUYA doesn't need it. A used one that misbehaves does.
14. Select **reboot system now**. The first boot after an update takes a few minutes.

Run `./LibreOuya.sh status` again afterwards. It should say `Firmware: 1.2.1427 (latest)`.

## 12. Get past the setup wizard

Why: the setup wizard connects to `devs.ouya.tv`, a server name that has been dead since 2019, and won't continue without it. LibreOuya adds one line to the OUYA's hosts file (the file Android checks before asking DNS where a name lives) that points that name at the community-run server that replaced OUYA's.

Menu: "Get past the setup wizard network check". Command:

```
./LibreOuya.sh oobe
```

1. `How?` offers two choices. Pick the first, **hosts entry** (type `1` in the list, or Enter on it in the TUI). The second only jumps to the home screen until the next reboot.
2. It looks up the community server's current address. If the address has changed since LibreOuya was written, it tells you and asks `Use <address>?`; answer `y`.
3. It shows the new hosts file and asks `Write this to the OUYA? (the current file is backed up first)`. Answer `y`.
4. It prints `Done. On the OUYA, go back and press Continue on the network screen.`

Now on the TV, with the keyboard and touchpad:

1. On the network screen, choose the wired connection (or set up Wi-Fi) and continue. If you were already past it, go back one screen and press Continue again.
2. Pair the controller when the wizard asks: turn it on with the OUYA button in the middle and follow the on-screen instructions.
3. If it asks for an account, choose **Existing account**, type any username, leave the password empty, and skip the payment card step. The community server accepts any account.
4. Follow the remaining screens to the home screen.

## 13. Back up the OUYA

Do this now, while everything is untouched.

Menu: "Back up device info, boot and recovery images". Command:

```
./LibreOuya.sh backup
```

It saves into `~/.local/state/libreouya/backups/<serial>/<date and time>/` on your PC and asks:

1. `Save device info (getprop, partition list, package list) here?`: `y`. Text files describing the OUYA, useful if you ever ask anyone for help.
2. `Dump partition LNX (boot/kernel) to the PC?`: `y`. A copy of the part of the OUYA's storage that starts Android.
3. `Dump partition SOS (recovery) to the PC?`: `y`. A copy of the recovery you used in step 11. Steps that replace the recovery refuse to run without this copy.
4. `Copy /sdcard/libreouya (LibreOuya's on-device backups of changed files) here too?`: `y`. Copies of every file LibreOuya has changed so far (the hosts file from step 12).

## 14. Root

Why: the OUYA's own su (the program that runs things as the administrator, root) works from adb but not for apps. LibreOuya needs root for most later steps: installing emulator cores, the certificate update, boot-time scripts.

Menu: "Root (Superuser su and app)". Command:

```
./LibreOuya.sh root
```

1. It shows the current su and asks `Root this OUYA?`. Answer `y`.
2. `Which su binary?`: pick the first, **Koush su bundled with LibreOuya**. It's included in LibreOuya and checked before use, so it doesn't depend on any website.
3. It replaces `/system/xbin/su`, saving the original first, then checks root still works.
4. `Also add /system/bin/su as a link (some apps only look there)?`: `y`.
5. `Install the Superuser manager app (com.koushikdutta.superuser 1.0.3.0)?`: `y`. This app shows a prompt on the TV whenever something asks for root.
6. `Copy the device-side backups to this PC now?`: `y`.

From here on, a Superuser prompt may appear on the TV the first time LibreOuya asks for root. Allow it (and tick "remember" if offered).

Undo: `./LibreOuya.sh unroot` puts back the exact su that was there before.

## 15. Update the root certificates

Why: websites prove who they are with certificates signed by a short list of trusted authorities built into the system. The OUYA's list is from 2012, so it doesn't trust newer authorities, Let's Encrypt among them. Since 2024 that breaks a large part of the web for apps that use Android's list. This adds the missing ones.

Menu: "Root certificates: add the missing ones". Command:

```
./LibreOuya.sh certs update
```

1. `Download https://curl.se/ca/cacert.pem and its sha256?`: `y`. That file is Mozilla's list of trusted authorities, the one Firefox uses, published by the curl project. LibreOuya checks it against its published checksum.
2. It compares that list with the OUYA's, shows the ones the OUYA is missing, and asks `Add them to /system/etc/security/cacerts?`. Answer `y`. Nothing already there is changed.
3. `Reboot the OUYA now?`: `y`, so every app picks up the new list.

Check it worked:

```
./LibreOuya.sh certs status
```

should say `ISRG Root X1 (Let's Encrypt) is trusted`.

Undo: `./LibreOuya.sh certs restore` removes exactly the certificates this added.

## 16. Turn on boot-time scripts

Why: Android 4.1 has no standard way to run your own commands when it starts. This adds one (a folder called init.d whose scripts run at every boot). Console mode in step 17 uses it.

Menu: "Boot-time scripts (init.d): on". Command:

```
./LibreOuya.sh initd on
```

1. If the OUYA already has a startup script for its recovery (stock firmware does), it explains that and asks `Keep running the original from the hook?`. Answer `y` to keep the OUYA working exactly as before. `n` only matters if you plan to install a custom recovery later.
2. `Install the init.d hook? (the original file is backed up and './LibreOuya.sh initd off' restores it)`: `y`.

It takes effect at the next reboot.

## 17. Set up emulation

Plug the game drive from step 6 into the USB hub now. Give the OUYA ten seconds to notice it.

Menu: "Guided emulation setup, start to finish". Command:

```
./LibreOuya.sh emulation
```

This runs nine steps in order, asking before each one. What to answer and what each does:

### Step 1: the game library

`Step 1: set up the game library (where games and BIOS files live)?`: `y`.

It lists where games could live, with free space:

```
  1) /mnt/usbdrive/ROMs (prepared on a PC, vfat, 57.2 GB free)
  2) internal storage (/sdcard, 4.9 GB free)
```

Pick the one that says **prepared on a PC**: your drive from step 6. `/mnt/usbdrive` is where the OUYA mounts USB drives. Then `Use /mnt/usbdrive/ROMs as the library (folders the PC made stay as they are, missing ones are added)?`: `y`.

Your drive isn't listed? Unplug it, plug it back in, wait ten seconds, and run `./LibreOuya.sh library setup` on its own. Still missing: the OUYA can't read it, so reformat it as in 6.2.

### Step 2: RetroArch

`Step 2: install RetroArch?`: `y`. RetroArch is the program that runs nearly all the emulators ("cores") under one menu.

1. `Which build?`: pick the first, **F-Droid build**. F-Droid is an app store for open-source apps, and LibreOuya checks the download against F-Droid's published checksum.
2. It prints `Need F-Droid's repo index (tens of MB, cached for 7 days).` and asks `Download https://f-droid.org/repo/index-v2.json?`: `y`. That's F-Droid's catalogue; LibreOuya reads it to find the newest RetroArch that still runs on this OUYA.
3. `Download and verify it?`: `y`. It downloads and installs RetroArch.

### Step 3: point RetroArch at the library

`Step 3: point RetroArch (and PPSSPP) at the library?`: `y`.

1. RetroArch has to run once to create its settings file. `Start RetroArch on the TV now?`: `y`.
2. On the TV, wait for RetroArch's menu to appear, then quit it: in the main menu, choose **Quit RetroArch**.
3. On the PC, press Enter at `RetroArch has been opened once and closed`.
4. It lists the settings it will change, such as where to open games from and where to find BIOS files. Saves and save states stay on the OUYA's internal storage, so unplugging the drive never takes your progress with it.
5. `Also apply the OUYA performance settings (threaded video on, rewind, run-ahead and shaders off)?`: `y`. These are the settings that matter on hardware this old.
6. `Is the TV a plasma (or OLED)? Turns on RetroArch's menu screensaver after 2 minutes to avoid burn-in`: `y` for plasma and OLED TVs. Those can permanently keep the ghost of an image left on screen too long. LCD TVs don't need it.
7. It explains the OUYA controller's controls (see [Controls](#controls) below) and asks `Also let holding Start for 2 seconds open the menu? (a way back for other controllers, which have no OUYA button)`. `y` if you'll ever use a controller other than the OUYA's own. It does nothing to the OUYA controller.
8. `RetroArch menu style?`: **ozone** is the clean one made for TVs, **rgui** is the fastest. Pick ozone unless the menu feels slow.
9. `Write N change(s) to retroarch.cfg?`: `y`. The old settings file is backed up first.

### Step 4: cores

`Step 4: install RetroArch cores (needs root)?`: `y`. Each system needs its own core (emulator).

1. It lists every system and its recommended core, and asks `Install the recommended core for every system above?`. `y` installs all of them, which is simplest. `n` asks one system at a time.
2. It downloads each core from libretro's build server and lists a checksum for each for your records. The build server doesn't publish checksums of its own, so it asks once: `Install these N core(s) into RetroArch?`: `y`.
3. `Also install the core info files (core names, BIOS lists and file types RetroArch shows)?`: `y`. Without these, RetroArch shows cores by file name instead of their proper names.

### Step 5: standalone emulators

`Step 5: standalone emulators (PPSSPP, Mupen64Plus AE, your own APKs)?`: optional. These are separate apps that do a few systems a bit better than RetroArch on this hardware. It asks before each one (`Install PPSSPP (PSP; 2D and light 3D games)?` and so on). At `Path to a ScummVM, DraStic or other emulator APK (empty to skip)`, press Enter unless you've downloaded one.

If you installed PPSSPP: open it once on the TV and quit it, then run `./LibreOuya.sh library configure` again after this guided setup finishes. That sets PPSSPP to open in your drive's `psp` folder; it can only do that once PPSSPP has created its settings file.

### Steps 6 and 7: copying over the cable

`Step 6: copy games from this PC over the cable...?` and `Step 7: check and copy BIOS files...?`: answer `n` to both. Your games and BIOS files are already on the drive. (These are for people who'd rather copy over the cable than fill a drive on the PC.)

### Step 8: playlists

`Step 8: build RetroArch playlists from what is on the OUYA?`: `y`.

It reads the drive, builds one playlist per system with games, and lists them:

```
    Sony - PlayStation: 42 game(s), default core pcsx_rearmed
```

`Write N playlist(s) to /sdcard/RetroArch/playlists?`: `y`. Each playlist launches games with the right core, so in RetroArch you pick a system, pick a game, and play.

For box art, in RetroArch: **Main Menu > Online Updater > Playlist Thumbnails Updater**, then pick each playlist.

### Controls

RetroArch sets up the OUYA controller by itself. The controller has no Start or Select buttons, so the sticks stand in for them:

| OUYA controller | In games |
| --- | --- |
| O, U, Y, A | The face buttons |
| Click the right stick (R3) | Start |
| Click the left stick (L3) | Select |
| OUYA button | RetroArch's menu: save and load states, swap discs, quit the game |

RetroArch's own input screen labels R3 and L3 the other way round; the table is what they actually do. With another controller, hold Start for 2 seconds to open the menu, if you said yes to that above.

### Step 9: console mode

`Step 9 (optional): console mode, start RetroArch at every boot?`: `y` if you want the OUYA to come up straight into RetroArch, like a console. Quitting RetroArch drops you on the normal home screen. Needs step 16.

## 18. Install apps

Menu: "Install an app bundle from F-Droid". Command:

```
./LibreOuya.sh bundle
```

with no name lists the bundles. Install one with its name, for example:

```
./LibreOuya.sh bundle essentials
```

| Bundle | What's in it |
| --- | --- |
| `essentials` | A file manager, a lightweight launcher, and Firefox (the browser that works best on the OUYA) |
| `media` | VLC, for video files and media shared from other computers on your network |
| `games` | A few open-source games that work with the controller |
| `tools` | Terminal Emulator, and primitive ftpd for copying files to the OUYA over the network |
| `emulators` | PPSSPP and Mupen64Plus AE (same as step 17's step 5) |
| `streaming` | Moonlight, for playing games that run on your PC, streamed to the TV |

It asks before each app (`Install VLC media player?`), then `Download and verify it?`. LibreOuya picks the newest version of each app that still runs on the OUYA.

Apps that aren't OUYA games show up on the OUYA's home screen under **Make > Software**.

**Streaming PC games.** Moonlight shows your PC's games on the TV and sends the OUYA controller's buttons back. The PC needs [Sunshine](https://github.com/LizardByte/Sunshine) installed. Open Moonlight on the OUYA, pick your PC, and type the PIN it shows into Sunshine's web page on the PC (`https://localhost:47990`). In Moonlight's settings, start at 720p, 60 FPS, H.264 and about 10 Mbps. Plug the OUYA into your router with a network cable if you can; its Wi-Fi is 2.4 GHz only. The README's "PC games with Moonlight" section has more.

## 19. Optional: network adb

This lets LibreOuya reach the OUYA over the network, so later changes don't need the cable.

Menu: "Network adb: on". Command:

```
./LibreOuya.sh netadb on
```

`Turn it on?`: `y`. It takes effect after a reboot. Anyone on your home network can then reach adb on the OUYA, so only do this on a network you trust.

Find the OUYA's IP address, which you'll need to connect. On the TV it's under **Manage > Network**. Or, while the cable is still connected:

```
adb shell netcfg
```

`netcfg` lists the OUYA's network interfaces. The line starting with `eth0` (wired) or `wlan0` (Wi-Fi) and marked `UP` shows the address, like `192.168.1.50/24`. The address is the part before the `/`. Setting a DHCP reservation for the OUYA on your router keeps that address from changing.

Then, from any PC on the network:

```
./LibreOuya.sh connect 192.168.1.50
```

and use LibreOuya as usual.

## 20. Using it day to day

**Adding games.** Shut the OUYA down (or quit RetroArch), move the drive to your PC, copy the new games into their folders, then:

```
./LibreOuya.sh library check-usb /media/<your-username>/OUYAGAMES
```

Eject the drive, plug it back into the OUYA, and rebuild the playlists so the new games show up:

```
./LibreOuya.sh library playlists
```

**Backing up saves.** Copy RetroArch's and PPSSPP's saves to the PC now and then:

```
./LibreOuya.sh saves backup
```

`./LibreOuya.sh saves restore` puts a backup back.

**Seeing what's on the drive** from the OUYA's side:

```
./LibreOuya.sh library status
```

**Updating cores.** Run `./LibreOuya.sh cores` again every few months. Downloads older than 30 days are fetched fresh.

**Unplugging the drive.** Quit RetroArch first, and put the drive back in before starting RetroArch again, or its playlists point at games that aren't there.

**More.** The README covers the optional extras: the community game store (`store on`), a DNS ad blocker for your home network (`dns setup`), Alpine Linux running next to Android (`linux setup`), and custom Android ROMs (`roms`), up to Android 7.1 (`android7 install`, the riskiest step in LibreOuya).

## 21. Troubleshooting

**adb doesn't list the OUYA.** See the table in step 8. Nine times out of ten it's a charge-only cable.

**The setup wizard still says "Unable to connect".** Run `./LibreOuya.sh oobe` again and choose the hosts entry, then go back one screen on the TV and press Continue. Old guides pointed the hosts file at `178.254.13.17`, which no longer works; `oobe` replaces it.

**The recovery menu doesn't appear when pressing Home.** Try the Alt + PrtScn + i combination from step 11, or a wired keyboard: some wireless keyboards don't send those keys.

**`adb sideload` stops partway.** Read the TV before doing anything. If recovery shows an error, choose **apply update from ADB** again and rerun `./LibreOuya.sh flash-stock`. Use a different cable or USB port if it keeps stopping.

**A Superuser prompt is on the TV and nothing happens on the PC.** LibreOuya is waiting for you to allow it. Allow it on the TV.

**RetroArch doesn't show my games.** Run `./LibreOuya.sh library playlists` again, and check `./LibreOuya.sh library status` lists them. If a system shows 0, check the files on the PC with `library check-usb`.

**A game won't start.** Make sure its system's core is installed (`./LibreOuya.sh cores <system>`, for example `cores psx`), and for CD-based systems that its BIOS is in `ROMs/bios` (`check-usb` reports missing ones).

**A website or app can't connect.** `./LibreOuya.sh certs status`. If ISRG Root X1 is missing, `./LibreOuya.sh certs update`. Use Firefox from the `essentials` bundle for browsing.

**Something else.** Save a snapshot of the OUYA's logs to your PC:

```
./LibreOuya.sh logs
```

Together with the newest folder in `~/.local/state/libreouya/runs/`, that has everything needed to work out what went wrong. Nothing is uploaded anywhere.

**Undoing anything.** The README's "Rolling back" table lists how to undo every change LibreOuya makes.
