# FX4210 SVN 9 signed feed

This channel accepts an FX4210 running modem revision 2.27.3 SVN 9.
The first release, `0.1.35+inseego.19-1`, enrolls the verified local
QManager baseline and records a signed version. The package does not ship
QManager runtime files. Enrollment verifies the installed bundle inventory and
checks that the application is running.

Use **Update QManager** in the Inseego Offline Tool on an attached SVN 9 unit.
The router needs access to GitHub over HTTPS. The client verifies the package
index with the pinned channel public key before accepting the package checksum.

Public key fingerprint: `47471759666df7b2`.
