# QManager login password recovery — 0.1.35+inseego.40-2

The login screen’s **Forgot password?** panel focuses only on resetting the QManager login password. It explains USB ADB access through `adb root` and `adb shell`, then provides two short commands:

```sh
cd /data/qmanager-inseego/bin
./qmanager_reset_password
```

The manual helper requires a root shell and typing `yes` to confirm. It clears the QManager web password, active sessions and login lockout, then directs the owner to refresh the page and create a new QManager password. Router settings are retained. The panel contains no root/SSH password-reset instructions.

The helper rejects password symlinks and unknown session entries, retains the sign-in lock inode, and is not exposed through an HTTP endpoint. No password reset runs during updates or page viewing.

Validation: six isolated helper tests cover cancellation, confirmed web-only reset, root rejection, password symlink refusal, unknown session refusal and already-unconfigured state. Production export and desktop/mobile browser checks cover the disclosure, commands, absence of SSH-password instructions, no state-changing requests and a 375px layout without horizontal overflow.

OTA default OFF and optional Speedify remain included. No installation or password reset was attempted on the fresh router while its firmware update was in progress. See [verification](../verification/release-40.json).
