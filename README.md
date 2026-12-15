 [![Paypal Donate](https://www.paypalobjects.com/en_US/i/btn/btn_donate_SM.gif)](https://www.paypal.com/donate/?hosted_button_id=SVZHLRTQ6H4VL)
# SWBF Classic / Classic Collection Dedicated Server Launcher

A PowerShell launcher that starts and looks after your dedicated server for
**Star Wars Battlefront (Classic, 2004)** or the **Star Wars Battlefront Classic Collection** on Steam.

It is based on the script the Classic Hub has been using for its 1000 ticket servers since day one: https://discord.gg/MENWbnEuvF
Feel free to join the discord and play with others.

**What it does for you**

* **Starts the server** through Steam with your server settings and map rotation.
* **Recovers crashes**: if the server process disappears it is started again automatically. If it does not come up, the launcher keeps trying with increasing pauses.
* **Restarts daily** at a fixed time (the game server tends to freeze after running for a long time) and counts down on Discord.
* **Announces changes**: edit `server.config` or `maps.config` while the server is running - the launcher posts what changed (maps added/removed, tickets, bots, ...) and uses the new settings at the next restart.
* **Runs unattended as a service** (Windows Task Scheduler), survives reboots and writes log files.
* Works with **Windows PowerShell 5.1** (built into Windows) and **PowerShell 7**.

---

## Contents

1. [Requirements](#requirements)
2. [Quick start](#quick-start)
3. [Installing and updating](#installing-and-updating)
4. [Configuring the server: server.config and maps.config](#configuring-the-server-serverconfig-and-mapsconfig)
5. [Configuring the launcher: launcher.config.json](#configuring-the-launcher-launcherconfigjson)
6. [Starting the launcher manually](#starting-the-launcher-manually)
7. [Running the launcher as a service](#running-the-launcher-as-a-service)
8. [How the launcher works](#how-the-launcher-works)
9. [Discord integration](#discord-integration)
10. [Logs and troubleshooting](#logs-and-troubleshooting)
11. [FAQ](#faq)
12. [Development](#development)
13. [Changelog](#changelog)

---

## Requirements

* Windows 10/11 or Windows Server 2016 or newer.
* Steam installed and **logged in** with an account that owns the game (Classic 2004: app `1058020`, Classic Collection: app `2446550`).
* The game installed through Steam. Start it once manually so Steam has finished all first-start dialogs.
* Windows PowerShell 5.1 (preinstalled) or PowerShell 7.

---

## Quick start

1. Download the latest release zip from the [Releases page](../../releases) and extract it, e.g. to `C:\Downloads\SWBF1ClassicServerLauncher_2.0.0`.
2. Open PowerShell in that folder and run the installer:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\installOrUpdate.ps1
   ```
   Enter the folder where the launcher should live, e.g. `C:\SWBF\Launcher`, and confirm with `Y`.
3. Open `C:\SWBF\Launcher\launcher.config.json` in a text editor and set at least:
   * `steamFolder` - the folder that contains `steam.exe`
   * `launchOptions.game` - `classic` or `classicCollection`
   * `launchOptions.autoRestart.restartTime` - when the server should restart every day
4. Edit `server.config` (server name, players, bots, ...) and `maps.config` (map rotation) - see [below](#configuring-the-server-serverconfig-and-mapsconfig).
5. Optional: set up [Discord](#discord-integration).
6. Start it:
   * just once in a console: `powershell -ExecutionPolicy Bypass -File C:\SWBF\Launcher\launcher.ps1`
   * or permanently as a service (recommended for a server machine):
     ```powershell
     powershell -ExecutionPolicy Bypass -File .\installOrUpdate.ps1 -TargetDirectory C:\SWBF\Launcher -InstallService -StartService
     ```
7. Watch `C:\SWBF\Launcher\logs\launcher-<date>.log` to see what the launcher does.

---

## Installing and updating

The same script, `installOrUpdate.ps1`, is used for the first installation and for every update.
Always run it from the **extracted release folder** (not from the installation folder).

### What the installer does

| Step | First installation | Update |
| ---- | ------------------ | ------ |
| `launcher.ps1`, `SWBFLauncher.psm1` | copied | replaced with the new version |
| `launcher.config.json` | copied with default values | **your values are kept**; settings introduced by the new version are added; a backup `launcher.config.json.<date-time>.bak` is created first; outdated setting names are migrated (e.g. `webookUrl` -> `webhookUrl`) |
| `server.config`, `maps.config` | copied with example values | never touched |
| Launcher running as a service | - | stopped before copying and started again afterwards; **the game server keeps running** and is taken over by the new launcher |
| Downloaded files | "unblocked" so Windows allows running them | same |

If the installer finds settings in your `launcher.config.json` that the new version does not know any more,
it prints a warning - you can remove those settings, they are ignored.

### Installer options

| Option | Description |
| ------ | ----------- |
| `-TargetDirectory <folder>` | Installation folder. Without it the installer asks for it. |
| `-Force` | Do not ask any questions. Needs `-TargetDirectory`. Useful for scripts. |
| `-InstallService` | Register the launcher as a service (scheduled task), see [Running as a service](#running-the-launcher-as-a-service). |
| `-ServiceTrigger AtLogOn\|AtStartup` | When the service starts. Default `AtLogOn`. |
| `-ServiceUser <DOMAIN\user>` | Windows user the service runs as. Default: the current user. |
| `-StartService` | Start the service right after installing. |
| `-UninstallService` | Stop and remove the service. Files and the game server are not touched. |
| `-WhatIf` | Only show what would be done, change nothing. |

Examples:

```powershell
# interactive installation / update
.\installOrUpdate.ps1

# update an existing installation without questions
.\installOrUpdate.ps1 -TargetDirectory C:\SWBF\Launcher -Force

# install and run as a service
.\installOrUpdate.ps1 -TargetDirectory C:\SWBF\Launcher -InstallService -StartService

# see what an update would do
.\installOrUpdate.ps1 -TargetDirectory C:\SWBF\Launcher -WhatIf

# remove the service
.\installOrUpdate.ps1 -UninstallService
```

### "Running scripts is disabled on this system"

Windows blocks PowerShell scripts by default. Either start each script with
`powershell -ExecutionPolicy Bypass -File <script>` (as shown above), or allow local scripts once for your user:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

The service created by the installer always starts the launcher with `-ExecutionPolicy Bypass`, so it is not affected.

---

## Configuring the server: server.config and maps.config

Both files are plain text files in the launcher folder. You can change them at any time, also while the server is running -
see [Config changes](#config-changes-while-the-server-is-running).

Both files may be split over several lines and may contain comment lines starting with `#`. Empty lines are ignored.

### server.config - the server arguments

Contains the command line arguments for the dedicated server, each starting with `/`. Example (the file that ships with the launcher):

```
/win /norender /playercount 1 /adminpw admin123 /randomize /noteamdamage /autonet dedicated /resolution 320 240 /nosound /noaim /tps 46 /gamename MyHothOnly-Server /playerlimit 64 /netplayers 64 /playercount 0 /bots 30 /difficulty 2 /throttle 3072 /spawn 5
```

Commonly used arguments:

| Argument | Meaning |
| -------- | ------- |
| `/autonet dedicated` | Run as dedicated server (required) |
| `/win /norender /nosound /resolution 320 240` | Small window, no rendering, no sound - saves resources on the server |
| `/gamename <name>` | Server name shown in the server browser and used in Discord messages. Put names with spaces in quotes: `/gamename "My Server"` |
| `/adminpw <password>` | Admin password. **Change it!** It is never written to logs or Discord. |
| `/playerlimit <n>`, `/netplayers <n>` | Maximum players |
| `/playercount <n>` | Minimum players to start a map |
| `/bots <n>` | Bots per team |
| `/difficulty <n>` | Bot difficulty |
| `/tps <n>` | Server ticks per second |
| `/throttle <n>` | Network throttle |
| `/spawn <seconds>` | Spawn protection |
| `/randomize` | Play the map rotation in random order |
| `/noteamdamage` | No team damage |
| `/noaim` | No aim assist |

See the Steam community guides for the complete list of arguments.

> **Classic Collection:** the argument `/bf1` (or `/bf2` for Battlefront II) is mandatory and must come first.
> The launcher adds it automatically if it is missing (setting `gameConfigs.classicCollection.defaultArguments`).

### maps.config - the map rotation

The rotation is a list of `<map> <tickets side A> <tickets side B>` entries:

```
# 1000 ticket Hoth, then Endor, then Hoth again
hot1i 1000 1000
end1a 500 500
hot1i 1000 1000
```

A map can appear several times. If an entry is incomplete (e.g. tickets missing) the launcher refuses the file and keeps the last valid rotation (see logs).

Map names of SWBF 1:

| Map Short Name | Map Fullname                 |
| -------------- | ---------------------------- |
| bes1a          | Bespin: Platforms GCW        |
| bes1r          | Bespin: Platforms CW         |
| bes2a          | Bespin: Cloud City GCW       |
| bes2r          | Bespin: Cloud City CW        |
| end1a          | Endor: Bunker                |
| geo1r          | Geonosis: Spire              |
| hot1i          | Hoth: Echo Base              |
| kam1c          | Kamino: Tipoca City          |
| kas1c          | Kashyyyk: Islands CW         |
| kas1i          | Kashyyyk: Islands GCW        |
| kas2c          | Kashyyyk: Docks CW           |
| kas2i          | Kashyyyk: Docks GCW          |
| nab1c          | Naboo: Plains CW             |
| nab1i          | Naboo: Plains GCW            |
| nab2a          | Naboo: Theed GCW             |
| nab2c          | Naboo: Theed CW              |
| rhn1i          | Rhen Var: Harbor GCW         |
| rhn1r          | Rhen Var: Harbor CW          |
| rhn2a          | Rhen Var: Citadel GCW        |
| rhn2c          | Rhen Var: Citadel CW         |
| tat1i          | Tatooine: Dune Sea GCW       |
| tat1r          | Tatooine: Dune Sea CW        |
| tat2i          | Tatooine: Mos Eisley GCW     |
| tat2r          | Tatooine: Mos Eisley CW      |
| tat3a          | Tatooine: Jabba's Palace GCW |
| tat3c          | Tatooine: Jabba's Palace CW  |
| yav1c          | Yavin IV: Temple CW          |
| yav1i          | Yavin IV: Temple GCW         |
| yav2i          | Yavin IV: Arena GCW          |
| yav2r          | Yavin IV: Arena CW           |

Modded maps work too. To show a readable name for them on Discord, add them to `additionalMapTranslations` (see below).

---

## Configuring the launcher: launcher.config.json

`launcher.config.json` controls the launcher itself. It is a JSON file: keep the quotes, commas and braces intact
(a JSON validator or an editor like VS Code helps). If the file is invalid, the launcher does not start and the log
tells you which setting is wrong.

Changes to this file are read when the launcher starts. Restart the launcher (or the service) after editing it - the game server can keep running.

Settings that are missing in your file use their default value.

### Complete default file

```json
{
    "steamFolder": "C:\\Program Files (x86)\\Steam",
    "additionalMapTranslations": {
        "classic": {},
        "classicCollection": {}
    },
    "gameConfigs": {
        "classic": {
            "gameFolderSuffix": "Star Wars Battlefront (Classic 2004)\\GameData",
            "executable": "Battlefront.exe",
            "appID": "1058020"
        },
        "classicCollection": {
            "gameFolderSuffix": "Battle",
            "executable": "Battlefront.exe",
            "defaultArguments": "/bf1",
            "appID": "2446550"
        }
    },
    "launchOptions": {
        "game": "classic",
        "recoverAfterSeconds": 5,
        "maxRecoverDelaySeconds": 300,
        "startupTimeoutSeconds": 180,
        "stopTimeoutSeconds": 30,
        "checkIntervalSeconds": 30,
        "configCheckIntervalSeconds": 60,
        "notifyRecoveryFailedAfterAttempts": 3,
        "discord": {
            "enabled": false,
            "webhookUrl": "https://discord.com/api/webhooks/1234567890/<token>",
            "announcements": {
                "serverCrash": true,
                "serverRestart": true,
                "configChange": true
            },
            "textTemplates": {
                "serverCrash": "Server `{serverName}` crashed. Recovering it in {recoverSeconds} seconds.",
                "serverRecovered": "Server `{serverName}` recovered from crash.",
                "serverRecoveryFailed": "Server `{serverName}` could not be recovered after {attempts} attempts. The launcher keeps trying.",
                "serverRestart": "Server `{serverName}` will restart in {minutesTillRestart} minutes (@{restartTime} {timeZone})!",
                "serverRestartingNow": "Server `{serverName}` will restart **now**. Please be patient as the server can be unavailable for a few minutes!",
                "configChange": "Server `{serverName}` config has been changed:\n\n{changes}\nChanges apply at next restart."
            },
            "changeDetection": {
                "maps": true,
                "arguments": true
            }
        },
        "autoRestart": {
            "enabled": true,
            "restartTime": "06:00",
            "timeZone": "CET",
            "announceMinutesBefore": [60, 30, 15, 10, 5, 1]
        }
    },
    "logging": {
        "directory": "logs",
        "retentionDays": 14
    }
}
```

> In JSON a backslash must be written twice: `C:\\Program Files (x86)\\Steam`.

### General settings

| Setting | Default | Description |
| ------- | ------- | ----------- |
| `steamFolder` | `C:\Program Files (x86)\Steam` | Folder that contains `steam.exe`. The server is started through Steam. |
| `launchOptions.game` | `classic` | Which entry of `gameConfigs` is used: `classic` (Battlefront 2004) or `classicCollection`. |
| `additionalMapTranslations.<game>` | empty | Readable names for maps that are not in the built-in list (modded maps), used in Discord messages. Example: `"classic": { "mymap1": "My Custom Map" }`. Can also override built-in names. |

### gameConfigs - how the game is found

You normally do not need to change these. They are needed to find the running server process and to start the right game.

| Setting | Description |
| ------- | ----------- |
| `gameFolderSuffix` | The unique end of the game folder path. The launcher recognises the server process by `<gameFolderSuffix>\<executable>` in its path. |
| `executable` | File name of the server executable. |
| `appID` | Steam app id used for `steam.exe -applaunch`. |
| `defaultArguments` | Arguments that are always needed for this game and added in front of `server.config` if missing (`/bf1` for the Classic Collection). Optional. |

You can add your own entries (e.g. for Battlefront II Classic) and select them with `launchOptions.game`.

### Monitoring and crash recovery

| Setting | Default | Description |
| ------- | ------- | ----------- |
| `recoverAfterSeconds` | `5` | Pause between detecting a crash and starting the server again. |
| `startupTimeoutSeconds` | `180` | How long a (re)start may take. If the server process does not appear within this time, the start counts as failed and is retried. Increase it on slow machines. |
| `maxRecoverDelaySeconds` | `300` | After failed starts the pause before the next attempt doubles (5 s, 10 s, 20 s, ...) up to this value - so a broken setup does not hammer Steam. |
| `notifyRecoveryFailedAfterAttempts` | `3` | After this many failed starts in a row the Discord message `serverRecoveryFailed` is posted (once per incident). |
| `stopTimeoutSeconds` | `30` | At the daily restart: how long to wait for the server to exit before starting it again. |
| `checkIntervalSeconds` | `30` | How often the launcher checks whether the server is running. |
| `configCheckIntervalSeconds` | `60` | How often `server.config` and `maps.config` are checked for changes. |

### autoRestart - the daily restart

| Setting | Default | Description |
| ------- | ------- | ----------- |
| `enabled` | `true` | Turns the daily restart on or off. |
| `restartTime` | `06:00` | Time of day in 24h format `HH:mm`, in the time zone of the computer. Pick a time with few players. |
| `timeZone` | `CET` | Only shown in Discord messages, e.g. `@06:00 CET`. It does not change when the restart happens. |
| `announceMinutesBefore` | `[60, 30, 15, 10, 5, 1]` | Minutes before the restart at which the countdown message `serverRestart` is posted. If the launcher starts in the middle (e.g. 20 minutes before), it posts once right away and continues with the remaining steps. |

### discord - notifications

| Setting | Default | Description |
| ------- | ------- | ----------- |
| `enabled` | `false` | Turns all Discord messages on or off. |
| `webhookUrl` | placeholder | The webhook URL of your Discord channel, see [Setting up the webhook](#setting-up-the-webhook). |
| `announcements.serverCrash` | `true` | Post crash, recovered and recovery-failed messages. |
| `announcements.serverRestart` | `true` | Post the restart countdown and the "restarting now" message. |
| `announcements.configChange` | `true` | Post changes of `server.config` / `maps.config`. |
| `changeDetection.maps` | `true` | List map changes in the `configChange` message. |
| `changeDetection.arguments` | `true` | List server argument changes in the `configChange` message. |
| `textTemplates.*` | see above | The message texts, see [Discord messages](#discord-messages). |

### logging

| Setting | Default | Description |
| ------- | ------- | ----------- |
| `directory` | `logs` | Folder for the log files. A relative path is relative to the launcher folder. |
| `retentionDays` | `14` | Log files older than this are deleted. `0` keeps all files. |

---

## Starting the launcher manually

```powershell
powershell -ExecutionPolicy Bypass -File C:\SWBF\Launcher\launcher.ps1
```

* The console shows what happens; the same lines go to the log file.
* Add `-Verbose` to also see the detailed lines (every check, Discord messages that were not sent because Discord is disabled, ...).
* Stop the launcher with `Ctrl+C` or by closing the window. **This does not stop the game server.** When the launcher is started again, it finds the running server and takes it over.
* Only one launcher can run per installation folder. A second start exits right away with a message - this prevents two launchers from starting two servers.

---

## Running the launcher as a service

On a server machine you want the launcher to start on its own after a reboot and to keep running without an open window.
The installer sets this up for you:

```powershell
.\installOrUpdate.ps1 -TargetDirectory C:\SWBF\Launcher -InstallService -StartService
```

### What is created

A Windows **scheduled task** named `SWBF Classic Server Launcher` in the Task Scheduler folder `\SWBF\`. It

* starts the launcher hidden (no console window) as your Windows user,
* runs it without time limit,
* checks every 5 minutes whether the launcher is still running and starts it again if not (a running launcher is left alone),
* also starts it again if it fails.

**Why a scheduled task and not a "real" Windows service?** Steam and the game need a normal Windows user with their
Steam login, and Steam works most reliably with a desktop session. Windows services run in a separate, invisible
session without desktop. The Task Scheduler is the Windows built-in way to run a script automatically as a specific
user - no extra tools needed.

### Start modes

| `-ServiceTrigger` | Starts | Recommended for |
| ----------------- | ------ | --------------- |
| `AtLogOn` (default) | when the user logs on to Windows | Almost everyone. On a dedicated machine turn on **automatic sign-in** for that user (e.g. with [Sysinternals Autologon](https://learn.microsoft.com/sysinternals/downloads/autologon)) so the server comes back after a reboot without anybody logging in. Lock the screen afterwards if you like - the session keeps running. |
| `AtStartup` | at boot, before anybody logs on | Experienced users. Needs an **administrator** PowerShell for installation. The launcher runs without a desktop session; depending on your setup Steam may not start the game there. Test it (watch the logs) before relying on it. |

The service runs as the user that ran the installer. Use `-ServiceUser DOMAIN\user` to choose another one (needs an
administrator PowerShell). It must be the Windows user that is logged in to Steam.

### Managing the service

```powershell
# status
Get-ScheduledTask -TaskPath '\SWBF\' -TaskName 'SWBF Classic Server Launcher'

# start / stop the launcher (stopping does NOT stop the game server)
Start-ScheduledTask -TaskPath '\SWBF\' -TaskName 'SWBF Classic Server Launcher'
Stop-ScheduledTask  -TaskPath '\SWBF\' -TaskName 'SWBF Classic Server Launcher'

# remove the service
.\installOrUpdate.ps1 -UninstallService
```

You can also use the Task Scheduler app (`taskschd.msc`) -> folder `SWBF`.

After changing `launcher.config.json`, stop and start the task. To update the launcher just run the installer of the
new version - it stops and restarts the task by itself.

---

## How the launcher works

### Start

1. Reads and checks `launcher.config.json`, `server.config` and `maps.config`. If something is wrong it stops with a clear message in the log.
2. If the server is already running (e.g. the launcher was restarted) it takes over that server. Otherwise it starts the server via `steam.exe -silent -applaunch <appID> <server.config> <maps.config>`.
3. Waits until the server process appears (`startupTimeoutSeconds`) and then monitors it every `checkIntervalSeconds`.

### Crash recovery

```
server process gone
  -> Discord: serverCrash
  -> wait recoverAfterSeconds
  -> start server, wait up to startupTimeoutSeconds
       server is up      -> Discord: serverRecovered
       server not up     -> retry after 5 s, 10 s, 20 s ... (max maxRecoverDelaySeconds)
                            after notifyRecoveryFailedAfterAttempts failures -> Discord: serverRecoveryFailed (once)
                            ... continues until the server is up -> Discord: serverRecovered
```

Each crash produces exactly one crash message and one recovered message.

### Daily restart

* At the minutes in `announceMinutesBefore` the countdown `serverRestart` is posted.
* At `restartTime` the message `serverRestartingNow` is posted, the server is closed (and killed if it does not exit within `stopTimeoutSeconds`) and started again with the current `server.config` / `maps.config`.
* If the server was down (crash) at the restart time, that restart is skipped - it is being started anyway.

### Config changes while the server is running

Every `configCheckIntervalSeconds` the launcher reads `server.config` and `maps.config`. If something changed:

* The change is **remembered and used at the next start** (daily restart or crash recovery). The running server is not interrupted.
* The `configChange` message lists what changed compared to the last known version (see [example](#example-config-change-message)).
* Only changes to well known arguments are listed (server name, players, bots, tps, ...). The admin password and technical arguments are never posted, but every change is applied.
* If the changed file is invalid (e.g. a map without tickets) it is ignored, a warning is written to the log and the last valid version stays active. Fix the file and the launcher picks it up.

---

## Discord integration

The launcher posts to a Discord channel through a **webhook** - no bot needed.

### Setting up the webhook

1. Go to your discord server
2. Click on the arrow next to the server name (very top)

   This dropdown should appear:
   ![Dropdown](docs/image01.png)

3. Now click on `Server Settings`
4. Below `Apps` click on `Integrations`
5. Now select `Webhooks`
6. Create your webhook:
   ![Webhook Settings](docs/image02.png)

   This is where you select a name, profile picture and a target channel for your "bot".
7. Click on `Copy Webhook URL` and paste it into `launcher.config.json` under `launchOptions` -> `discord` -> `webhookUrl`
8. Set `launchOptions` -> `discord` -> `enabled` to `true` and restart the launcher.

Keep the webhook URL secret - everybody who knows it can post into your channel. The launcher never writes it to the log in full.

### Discord messages

| Template | When it is posted | Placeholders | Turned on/off by |
| -------- | ----------------- | ------------ | ---------------- |
| `serverCrash` | The server process disappeared | `{serverName}`, `{recoverSeconds}` | `announcements.serverCrash` |
| `serverRecovered` | The server is running again after a crash | `{serverName}` | `announcements.serverCrash` |
| `serverRecoveryFailed` | The server could not be started `notifyRecoveryFailedAfterAttempts` times in a row (once per crash) | `{serverName}`, `{attempts}` | `announcements.serverCrash` |
| `serverRestart` | Countdown before the daily restart | `{serverName}`, `{minutesTillRestart}`, `{restartTime}`, `{timeZone}` | `announcements.serverRestart` |
| `serverRestartingNow` | The daily restart begins | `{serverName}` | `announcements.serverRestart` |
| `configChange` | `server.config` or `maps.config` changed | `{serverName}`, `{changes}` | `announcements.configChange` |

`{serverName}` is the `/gamename` from `server.config`.

You can change all texts in `textTemplates`. Discord markdown works (`**bold**`, `__underline__`, `` `code` ``, `~~strike~~`),
`\n` starts a new line, and you can mention roles or `@here`. Messages longer than 2000 characters (Discord limit) are shortened.

### Example: config change message

You removed Mos Eisley, changed the Endor tickets from 500 to 250 and the bots from 30 to 20:

```
Server `MyHothOnly-Server` config has been changed:

- **Bots per Team** changed from ~~30~~ to __20__
The following maps were removed:
- Tatooine: Mos Eisley CW (300 - 300)
The tickets of the following maps were changed:
- Endor: Bunker: __250 - 250__ ~~(500 - 500)~~
Changes apply at next restart.
```

Other possible lines:

```
- **No Team Damage** enabled
- **Max Players** set to __32__
The following maps were added:
- Hoth: Echo Base (1000 - 1000) - 2 times in the rotation
The following maps were removed:
- Endor: Bunker (500 - 500) - still 1 time in the rotation
The order of the map rotation was changed.
```

---

## Logs and troubleshooting

The launcher writes one log file per day: `<launcher folder>\logs\launcher-YYYY-MM-DD.log`.
It contains every start, crash, restart, config change and error. Admin password and webhook token are masked.

| Problem | What to check |
| ------- | ------------- |
| Launcher stops right after starting | The last lines of the log name the problem: invalid JSON, wrong `steamFolder`, invalid `restartTime`, invalid webhook URL, ... |
| "Another launcher instance is already running" | A launcher (maybe the service) is already running for this folder. Stop it first or just leave it running. |
| Server starts but launcher reports "did not start within ... seconds" | The launcher could not find the process. Check `gameConfigs.<game>.gameFolderSuffix` and `executable` against the real path of the running server (Task Manager -> Details -> right click -> Open file location). Or the start just takes long: increase `startupTimeoutSeconds`. |
| Server is never started | Is Steam logged in with the right Windows user? Start the game once manually. With the service: does it run as the user that is logged in to Steam? Try `AtLogOn` instead of `AtStartup`. |
| No Discord messages | `discord.enabled` true? Correct `webhookUrl`? Look for "Discord rejected the message" in the log. Messages that are switched off are logged with `-Verbose`. |
| Config change is not applied | Look for "Ignoring changed server configuration" in the log - the file is invalid. |
| Scripts are blocked | See ["Running scripts is disabled on this system"](#running-scripts-is-disabled-on-this-system). |

---

## FAQ

### Can I use the launcher for SWBF II Classic?
Technically yes. Add your own entry to `gameConfigs` (folder suffix, executable, app id, `defaultArguments` like `/bf2`)
and map names to `additionalMapTranslations`, then select it with `launchOptions.game`.

### Why the auto restart?
The server process sometimes froze and the server was gone even though the server window was fully accessible.
A restart every 24 hours solved this issue.

### Does stopping the launcher stop my server?
No. The launcher only starts, watches and restarts the server. If you stop the launcher the server keeps running,
and the next launcher takes it over. To stop the server close it yourself (or end `Battlefront.exe`).

### I changed launcher.config.json but nothing happened.
That file is only read when the launcher starts. Restart the launcher or the service.

### How to contribute
You can create pull requests for changes you find useful - see [Development](#development).
If you're not into programming I'm more than happy with a small paypal donation. :-)

 [![Paypal Donate](https://www.paypalobjects.com/en_US/i/btn/btn_donate_LG.gif)](https://www.paypal.com/donate/?hosted_button_id=SVZHLRTQ6H4VL)

---

## Development

| Path | Content |
| ---- | ------- |
| `src/SWBFLauncher.psm1` | All logic that can be tested without a game: parsing, change detection, message formatting, config handling, Discord |
| `src/launcher.ps1` | The monitoring loop |
| `src/installOrUpdate.ps1` | Installer, config update, service registration |
| `tests/` | Pester 5 tests |
| `.scripts/` | Test runner and release tooling used by the GitHub workflows |

Run the checks locally (PowerShell 7 or 5.1):

```powershell
# Installs Pester 5.5+ for the current user if needed, runs all tests, exit code 1 on failure
./.scripts/invokeTests.ps1

Install-Module PSScriptAnalyzer -Scope CurrentUser
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

**CI:** every pull request and every push to `main` runs PSScriptAnalyzer and the Pester tests on PowerShell 7 and
Windows PowerShell 5.1.

**Releases** are always started by hand and need the maintainer's approval. Merging a pull request never publishes
anything.

1. Add a `### vX.Y.Z` section with the changes on top of `CHANGELOG.md` and merge it into `main`.
2. *Actions → Release → Run workflow*: choose the bump (`patch`, `minor`, `major` - counted from the last release tag),
   or enter an explicit version, optionally as a prerelease (`-beta.<run>`).
3. The **Prepare** job runs the tests, computes the version, refuses it if the tag already exists or `CHANGELOG.md` has no
   section for it, and builds the zip without publishing it. The run summary shows the version, the release notes and
   the file list; the zip can be downloaded from the run's artifacts.
4. The **Publish** job waits for approval on the `release` environment (*Settings → Environments → release → required
   reviewers*). After the approval it builds the zip again from the same commit and creates the tag and the GitHub
   release.

---

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
