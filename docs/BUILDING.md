# Feed packages, sources and building

[Board specification sheet and onboarding](../README.md) · [Updates log](../UPDATES.md)

## Feed packages

The initial package records compatibility with CustomGUI 0.1.35-inseego.19. Future packages can contain only the changed runtime files for an exact predecessor release. The update worker verifies that predecessor before applying an upgrade and checks the web service and poller after applying it.

Feed artifacts are in `feed/`. The build tool signs `Packages` with OpenWrt usign and verifies the result against the supplied public key. Keep the signing key outside the repository and increment the package version for every publication. The full CustomGUI bundle and installer are distributed separately.

## Sources and building

`runtime/` contains the native providers, helper binaries and authenticated CGI/worker sources. `gui/` contains frontend components and integration patches for the full CustomGUI source. Use the corresponding [release notes](../UPDATES.md) for feature integration and file locations, and build the static frontend with the full source and its locked dependencies. The [original integration notes](RELEASE-20.md) describe the `.19` baseline.

`build_runtime.py` overlays those files and the static web export on a checksum-verified full baseline. It retains old static assets so this delta does not remove runtime files. Pass the resulting runtime and manifest to `build_feed.py` with `--previous-runtime`, `--previous-manifest`, and the signing key kept outside the repository. The full runtime archive is a build intermediate, not the published update; publish the signed IPK, package index and public key in `feed/`.
