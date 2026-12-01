# Fx4K Updates

Signed OpenWrt package feed for enrolled deployments on the Inseego FX4210 with modem firmware 2.27.1 SVN 7.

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
