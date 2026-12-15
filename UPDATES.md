# Current QManager releases

Open **System Settings → Software Update** and select **Check for updates**. QManager uses the signed feed for your modem firmware. Select **Update QManager** if an update is available and leave the router powered until verification finishes.

| FX4200 / FX4210 modem firmware | Current QManager version |
| --- | --- |
| 2.27.1 SVN 7 | `0.1.35+inseego.51-15` |
| 2.27.3 SVN 9 | `0.1.35+inseego.51-15` |

## What changed

- Open **System Settings → Software Update → Storage Maintenance** and select **Analyze storage** to see available space, files eligible for cleanup and space reserved for rollback. **Clean now** is available when there are eligible files.
- **Automatic cleanup** is on by default. QManager keeps rollback files for the rest of the current boot. After a later restart, it checks the dashboard and installed files before removing those files.
- If you turn automatic cleanup off, you can still analyze storage and clean up eligible files manually.

Each firmware uses its own signed package. Updating QManager leaves your Inseego firmware in place. Checking for updates and downloading a release require internet access.

[Update help](docs/UPDATING.md) · [Third-party notices](docs/LICENSING.md)

## Ownership and contact

Custom FX4K code and modifications are the property of **Chester Tech Repairs (Chester Tech)**.

Contact [chestertechrepairs@gmail.com](mailto:chestertechrepairs@gmail.com) or visit [chestertechrepairs.com](https://chestertechrepairs.com/).

QManager by DrDolomite. Third-party code retains its original licenses.
