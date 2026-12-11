# Installing rMPaprika

Every step to a working installation: the server and the app on the reMarkable. Each step names the machine it runs
on, says what its commands do and ends with a check. Updating, the server's settings and what to look at when a
check fails are at the end.

## What you need

| | Needed | Where it is described |
|---|---|---|
| A reMarkable | A reMarkable in developer mode with xovi and AppLoad | [xovi extensions](https://github.com/asivery/rm-xovi-extensions), [AppLoad](https://github.com/asivery/rm-appload) |
| A Paprika account | Paprika 4 with cloud sync switched on in its apps | [Paprika](https://www.paprikaapp.com) |
| A server machine | Any machine that is always on, with Docker and its Compose plugin | [Docker Engine](https://docs.docker.com/engine/install/) |
| An address | An HTTPS address the reMarkable can reach, in front of the server's port 8080 | your reverse proxy |
| Optional | A MyScript developer account, for items added by pen | [MyScript Developer](https://developer.myscript.com) |

The README's compatibility table lists what has run on a device.

rMPaprika has been tested on the reMarkable Paper Pro Move only. On another model the steps may differ, and parts may not
work.

The machines are named `[server]` (the machine that runs Docker) and `[reMarkable]` (a shell on the reMarkable, over SSH).

## Step 1 `[server]` Folder, compose.yml and .env

```sh
mkdir -p ~/rmpaprika/state && cd ~/rmpaprika
sudo chown 1994:1994 state
```

`mkdir -p` makes the service's folder and the folder the server keeps its memory in;
[`chown`](https://www.gnu.org/software/coreutils/manual/html_node/chown-invocation.html) gives that one to user
1994, the unprivileged user the container runs as.

Copy [`deploy/compose.example.yml`](../deploy/compose.example.yml) to `~/rmpaprika/compose.yml` and set `TZ` to your
time zone. Then create `.env`:

```sh
umask 077
vi .env
umask 022
```

[`umask 077`](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/umask.html) makes the file the editor
creates readable by you alone; `umask 022` puts the usual setting back. Give `.env` the content of
[`deploy/env.example`](../deploy/env.example) and fill in the Paprika login and `RMPAPRIKA_API_TOKEN`, a password
of 32 or more letters and digits from your password manager.

**Check:** `docker compose config >/dev/null && echo "compose OK"` prints `compose OK`
([`config`](https://docs.docker.com/reference/cli/docker/compose/config/) reads the file and reports a mistake in
it), and `ls -l .env` starts with `-rw-------`.

## Step 2 `[server]` Start the server

```sh
docker compose up -d
docker compose logs -f --tail 30 rmpaprika
```

[`up -d`](https://docs.docker.com/reference/cli/docker/compose/up/) fetches the image and starts the server in the
background; [`logs -f`](https://docs.docker.com/reference/cli/docker/compose/logs/) follows what it prints (Ctrl+C
stops following, not the container).

**Check:** the log's first line reads `rMPaprika Server <version> started`, and no line says the login failed.
`curl http://127.0.0.1:8080/api/health` answers `{"ok": true}`.

## Step 3 The address

Put your reverse proxy in front of the server's port 8080 under a name the reMarkable can resolve, with HTTPS, for
example `rmpaprika.example.com`. The API is meant for your own network or a private one: nothing but the reMarkable
needs to reach it.

**Check:** from another machine, `curl https://rmpaprika.example.com/api/health` answers `{"ok": true}`.

## Step 4 `[reMarkable]` The app

Write the address and the token of Step 1 into the app's settings file:

```sh
mkdir -p /home/root/.config/rmpaprika
vi /home/root/.config/rmpaprika/config.qml
chmod 600 /home/root/.config/rmpaprika/config.qml
```

The file's content is [`remarkable/rmpaprika/config.example.qml`](../remarkable/rmpaprika/config.example.qml) with your
address and token. `chmod 600` keeps the token readable by the reMarkable's own user only.

Download `rmpaprika-<version>-remarkable.zip` from the
[latest release](https://github.com/MaymiPR/rMPaprika/releases/latest), unpack it, and copy its `rmpaprika` folder
into `/home/root/xovi/exthome/appload/` on the reMarkable.

**Check:** AppLoad's list shows **rMPaprika**. Open it: the pantry and your grocery lists appear. Tick an item; a
moment later it is ticked in Paprika on your phone.

## Updating

| Part | How |
|---|---|
| Server | `docker compose up -d` in its folder: `pull_policy: always` fetches the newest release. The log's first line names the new version |
| reMarkable | Replace the `rmpaprika` folder with the one from the new release and open the app again |

## Settings of the server

Secrets are set in `.env`; the others under `environment:` in `compose.yml`, in the list form `- NAME=value`.

| Variable | Default | Meaning |
|---|---|---|
| `PAPRIKA_EMAIL`, `PAPRIKA_PASSWORD` | none | The login of the Paprika account |
| `RMPAPRIKA_API_TOKEN` | empty | Password for the API. Under 32 characters the API stays off |
| `MYSCRIPT_APPLICATION_KEY`, `MYSCRIPT_HMAC_KEY` | empty | Keys for reading handwritten items |
| `HANDWRITING_LANG` | `en_US` | The language handwriting is read in |
| `PAPRIKA_INTERVAL_SECONDS` | 60 | Seconds between questions to Paprika while the app is open; at least 15 |
| `PAPRIKA_IDLE_SECONDS` | 900 | The same while the app is closed; at least 60 |
| `FLUSH_SECONDS` | 2 | Taps are sent to Paprika together after this many seconds |
| `TZ` | UTC | The time zone of the times in the log |
| `KUMA_PUSH_URL` | empty | An Uptime Kuma push address, called after a good pass, at most once a minute |

## When a check fails

| Sign | Look at |
|---|---|
| The server stops at once | `docker compose logs rmpaprika`: the login is missing from `.env`, or Paprika refused it |
| The app says it cannot reach the server | The health address of Step 3 from another machine; then the address in `config.qml` (no slash at the end) |
| The app says the token is wrong | The token in `config.qml` against `RMPAPRIKA_API_TOKEN` in `.env`; restart the server after changing `.env` |
| Changes take minutes to arrive | The log says Paprika asked for fewer requests; the server slows down and speeds up again by itself |
| Nothing works after a Paprika update | `docker compose exec rmpaprika python /app/tools/paprika_check.py` tests the addresses the server uses |
