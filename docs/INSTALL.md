# Installing rMPaprika

Every step to a working installation of the app on the reMarkable. Each step names where it happens and ends with a
check. Updating and what to look at when a check fails are at the end.

## What you need

| | Needed | Where it is described |
|---|---|---|
| A reMarkable | A reMarkable in developer mode with xovi and AppLoad | [xovi extensions](https://github.com/asivery/rm-xovi-extensions), [AppLoad](https://github.com/asivery/rm-appload) |
| A Paprika account | Paprika 4 with cloud sync switched on in its apps | [Paprika](https://www.paprikaapp.com) |
| The server | [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs), at an address the reMarkable can reach. Its Paprika integration is the server of this app | [its README](https://github.com/MaymiPR/rmfakecloud-rs#readme) |
| A computer | With [ssh](https://man.openbsd.org/ssh), [scp](https://man.openbsd.org/scp) and [tar](https://man.freebsd.org/cgi/man.cgi?query=bsdtar), to copy the app to the reMarkable | |

The README's compatibility table lists what has run on a device.

rMPaprika has been tested on the reMarkable Paper Pro Move only. On another model the steps may differ, and parts may not
work.

The places are named `[web app]` (the web app of rmfakecloud-rs, in a browser), `[computer]` (a terminal on the
computer) and `[reMarkable]`.

## Step 1 `[web app]` Connect Paprika

Open **Integrations**, **Add integration**, kind **Paprika (pantry and groceries)**. Enter the e-mail address and the
password of the Paprika account (in a Paprika app: **Settings**, **Cloud Sync**), then **Connect Paprika**.

**Check:** the Paprika page opens and says **Running**, with the number of items in the pantry and on each list.

## Step 2 `[web app]` The app and its settings file

On the Paprika page, in the guide **The app on the reMarkable**:

1. **Download rMPaprika** saves `rmpaprika-<version>-remarkable.zip`, the release of the app that server is made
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

Open **rMPaprika** from AppLoad's list. If it was open, close it and open it again.

**Check:** the pantry and your grocery lists appear. Tick an item; a moment later it is ticked in Paprika on your
phone. On the Paprika page, the guide is marked done.

## Updating

| Part | How |
|---|---|
| The app | Steps 2 and 3 with the new zip; the settings file stays. The app's settings screen names its version |
| The server | As [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs#readme) describes; its Paprika page then offers the app that goes with it |

## The settings file

`/home/root/.config/rmpaprika/config.qml` holds `url`, `token` and the starting values of the two choices on the
app's settings screen, `tickedLast` and `scrolling`; a choice made in the app wins.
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
