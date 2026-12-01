# Fx4K Updates

Signed OpenWrt package feed for enrolled deployments on the Inseego FX4210 with modem firmware 2.27.1 SVN 7.

## Enroll an existing installation

[Download the FX4210 enrollment script](setup/enroll-fx4k.sh) using **Download raw file**. Copy it to the router and run `sh enroll-fx4k.sh` from an existing root shell. Enrollment requires an initialized CustomGUI 0.1.35-inseego.19 installation and network access to GitHub. The script checks the installed files and the feed signature before recording enrollment. It does not need a GitHub token.

Run `/data/.fx4k-updates/fx4k-update` from the router’s root shell to apply a signed update, or add `--check` to check the published version.

## Feed packages

The initial package records compatibility with CustomGUI 0.1.35-inseego.19. Future packages can contain only the changed runtime files for an exact predecessor release. The update worker verifies that predecessor before applying an upgrade and checks the web service and poller after applying it.

Feed artifacts are in `feed/`. The build tool signs `Packages` with OpenWrt usign and verifies the result against the supplied public key. Keep the signing key outside the repository and increment the package version for every publication. The full CustomGUI bundle and installer are distributed separately.
