# QManager 0.1.35+inseego.25-1

**Return to Physical** replaces **Power off eSIM**. Its dialog offers **Slot 1** and **Slot 2**. Neither slot is permanently locked or disabled; choosing a physical slot uses manual SIM selection. Installed eSIM profiles are retained. The old power-off API action is rejected, including requests from an outdated browser tab.

The old operation treated acceptance of the native eSIM GPIO helper as completion. On this firmware that helper powers up before its final physical remap, ignores the final mapping transport return and does not verify that the physical card initialized. The observed failure left the web SIM-manager cache reporting switching with no active card.

The replacement reads physical-slot status and mapping, records the prior route, powers down logical slot1, selects the physical route and requested physical slot, then powers up. It verifies a non-eUICC card is mapped to the target and is SIM_READY/active before reporting completion. NO_EFFECT replies are accepted only with matching readback. Missing cards do not cause a working physical route to be changed. A failed or interrupted transition attempts to restore the previous route and reports whether restoration was confirmed.

Fresh native modem readback can reconcile the web SIM-manager cache only when the active slot and ready card are coherent. Otherwise the UI retains the unresolved state; it does not invent a completed switch. The recovery action remains available while the web cache is stuck. The switching message changes after45seconds rather than promising an eventual reconnect indefinitely. Both slot controls remain clickable when no card is detected, allowing an explanatory server response instead of an unexplained disabled control.

SIM setting writes now share the deployment/network locks used by the eSIM worker. Physical return emits progress updates while checking readiness. Read-only UIM queries expose physical routing/card type without returning subscriber identities to the UI.

## Validation

On the connected FX4210, read-only UIM status confirmed Slot1 active on a physical card and Slot2 absent, both non-eUICC. The existing-physical Slot1 path completed without a routing write; the absent-Slot2 path left the working slot unchanged. The corrected power-down/mapping/power-up sequence reinitialized physical Slot1 in about10seconds; subsequent modem and web readback showed Slot1 ready/connected and switching complete. The full powered-eSIM GPIO transition and restoration paths were covered by isolated firmware mocks; they were not repeated with a downloaded eSIM profile.

An ADB interruption occurred during investigation. Its restart type and cause remain unconfirmed. No retained panic report or matching QManager reboot entry established a full-router reboot; the user reported it was not one.

Tests passed:17 eSIM API/worker cases,8 physical-return sequence/rollback cases,5 UIM schema/malformed-array cases,2 stale-cache reconciliation cases,9 SIM-selection cases, existing NR/version regressions, TypeScript, production export, browser dialog/target/cancellation/mobile checks and signed-package integrity checks.

This cumulative signed release accepts `.19-1`, `.20-2`, `.20-3`, `.21-1`, `.22-1`, `.23-2` and `.24-1`. Update via System Settings → Software Update → Update CustomGUI. Installing the update does not itself change SIM routing.
