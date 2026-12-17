# Zypper Updater

See pending openSUSE and Flatpak updates in the Noctalia bar. Open the panel to inspect packages, refresh Zypper repository metadata, or review and apply updates in a terminal.

## Plugin

| Field | Value |
| --- | --- |
| ID | `shirzu/zypper-updater` |
| Entries | Bar widget: `widget`; panel: `panel`; service: `service` |

## Requirements

Tested with Noctalia 5.8.0 on openSUSE Tumbleweed.

- `zypper` for system package checks.
- `python3` for parsing Zypper XML and coordinating terminal actions. The helper uses the Python standard library.
- `flatpak` for optional Flatpak checks and upgrades.
- `fc-list` from Fontconfig for detecting the openSUSE glyph in a Nerd Font. The automatic icon falls back to a package box.
- `sudo` for manually refreshing Zypper repositories or applying system updates. Both actions need a terminal that Noctalia can launch.
- `noctalia` for requesting a new count after a terminal action.

## Usage

Enable **Zypper Updater** in **Settings → Plugins**, then add its widget from the bar widget picker. The service starts automatically and provides one count to every widget instance.

Click the widget to open the panel. Use the top refresh button to check both sources or the refresh button in an individual row to check just that source. Expand a row to see the pending packages. The database icon in the Zypper row opens `sudo zypper refresh` in a terminal and checks Zypper again afterward.

**Update** opens a terminal where you can review and confirm the package managers' operations. The plugin uses `sudo zypper dup` on Tumbleweed and Slowroll, `sudo zypper update` on Leap, and `flatpak update` for Flatpak. On transactional openSUSE editions, use the system's upgrade tool for Zypper packages.

![Noctalia bar and Zypper Updater panel with the Zypper package list expanded](screenshots/panel.webp)

You can also open or close the panel from the command line:

```sh
noctalia msg panel-toggle shirzu/zypper-updater:panel
```

## Settings

Open the gear in the panel or the settings for this plugin in **Settings → Plugins**.

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `check_interval` | `int` | `60` | Minutes between successful automatic checks, from 1 to 1440. |
| `enable_flatpak` | `bool` | `true` | Includes Flatpak applications, runtimes, and extensions when Flatpak is installed. |
| `widget_icon` | `glyph` | `U+F314` | Opens the Noctalia glyph picker. The automatic value shows the openSUSE logo with a compatible Nerd Font, or a package box otherwise. |

## IPC

```sh
noctalia msg plugin shirzu/zypper-updater:service all check
noctalia msg plugin shirzu/zypper-updater:service all check zypper
noctalia msg plugin shirzu/zypper-updater:service all check flatpak
```

Omit the last argument to check both sources, or specify `zypper` or `flatpak` to check just that source.

## Notes

- Zypper checks read the system's repository cache using `zypper --non-interactive --no-cd --no-refresh --xmlout list-updates`. A Tumbleweed distribution upgrade can include changes beyond this list.
- Flatpak checks query the configured remotes using `flatpak remote-ls --updates`. After a failed query the bar shows `?` and retries Flatpak every five minutes. Zypper keeps its own schedule and its count remains available in the panel.
- The Python helper creates `upgrade.lock` in the plugin's Noctalia data directory to prevent overlapping terminal actions. Repository refreshes update the Zypper metadata cache. Applying updates changes packages through the respective package manager.

## License

The plugin code and documentation use the MIT License. The screenshots show Noctalia with sample update data. The Noctalia branding in the thumbnail comes from the [Noctalia thumbnail generator](https://assets.noctalia.dev/plugins/thumbnail-generator.html).
