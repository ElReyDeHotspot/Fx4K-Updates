# Current QManager releases

Open **System Settings → Software Update** and select **Check for updates**. QManager uses the signed feed for your modem firmware. Select **Update QManager** if an update is available and leave the router powered until verification finishes.

| FX4200 / FX4210 modem firmware | Current QManager version |
| --- | --- |
| 2.27.1 SVN 7 | `0.1.35+inseego.51-17` |
| 2.27.3 SVN 9 | `0.1.35+inseego.51-17` |

## What changed

- **System Settings → Web ports** lets you choose which web interface opens first or set two custom HTTP ports. Stock HTTPS stays on port 443. Save the new URLs before changing ports.
- **Log Memory Optimization** can reopen files after rotation. Turning it off restores the saved vendor rules. The switch follows the settings on your router.
- **Reclaim Logger RAM** shows the current logger memory and available system RAM. Confirming the action restarts only the logger and briefly pauses logging. The result shows the before and after readings. Cleanup never runs automatically.
- For a matching T-Mobile fallback list, installation replaces the inactive beta entry with fbb.home. It preserves the active profile and the existing Home Internet selector. A later cellular failover may use the updated entry.

Refresh System Settings after the update if the tab was open. Custom HTTP ports become available after installation. An older SVN9 updater expects QManager on HTTP port 80 during this first upgrade.

Each firmware uses its own signed package. Updating QManager leaves your Inseego firmware in place. Checking for updates and downloading a release require internet access.

[Update help](docs/UPDATING.md) · [Third-party notices](docs/LICENSING.md)

## Ownership and contact

Custom FX4K code and modifications are the property of **Chester Tech Repairs (Chester Tech)**.

Contact [chestertechrepairs@gmail.com](mailto:chestertechrepairs@gmail.com) or visit [chestertechrepairs.com](https://chestertechrepairs.com/).

QManager by DrDolomite. Third-party code retains its original licenses.
