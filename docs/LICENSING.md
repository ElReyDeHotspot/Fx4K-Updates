# Chester Tech customer and third-party notice

Custom FX4K code and modifications are the property of **Chester Tech Repairs (Chester Tech)**.

Contact [chestertechrepairs@gmail.com](mailto:chestertechrepairs@gmail.com) or visit [chestertechrepairs.com](https://chestertechrepairs.com/).

These FX4200/FX4210 update packages and Chester Tech-specific integrations are intended for authorized Chester Tech customers using supported, enrolled devices.

QManager by DrDolomite. Third-party code retains its original licenses.

This customer-use notice does not replace or restrict rights granted by upstream or third-party licenses. It does not claim ownership of third-party software.

## QManager

QManager is by DrDolomite. Its full MIT License with Commons Clause and original copyright notice are preserved in [LICENSE-UPSTREAM](../LICENSE-UPSTREAM). Both signed packages include their notices in the package copyright file. SVN7 also installs individual license files.

## GNU stat

`stat` reads file metadata, including ownership, permissions, size and file identity. QManager uses these results for startup and file safety checks. It does not read or transmit the contents of those files.

The distributed executable is GNU coreutils `stat` 9.3, packaged by OpenWrt as `9.3-1`. It remains under **GPL-3.0-or-later**. Its [full license](../third_party/coreutils-COPYING.GPL-3.0) is included in both signed packages.

[Download the GNU/OpenWrt corresponding-source and build-materials archive](../third_party/coreutils-stat-9.3-1-corresponding-source.tar.gz).

The source archive covers the third-party GNU/OpenWrt components identified in its manifest. Chester Tech application development sources are maintained separately and are not included in that archive.

## Other third-party components

Both packages also include notices for musl, Tailscale, zapret, ZeroTier, the SSH terminal libraries and other bundled components. Optional VPN downloads retain their own notices. The matching [ZeroTier source](../third_party/zerotier-1.16.2-source.tar.gz) remains available separately.
