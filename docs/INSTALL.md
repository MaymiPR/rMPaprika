# Installing rmPaprika

Every step to a working installation of the app on the reMarkable. Each step names where it happens and ends with a
check. Updating and what to look at when a check fails are at the end.

## What you need

| | Needed | Where it is described |
|---|---|---|
| A reMarkable | A reMarkable in developer mode with xovi and AppLoad | [xovi extensions](https://github.com/asivery/rm-xovi-extensions), [AppLoad](https://github.com/asivery/rm-appload) |
| A Paprika account | Paprika 4 with cloud sync switched on in its apps | [Paprika](https://www.paprikaapp.com) |
| The server | [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs), at an address the reMarkable can reach. Its Paprika integration is the server of this app | [its README](https://github.com/MaymiPR/rmfakecloud-rs#readme) |
| Optional: the Keep awake mod | Keeps the screen on while a timer runs; the app's setting for it is greyed without the mod | [rmKeepAwake](https://github.com/MaymiPR/rmKeepAwake) |
| A computer | With [ssh](https://man.openbsd.org/ssh), [scp](https://man.openbsd.org/scp) and [tar](https://man.freebsd.org/cgi/man.cgi?query=bsdtar), to copy the app to the reMarkable | |

The README's "Tested on" note says what has run on a device.

rmPaprika has been tested on the reMarkable Paper Pro Move only. On another model the steps may differ, and parts may not
work.

The places are named `[web app]` (the web app of rmfakecloud-rs, in a browser), `[computer]` (a terminal on the
computer) and `[reMarkable]`.

## Step 1 `[web app]` Connect Paprika

Open **Integrations**, **Add integration**, kind **Paprika (pantry and groceries)**. Enter the e-mail address and the
password of the Paprika account (in a Paprika app: **Settings**, **Cloud Sync**), then **Connect Paprika**.

**Check:** the Paprika page opens with a filled dot before its name, with the number of items in the pantry and
on each list.

## Step 2 `[web app]` The app and its settings file

A tablet linked to the server (**Devices**, **Link**) needs neither this step nor the next: on the Paprika page,
open **The app on the reMarkable** and choose **Install** beside **rmPaprika app**, under **On the tablet**. The
server downloads the app from its release, checks it against its sha256, writes it and a new `config.qml` on the
tablet, and restarts the interface. Then go on with Step 4.

Without the link, on the Paprika page, in the guide **Setup** under **The app on the reMarkable**:

1. **Download rmPaprika** saves `rmpaprika-<version>-remarkable.zip`, the release of the app that server is made
   for.
2. **Download config.qml** saves the app's settings file: the server's address followed by `/paprika`, and a token
   made for the app. The token is shown once.

**Check:** both files are in the downloads folder.

## Step 3 `[computer]` Copy both to the reMarkable

The guide's third step shows the commands with your reMarkable's address filled in (`10.11.99.1` over the USB
cable). They unpack the zip, make the two folders on the reMarkable, copy the app and the settings file, and keep
the settings file readable by the reMarkable's own user only:

```sh
cd ~/Downloads
tar -xf rmpaprika-<version>-remarkable.zip
ssh root@10.11.99.1 "mkdir -p /home/root/.config/rmpaprika /home/root/xovi/exthome/appload"
scp -r rmpaprika root@10.11.99.1:/home/root/xovi/exthome/appload/
scp config.qml root@10.11.99.1:/home/root/.config/rmpaprika/config.qml
ssh root@10.11.99.1 "chmod 600 /home/root/.config/rmpaprika/config.qml"
```

They ask for the reMarkable's SSH password (under **Settings**, **Help**, **About**, **Copyrights and licenses**).
The `tar` of Windows and macOS opens a zip; on Linux, use [unzip](https://linux.die.net/man/1/unzip) for the second
line.

**Check:** the last command ends without an error.

## Step 4 `[reMarkable]` Open the app

Open **rmPaprika** from AppLoad's list. If it was open, close it and open it again.

**Check:** the pantry and your grocery lists appear. Tick an item; a moment later it is ticked in Paprika on your
phone. On the Paprika page, the guide is marked done.

## The sidebar entry, instead of AppLoad

On reMarkable software 3.29.1 the app can open from an entry **Paprika** in the reMarkable's own sidebar, below the
integrations, with no AppLoad. It is the default there, and it replaces the AppLoad copy: keep one of the two, so the
tablet never shows two copies of the app at different versions. It needs xovi with qt-resource-rebuilder, and the settings file of Step 3. The
release's `rmpaprika-<version>-sidebar.zip` holds a folder `rmpaprika` and the patch `rmpaprika-sidebar-3.29.qmd`.
Unzip it and, in that folder, run:

```sh
ssh root@10.11.99.1 "mkdir -p /home/root/.local/share /home/root/xovi/exthome/qt-resource-rebuilder"
scp -r rmpaprika root@10.11.99.1:/home/root/.local/share/
scp rmpaprika-sidebar-3.29.qmd root@10.11.99.1:/home/root/xovi/exthome/qt-resource-rebuilder/
ssh root@10.11.99.1 "rm -rf /home/root/xovi/exthome/appload/rmpaprika && /home/root/xovi/start"
```

The last command removes the AppLoad copy, if there is one, and restarts the reMarkable's interface with the patch.

**Check:** the sidebar (the menu button at the top left) shows **Paprika**; it opens the lists over the file list, and
the app's X brings the file list back as it was.

To remove the entry, if the interface misbehaves:

```sh
ssh root@10.11.99.1 "rm /home/root/xovi/exthome/qt-resource-rebuilder/rmpaprika-sidebar-3.29.qmd && /home/root/xovi/start"
```

The patch is for 3.29.1 only; after a software update, remove it until a patch for the new version exists.

## Updating

| Part | How |
|---|---|
| The app | Steps 2 and 3 with the new zip; the settings file stays. The app's settings screen names its version |
| The server | As [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs#readme) describes; its Paprika page then offers the app that goes with it |

## The settings file

`/home/root/.config/rmpaprika/config.qml` holds `url`, `token` and the starting values of the three choices on the
app's settings screen, `tickedLast`, `scrolling` and `awakeTimers`; a choice made in the app wins.
[`config.example.qml`](../remarkable/rmpaprika/config.example.qml) shows it. How often Paprika is asked, and the
Paprika login, are set on the server's Paprika page ([its guide](https://github.com/MaymiPR/rmfakecloud-rs/blob/main/docs/usage/paprika.md)).

## When a check fails

| Sign | Look at |
|---|---|
| The app says the settings file is missing or broken | Step 3: `config.qml` is in `/home/root/.config/rmpaprika/` |
| The app says it cannot reach the server | The server's address from the reMarkable's network; then `url` in `config.qml`: the address followed by `/paprika`, no slash at the end |
| The app says the token is wrong | A newer token was made on the Paprika page: copy the `config.qml` downloaded last |
| Changes take minutes to arrive | The Paprika page says Paprika asked for a pause; the server slows down and speeds up again by itself |
| The pantry has no **+ Add item** box | The server is older than the app: update rmfakecloud-rs |
