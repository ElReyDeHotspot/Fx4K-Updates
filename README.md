# Fx4K Updates

Private, signed OpenWrt package feed for enrolled QManager deployments on the Inseego FX4210 with modem firmware 2.27.1 SVN 7.

The initial package records compatibility with QManager 0.1.35-inseego.19. It carries no QManager runtime. Future packages can contain only the changed runtime files for an exact predecessor release. The update worker verifies that predecessor before applying an upgrade and checks the web service and poller after applying it.

Feed artifacts are in `feed/`. The build tool signs `Packages` with OpenWrt usign and verifies the result against the supplied public key. Keep the signing key outside the repository and increment the package version for every publication. This repository does not distribute the full installer, enrollment materials, or device credentials.
