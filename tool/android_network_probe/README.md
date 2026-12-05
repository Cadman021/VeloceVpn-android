# Android network probe

Independent Java sockets running on the connected phone as adb shell UID 2000.
No Flutter mocks, root, installed test application, or VPN credentials are used.
The probe never binds to an underlying network or uses the VPN application's
excluded UID. Check its IPv4 **and** IPv6 routes before interpreting VPN results.

Requirements: JDK 17+, Android SDK platform 36 and build-tools 36.0.0, an
authorized USB device, and PowerShell. Run from the repository root:

```powershell
# First disconnect the VPN and capture the control condition.
.\tool\android_network_probe\run.ps1 -OutputName baseline

# Connect using the app, wait for the tunnel, then repeat.
.\tool\android_network_probe\run.ps1 -RequireVpn -OutputName connected

# Use a different name to investigate a cold DNS lookup.
.\tool\android_network_probe\run.ps1 -RequireVpn -Mode dns -ProbeArguments www.iana.org -OutputName dns-cold

# Sample new HTTPS connections during a separately controlled network change.
.\tool\android_network_probe\run.ps1 -RequireVpn -Mode watch4 -ProbeArguments 25 -OutputName recovery

# This diagnoses the proxy outbound only; it does not test the TUN interface.
.\tool\android_network_probe\run.ps1 -Mode socks -ProbeArguments 10808 -OutputName socks
```

Specify `-Serial` for multiple devices or `-SdkRoot` for a nondefault SDK path.
The script does not connect/disconnect the VPN or change Wi-Fi/mobile data.
Each execution recompiles the probe and saves JSON lines under the ignored
`build/network-probe/` directory. Results contain public source IP addresses;
keep these local and redact them before sharing. Exit code 1 means at least one
probe failed; exit code 124 means the 120-second process limit was reached.
Individual network operations have six-second timeouts; Android's system DNS
resolver can take longer. Intentional outages can produce expected failures in
watch mode. Inspect individual records rather than interpreting process exit
status as a verdict on leak protection.

The suite checks:

- System A/AAAA lookup, DNS A over IPv4 UDP/TCP, and DNS AAAA over IPv6 UDP.
- Real TLS-validated HTTPS responses to IPv4/IPv6 literals, including the
  source IP observed by the destination.
- Independent UDP STUN binding requests over IPv4 and IPv6. Literal targets
  keep STUN reachability independent of system DNS. Transaction IDs and mapped
  addresses are checked before recording a result.
- DNS source/resolver TXT diagnostics. A DNS-intercepting core may return an
  empty answer for these names/classes even when A/AAAA queries work. Such an
  answer is a failed diagnostic, **not** proof of a DNS leak or its absence.

Compare HTTPS and STUN source IPs with the direct-network baseline. An observed
carrier IP while the tunnel should protect that UID is leak evidence. Failed
IPv6 connections establish neither working IPv6 nor universal leak protection.
Record route samples throughout transitions; a route snapshot alone cannot
exclude short gaps. Conclusive DNS leak attribution needs an authoritative
resolver observation or suitable packet capture, neither supplied by this tool.
Shell-UID results also do not certify every application's split-tunnel policy,
WebRTC/browser behavior, tethered clients, or Android always-on/lockdown mode.
