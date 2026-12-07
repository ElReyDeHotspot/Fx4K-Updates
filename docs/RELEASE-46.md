# OEM Wi-Fi, APN and Fast.com - 0.1.35+inseego.46-1

APN appears directly above SIM Selection. Wi-Fi Controls appears directly above Wi-Fi WAN.

## Wi-Fi Controls

Reads and updates the OEM primary/guest Wi-Fi services: 2.4 GHz and 5 GHz band selection, MLO, SSID, WPA2/WPA3/open security, password, broadcast, privacy separation, DFS, standards, channels and bandwidth. MLO requires both bands on at least one network. Guest networking retains the OEM guest access restrictions. Country channel lists come from the firmware. DFS activation can delay radio availability.

The page reads settings when opened or explicitly refreshed. Apply validates the current revision and saves only requested differences; it checks readback and requests prior settings again after a failed transaction. There is no boot override or background settings synchronizer. An already enabled Wi-Fi WAN is resumed through its existing worker after OEM radio changes. Wi-Fi clients may reconnect.

## APN

Maps stock automatic/custom/PLMN selection, mobile data, roaming, preserve-on-reset and the current modem profile. Custom and PLMN profiles support add, edit, activate and delete; stock defaults offer OEM restore. Authentication supports None/PAP/CHAP/PAP-CHAP; IP types are IPv4/IPv6/dual stack. Optional IMSI/ICCID and PLMN/SIM-slot bindings use the OEM stores. Locked/default/active deletion safeguards remain in place. The older APN-management URL opens this page too.

Existing passwords are never returned by status. Blank password inputs preserve the live OEM secret; APN editing also offers explicit clearing. Requests use private RAM files, standard authenticated same-origin mutation checks and native ubus socket calls, keeping passwords out of process arguments and job history. Temporary request/error files are removed by the worker. The goubus v2.0.0-beta.4 dependency is pinned with its MIT license in runtime/licenses/goubus.

## Fast.com

Traffic Engine includes a Netflix Fast.com client-side test button. It opens https://fast.com/ in a separate browser tab. It measures the device viewing QManager over that device's current connection; results stay on Fast.com.

## Validation

Go regression tests cover redaction, stale/no-op requests, OEM numeric encodings, MLO ordering/recovery, APN field mappings, credential preservation and profile guards. Five isolated CGI/worker tests cover authorization, Origin rejection, read-only GET/job polling, private staging and cleanup. Browser checks cover form submission, requested menu order, mobile widths and the Fast.com link.

On the FX4210 running OEM 2.27.1: guest SSID and both band toggles were changed/read back/restored; MLO was enabled/read back/restored; inactive custom and PLMN profiles were added/edited/deleted. Original OEM values were restored. Tests did not activate a new APN, place a client onto MLO, or run an Internet speed measurement. Additional radio/security combinations remain dependent on OEM firmware support.

Signed 46-1 was installed on the connected box. All 1,195 changed files matched the package. Live authenticated Wi-Fi and APN Apply jobs completed with unchanged settings, the pages displayed on desktop/mobile, and the Fast.com button had the correct target. Existing configuration hashes and IPv4/IPv6 mangle rules were unchanged. Inseego OTA remained OFF and the boot ID was unchanged throughout the live tests and install. Active Wi-Fi WAN coexistence was not exercised because Wi-Fi WAN was disabled.
