# ZeroTier automatic startup — 0.1.35+inseego.44-1

The reported failure leaves **Start on boot** ON but **Service stopped** after reboot. The original startup path attempted the ZeroTier/network locks once and silently returned when another boot task held one. QManager could finish starting without retrying ZeroTier.

An owned background startup worker now retries after lock contention or delayed local service readiness. It checks the installed-client marker, verified binary and saved preference before starting, then rereads that preference while holding the action, deployment and network locks. This avoids blocking the rest of QManager boot. Retries are bounded; exhaustion reports a startup failure while retaining the ON preference. The page displays waiting/failure messages separately from the saved switch.

Manual Start or Stop cancels a pending automatic-start worker. Turning the boot option OFF also cancels pending startup without stopping an already-running client. Stop preserves the startup preference and network memberships. No client is installed or started by default.

The setting is also hardened against an immediate reboot: private temporary data is flushed before atomic replacement, the replacement is flushed before success is acknowledged, and the saved value is read back. A failed flush returns an error.

## Client instructions

Update QManager to 44-1. Keep **Start on boot** ON. If ZeroTier is already stopped, press **Start ZeroTier** once for the current session. On subsequent boots, QManager will retry startup when another network task temporarily holds the shared lock. If an earlier save was lost and the switch is OFF, enable it again and wait for **Startup preference saved**.

## Verification

Twenty-five isolated backend tests cover persistent preference recovery with a fresh runtime, network/deployment lock contention, disabling during a pending start, failed disk flush, exhausted startup retries, manual cancellation, saved memberships, authentication/origin checks and existing client/firewall ownership boundaries. Browser fixtures verify the boot switch and startup-failure message remain distinct, plus existing install/start/stop/join/leave/default-route confirmation behavior. A production frontend build and signed package/predecessor/source checks pass.

The signed update was installed on the connected FX4210. The real client recovered automatically after a deliberately held network lock. A user-requested reboot then independently verified that the enabled preference survived, the daemon started automatically and the node identity stayed unchanged. Persistent Inseego OTA remained OFF. The test box's original optional-OFF state was restored after verification; no networks were joined. All 1,110 installed changed files matched the signed package. Existing settings were unchanged apart from the intentional planned-reboot log entry. Native firewall chains rebuilt during reboot; the saved TTL/HL 64 rules and IPv6 ICMP/HL-255 exclusions were verified afterward. See [verification](../verification/release-44.json).
