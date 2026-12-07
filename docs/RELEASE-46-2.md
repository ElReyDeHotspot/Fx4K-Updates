# Inline Netflix speed test - 0.1.35+inseego.46-2

Traffic Engine now opens the official Fast.com test directly beneath its button inside QManager. It uses the same on-demand iframe approach as the K45 speed-test page. No new window is opened and Fast.com is not contacted before the user presses Run.

Restart reloads the embedded test. Close removes its frame, stopping the embedded page; leaving Traffic Engine also unmounts it. The responsive frame supports phones and desktop screens. Measurements remain client-side and are displayed by Fast.com inside the frame. The parent app does not read cross-origin results or send a router-side speed-test request.

The OEM Wi-Fi and APN controls from 46-1 are retained. This revision changes only the web interface. Browser fixture checks cover on-demand loading, placement below the button, no popup, restart, close and mobile width. The production static build and package checks pass.

Signed 46-2 was installed on the connected FX4210. All 1,199 changed files matched the package. The actual official Fast.com page rendered beneath the button in the authenticated router page, with no new window; Close removed it. The test was closed after checking rendering, without recording a completed speed result. Existing configuration hashes and IPv4/IPv6 mangle rules were unchanged, and the router did not reboot.
