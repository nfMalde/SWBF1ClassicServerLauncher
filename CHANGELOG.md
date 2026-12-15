## Changelog

### v2.0.0
**Fixes**
* Fixed: on Windows PowerShell 5.1 the first Discord message after the launcher start asked to use basic parsing / to allow the request (Internet Explorer engine). The prompt blocked the launcher, so the server was not restarted. Discord messages now never prompt, time out after 15 seconds and can no longer block or stop the launcher.
* Fixed: a map removed from `maps.config` was announced on Discord as *added* (and added maps as *removed*). The same mix-up existed for server arguments.
* Fixed: "Appears now X times in the rotation" showed the count of an unrelated map.
* Fixed: changed tickets of a map were never detected.
* Fixed: `announcements.configChange` was ignored - config changes were always posted.
* Fixed: config changes were not applied at all when change detection was disabled or only untranslated arguments (e.g. `/adminpw`) changed.
* Fixed: after a crash recovery a second crash message was posted because the launcher did not wait for the server to start.
* Fixed: "recovered" was posted without checking that the server is really running again.
* Fixed: default Discord text templates lost their backticks; values containing `$` broke messages.
* Fixed: the Jabba's Palace GCW map name (`tat3a`) was never resolved.
* Fixed: the Discord webhook URL was printed to the console.

**New**
* Run the launcher as a service: `installOrUpdate.ps1 -InstallService` registers a Windows scheduled task (start at logon or at boot, watchdog restarts a stopped launcher). See README.
* Log files with daily rotation in `logs\` (`logging.directory`, `logging.retentionDays`). Admin password and webhook token are masked.
* Crash recovery with startup timeout and back-off (`startupTimeoutSeconds`, `maxRecoverDelaySeconds`) and the new Discord message `serverRecoveryFailed` (`notifyRecoveryFailedAfterAttempts`).
* Restart announcements at configurable minutes before the restart (`autoRestart.announceMinutesBefore`, default 60, 30, 15, 10, 5, 1).
* Configurable check intervals (`checkIntervalSeconds`, `configCheckIntervalSeconds`).
* A launcher that is restarted adopts an already running server instead of starting a second one. Only one launcher per installation can run at a time.
* Invalid `maps.config` / `server.config` changes are ignored with a warning instead of being applied.
* `maps.config` / `server.config` may span multiple lines and contain `#` comment lines.
* `gameConfigs.<game>.defaultArguments` (e.g. `/bf1` for the Classic Collection) is added automatically when missing.
* Discord messages are sent as JSON with retries; messages longer than 2000 characters are shortened.
* Works with Windows PowerShell 5.1 and PowerShell 7.

**Installer**
* Runs non-interactive with `-Force`, supports `-WhatIf`.
* Creates a backup before updating `launcher.config.json`, migrates `webookUrl` to `webhookUrl`, no longer injects sample map translations into your config.
* Stops and restarts the launcher task during updates; the game server keeps running.
* Unblocks the copied scripts (downloaded zip files).

**Development**
* Pester tests and PSScriptAnalyzer run on every pull request (PowerShell 7 and Windows PowerShell 5.1).
* Releases are started by hand (Actions → Release) and published only after approval: the version is bumped from the last tag, it needs a section in `CHANGELOG.md`, the tests must pass and the package can be reviewed before it is published.

### v1.0.3
* Fixed installOrUpdate.ps1 for not updating the config correctly.

### v1.0.2
* Fixed duplicated discord messages for server recovery

### v1.0.1
* Added new option for discord: `webhookUrl` since token and channelID is not used. Follow the new readme for more info.
* Removed unsued options `channelID` and `token`at discord settings.
* Updated readme
* Added new info about differences between `classic`and `classicCollection`

### v1.0.0
* Initial Release of the SWBF Launcher