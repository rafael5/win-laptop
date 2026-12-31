# Remote access: Tailscale and RustDesk

How the laptop is reached from minty, the phone and the Mac: over Tailscale only. The laptop and minty are the servers; the phone and the Mac are clients. By hand (no rebuild step), except RustDesk's firewall rule, which step Harden keeps limited to Tailscale (`hardening.md`).

| | |
| --- | --- |
| Needs | apps installed (`apps.md`) |
| Spec, decisions | dev environment spec (Phases 1 and 3); decision 0010 |
| Addresses | laptop `dell-win11`, `dell-win11.warg-torino.ts.net`, 100.70.87.68 (check with `tailscale ip -4`; it can change on a new install); minty 100.117.23.46 |

## 1. Tailscale on the laptop

1. Open Tailscale from the Start menu and sign in.
2. In the admin console (login.tailscale.com > Machines): the laptop shows as `dell-win11`; turn off **key expiry** for it; remove the old laptop's entry and devices no longer used.
3. On the laptop, `tailscale status` lists `dell-win11` and minty.

## Start at boot

Tailscale and RustDesk start on their own after a restart, before anyone signs in; nothing to set. Their installers (step Apps) make it so:

| | Starts at boot (service, Automatic) | Starts at sign-in (tray icon, all-users Startup folder) |
| --- | --- | --- |
| Tailscale | `Tailscale` (`tailscaled.exe`) | `Tailscale.lnk` |
| RustDesk | `RustDesk` (`RustDesk.exe --service`) | `RustDesk Tray.lnk` |

The services are what keep the laptop reachable; the tray icons are only for the signed-in desktop. `pc-remote` checks each service is running and Automatic; `pc-exposure` expects both tray shortcuts (`config/health/settings.json`, `startup`). Checked 2026-12-31: all four in place.

## 2. Tailscale access rules (admin console > Access controls)

Check, don't change, unless the rules below are missing. As checked on 2026-12-13 (General access rules, `grants`):

```text
{ "src": ["autogroup:member"], "dst": ["*"], "ip": ["*"] }          // your own devices: everything
{ "src": ["autogroup:shared"], "dst": ["*"], "ip": ["tcp:8444"] }   // people minty is shared with: port 8444 only
```

- `autogroup:member` is your own account's devices; `autogroup:shared` is people on other tailnets a machine is shared with (the Certo demo testers). Shared users see only machines shared with them, and only minty is.
- **Watch out:** no rule may have source `*`: it also covers shared users. Machines > `dell-win11` should show no "Shared with" users.
- Tailscale SSH rules and auto approvers are not used (SSH is plain OpenSSH, `ssh.md`).

## 3. RustDesk on the laptop (server)

RustDesk runs as a service (installed by step Apps), so it works at the sign-in screen and after a restart. Settings > Security > **Unlock security settings**:

1. **Enable direct IP access** (port 21118).
2. **Permanent password:** long and random, kept in Proton Pass.
3. **Use IP whitelisting:** `100.64.0.0/10, fd7a:115c:a1e0::/48` (one field; comma, semicolon or space separated; CIDR works). These are Tailscale's ranges. Connections through RustDesk's public relay come from public addresses and are refused, so only Tailscale connections get in.

Then run the Harden check: the line `RustDesk Service: from the tailnet only` must be `[ok]` (`hardening.md`). RustDesk's installer opens its firewall rule to every address, and an update may do so again.

## 4. Clients (phone, Mac, minty)

1. Tailscale installed and **on**.
2. In RustDesk's ID box, type the **address**, not the RustDesk ID: `100.70.87.68` for the laptop, `100.117.23.46` for minty. Save them as favourites; delete entries saved by RustDesk ID.

A client needs nothing else: no RustDesk server settings, no whitelist.

## Verify

`pc-remote` shows `[ok]` for services Tailscale and RustDesk. From the phone or the Mac, with Tailscale on: RustDesk to `100.70.87.68` connects. After a restart, it reaches the sign-in screen; sign in there to start Ubuntu (port 2222, `ssh.md`). After a Windows Update restart it reaches the lock screen instead, with Ubuntu already running (`updates.md`).

## Troubleshooting

| You see | Cause and fix |
| --- | --- |
| "Login Error: your IP is blocked by the peer" | You connected by RustDesk ID, through the public relay. Type the Tailscale address instead, with Tailscale on in the client |
| Connection times out | Tailscale off on the client, or the laptop asleep or off. `tailscale ping dell-win11` from the client |
| `pc-remote`: `[failed] Service Tailscale` or `Service RustDesk running, starts automatically` | A reinstall or a by-hand change set it to Manual or Disabled. In an admin window: `Set-Service <name> -StartupType Automatic; Start-Service <name>`, then `pc-remote` again |
| Harden check: `[change] RustDesk Service: from the tailnet only` | RustDesk was reinstalled or updated. Run `-Step Harden -Apply` |
| Black screen or no control | On a Mac server only (not used now): grant Screen Recording, Accessibility and Input Monitoring |

## Lessons (2026-12-13)

- After a Windows Update restart, Windows signs `rafael` in again and locks; RustDesk then shows the lock screen, not the sign-in screen, and Ubuntu is already running. Signing in there from the phone works.
- One phone session after that restart froze and dropped after 15 seconds: a connection timeout in RustDesk's server log, not a setting. It did not repeat; closed as a one-off.
- The installer's firewall rule let RustDesk in from any address, and direct IP access was off, so every session went through RustDesk's public servers.
- The whitelist made ID-based favourites fail; connecting by Tailscale address fixed it, on the phone and the Mac.
