# Current QManager releases

Open **System Settings → Software Update** and select **Check for updates**. QManager uses the signed feed for your modem firmware. Select **Update QManager** if an update is available and leave the router powered until verification finishes.

| FX4200 / FX4210 modem firmware | Current QManager version |
| --- | --- |
| 2.27.1 SVN 7 | `0.1.35+inseego.51-14` |
| 2.27.3 SVN 9 | `0.1.35+inseego.51-14` |

## What changed

- **Home and navigation** restore the full menu, battery card and charge limits on supported clean SVN9 installations. Both revisions use the same sidebar and dashboard.
- **SIM Selection** uses the same layout and shows the actions available on each installation. Clean SVN9 supports an eSIM status check. **Cell Scanner** shows measured cells and reports when no data is available.
- **AT Terminal** accepts one AT command at a time after sign-in. Commands can change modem settings, disconnect service or reboot the device. Check the command before sending it.
- **APN** shows the selected APN and the modem PDP context. **IMEI repair** keeps review and confirmation separate.

Each firmware uses its own signed package. Updating QManager leaves your Inseego firmware in place. Checking for updates and downloading a release require internet access.

[Update help](docs/UPDATING.md) · [Third-party notices](docs/LICENSING.md)

## Ownership and contact

Custom FX4K code and modifications are the property of **Chester Tech Repairs (Chester Tech)**.

Contact [chestertechrepairs@gmail.com](mailto:chestertechrepairs@gmail.com) or visit [chestertechrepairs.com](https://chestertechrepairs.com/).

QManager by DrDolomite. Third-party code retains its original licenses.
