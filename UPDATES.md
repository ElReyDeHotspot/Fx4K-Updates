# Current QManager releases

Open **System Settings → Software Update** and select **Check for updates**. QManager uses the signed feed for your modem firmware. Select **Update QManager** if an update is available and leave the router powered until verification finishes.

| FX4200 / FX4210 modem firmware | Current QManager version |
| --- | --- |
| 2.27.1 SVN 7 | `0.1.35+inseego.51-16` |
| 2.27.3 SVN 9 | `0.1.35+inseego.51-16` |

## What changed

- **Home** now includes the complete dashboard on both clean and migrated SVN9 installations. Sign-in, setup and the sidebar open the current version of Home. Reload once if you still have an older tab open.
- **Cellular → APN → Automatic APN** now offers **T-Mobile Home Internet** on supported SIMs. Choose **Use fbb.home** only if your plan uses that APN. The change can briefly interrupt cellular data. Installing the update leaves your APN selection alone.
- The Home Internet setting can apply to other T-Mobile SIMs with matching carrier codes. Restore **Carrier default** with the current SIM in place before changing SIMs.
- **SIM Recovery** is available from the account menu. It runs only when you select it.

Each firmware uses its own signed package. Updating QManager leaves your Inseego firmware in place. Checking for updates and downloading a release require internet access.

[Update help](docs/UPDATING.md) · [Third-party notices](docs/LICENSING.md)

## Ownership and contact

Custom FX4K code and modifications are the property of **Chester Tech Repairs (Chester Tech)**.

Contact [chestertechrepairs@gmail.com](mailto:chestertechrepairs@gmail.com) or visit [chestertechrepairs.com](https://chestertechrepairs.com/).

QManager by DrDolomite. Third-party code retains its original licenses.
