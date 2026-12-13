# 0009: Unneeded Windows services disabled; networking services kept

Date: 2026-12-13
Status: accepted

## Decision

Step Harden disables 33 services that this laptop doesn't use (`HRD-S01` to `HRD-S33` in `config/hardening/settings.json`). Rafael picked the groups from a list of every non-disabled service and every listening port:

| Group | Services | Why |
| --- | --- | --- |
| Network discovery | SSDPSRV, upnphost, FDResPub, fdPHost, NcdAutoSetup, wcncsvc | Closes UDP 1900 and 3702 and TCP 5357; the laptop needn't be seen on a LAN |
| NetBIOS helper | lmhosts | Old name lookup; Tailscale MagicDNS replaces it |
| Remote management | WinRM, WebClient, TermService | SSH and RustDesk are the only ways in |
| Telemetry and AI | InventorySvc, PcaSvc, WerSvc, WSAIFabricSvc | Their features are already off by policy |
| Printing | Spooler, PrintNotify | No printer; closes a well-known attack path. Print to PDF goes with it |
| Location | lfsvc, MapsBroker | Location is off by policy |
| Consumer | Xbox (4), PhoneSvc, TapiSrv, SmsRouter, icssvc, SEMgrSvc, WalletService, WMPNetworkSvc, RetailDemo, WpcMonSvc, SNMPTrap, MSiSCSI | Unused |

**Kept, by choice:** the IPsec and VPN services (IKEEXT, PolicyAgent, RasMan, SstpSvc), Bluetooth, the fingerprint reader (WbioSrvc), Connected Devices (CDPSvc) and whesvc.

**Never disabled:** the services that SSH, Tailscale, WSL, RustDesk and basic networking need. They are listed in the hardening spec, and a test fails if the settings file ever disables one.

## How

Each entry sets the service's `Start` value to 4 (disabled), like the existing DiagTrack and LanmanServer entries, so step Harden needs no new code. Running services keep running until the restart after `-Apply`.

**To undo one:** take its entry out of the settings file, then in an admin window set `Start` back to the old value from the saved check (2 automatic, 3 manual) and restart.

```powershell
Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\Spooler' -Name Start -Value 2
```

Distributed Link Tracking (TrkWks) was also a candidate, but its registry key isn't writable by administrators, so it was left out.
