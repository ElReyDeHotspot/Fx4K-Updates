# Fx4K Updates

Signed OpenWrt package feed for enrolled deployments on the Inseego FX4210 with modem firmware 2.27.1 SVN 7.

## Current update: 0.1.35+inseego.20-3

- Adds NR primary and secondary **serving frequencies** to the CA information, separate from neighbor frequencies. The carrier list refreshes during speedtests. Missing secondary band, PCI, bandwidth and signal values remain unknown.
- Adds **CustomGUI updates** with **Check for updates** and **Update CustomGUI** under **System Settings → Software Update**.
- Uses the existing signed package feed, authenticated same-origin requests, background installation, predecessor verification and rollback.

This cumulative release upgrades either the enrolled **0.1.35+inseego.19-1** baseline (runtime hash `7782b06acaf2c7e3ee98f1e2d0090b5da96198ba26e110f2f3df47351f28ab7b`) or **0.1.35+inseego.20-2** (runtime hash `bf9d9b01e31fcebd6862dc468cb0a6fba543fbf30716bbc12f1375e7e9993113`).

**Stale box or missing the button?** Follow the [step-by-step update, enrollment and recovery guide](docs/UPDATING.md), including its checksum-verified updater refresh. Then already enrolled `.19-1` boxes can install this release and its new button with:

```sh
/data/.fx4k-updates/fx4k-update
```

After verified completion, reload CustomGUI and use the buttons for later updates. See [release notes and verification](docs/RELEASE-20.md).

## Enroll an existing installation

Paste this line into an existing root SSH session on the FX4210. Enrollment requires CustomGUI 0.1.35-inseego.19 to be installed and initialized, plus network access to GitHub.

```sh
( umask 077; f=$(mktemp /tmp/fx4k-enroll.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; curl -q -fsS --proto '=https' 'https://raw.githubusercontent.com/ElReyDeHotspot/Fx4K-Updates/0db6dbb4dd7a73b4385ec5d2b753b80666572d4f/setup/enroll-fx4k.sh' -o "$f" && printf '%s  %s\n' 'f6bdee9f12ad7a0877aff8895c696749910f3fb380358f8b2b2e02d850afa167' "$f" | sha256sum -c - && sh "$f" )
```

The command verifies the checksum of the pinned [enrollment script](setup/enroll-fx4k.sh). The script checks the installed CustomGUI files and the feed signature before recording enrollment. No GitHub token is required.

Run `/data/.fx4k-updates/fx4k-update` from the router’s root shell to apply a signed update, or add `--check` to check the published version.

## Feed packages

The initial package records compatibility with CustomGUI 0.1.35-inseego.19. Future packages can contain only the changed runtime files for an exact predecessor release. The update worker verifies that predecessor before applying an upgrade and checks the web service and poller after applying it.

Feed artifacts are in `feed/`. The build tool signs `Packages` with OpenWrt usign and verifies the result against the supplied public key. Keep the signing key outside the repository and increment the package version for every publication. The full CustomGUI bundle and installer are distributed separately.

## Sources and building

`runtime/` contains the changed native provider, read-only NAS helper and authenticated update bridge. `gui/` contains the two new UI components and a patch against CustomGUI `.19` source. Apply `gui/integration.patch`, copy the component files to the paths noted in [release notes](docs/RELEASE-20.md), then build the static frontend with the full CustomGUI source and its locked dependencies.

`build_runtime.py` overlays those files and the static web export on a checksum-verified full baseline. It retains old static assets so this delta does not remove runtime files. Pass the resulting runtime and manifest to `build_feed.py` with `--previous-runtime`, `--previous-manifest`, and the signing key kept outside the repository. The full runtime archive is a build intermediate, not the published update; publish the signed IPK, package index and public key in `feed/`.
