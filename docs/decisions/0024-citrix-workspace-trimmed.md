# 0024: Citrix Workspace trimmed to what the VA desktop needs

Date: 2026-12-21
Status: accepted

## Context

Citrix Workspace (`apps.md`) opens the VA desktop with the PIV card. Its installer (27.1.0.183) also added, unasked: usage data to Citrix (CEIP, a heartbeat with the Windows and app versions, the public IP address to Citrix Analytics), its own updater service, App Protection (a service and three drivers, started when a session asks for it), and Zoom's and Microsoft Teams' VDI plugins. Teams in the VA desktop is used only as the web app in Edge inside the session, and Zoom not at all. The first VA session ran with App Protection stopped, so the VA desktop does not ask for it.

## Decision

- **No telemetry:** Citrix's documented switches (data collection page, 2610): `Enable_CEIP` 0 (both registry views), `DisableHeartbeat` 1, `SendPublicIPAddress` `false` (HRD-T36 to T39).
- **No self-update:** the updater service `CWAUpdaterService` is disabled (HRD-S34); winget and `pc-upgrade` update Citrix like every other app. Citrix documents no registry switch for this, only an install or updater option and a Group Policy template.
- **No App Protection:** its service and drivers are disabled (HRD-S35 to S38).
- **No Zoom or Teams VDI plugins:** uninstalled by hand (`apps.md`, By hand, once), with the two Teams packages (`Microsoft.Teams.SlimCoreVdi*`) the Teams plugin brings.

## Why

- Each is something the laptop does not use; less that runs, phones home or loads a kernel driver.
- One update path for every app (decision 0013).

## Consequences

- If the VA desktop ever requires App Protection, a session will refuse to open: set HRD-S35 to S38 back to 3 (manual) and apply.
- A Citrix upgrade through winget runs Citrix's full installer, which may turn its services back on and reinstall the plugins (default-on since 2508 and 2511): `pc-drift` then shows `[change]` for HRD-S34 to S38 (re-apply Harden), and `pc-exposure` warns about Zoom; check `winget list --name VDI` for Teams.
- `AnalyticsSrv.exe` still starts at sign-in: Citrix documents no switch for it, and with the settings above it has nothing it is allowed to send.
