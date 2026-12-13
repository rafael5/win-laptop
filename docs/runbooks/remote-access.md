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

From the phone or the Mac, with Tailscale on: RustDesk to `100.70.87.68` connects. After a restart, it reaches the sign-in screen; sign in there to start Ubuntu (port 2222, `ssh.md`).

## Troubleshooting

| You see | Cause and fix |
| --- | --- |
| "Login Error: your IP is blocked by the peer" | You connected by RustDesk ID, through the public relay. Type the Tailscale address instead, with Tailscale on in the client |
| Connection times out | Tailscale off on the client, or the laptop asleep or off. `tailscale ping dell-win11` from the client |
| Harden check: `[change] RustDesk Service: from the tailnet only` | RustDesk was reinstalled or updated. Run `-Step Harden -Apply` |
| The screen shows but is frozen, no input, and it drops after about 15 seconds | The connection stalled just after it opened (seen once, 2026-12-13, from the phone). Connect again. If it repeats, read the server log (below) for that minute: `Connection closed: deadline has elapsed` means the laptop stopped hearing from the client, a network fault, not a screen or input one |
| Black screen or no control | On a Mac server only (not used now): grant Screen Recording, Accessibility and Input Monitoring |

RustDesk's server log (admin window, read-only; put the hour and first minute digit in the pattern):

```powershell
Select-String -Path 'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk\log\server\RustDesk_rCURRENT.log' -Pattern '2026-12-13 17:0' | ForEach-Object Line
```

`Desktop changed` and `mouse_cursor ... Access is denied` lines are normal at a lock or unlock.

## Lessons (2026-12-13)

- After a Windows Update restart, Windows signs `rafael` in again and locks; RustDesk then shows the lock screen, not the sign-in screen. Signing in at the lock screen from the phone works (tested with Win+L). RustDesk at the sign-in screen after a plain restart is still to test.
- One phone session 17 minutes after that restart froze and dropped after 15 seconds; the server log showed a timeout, with screen capture set up normally. No setting was changed; later sessions worked.

- The installer's firewall rule let RustDesk in from any address, and direct IP access was off, so every session went through RustDesk's public servers.
- The whitelist made ID-based favourites fail; connecting by Tailscale address fixed it, on the phone and the Mac.
