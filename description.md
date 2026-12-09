# Azeroth Classifieds

**Find buyers, sellers, services, and groups in WoW Forever.** Azeroth Classifieds turns chat posts into a searchable board. Pick a listing to read the full message, open a linked item, or whisper the player.

<!-- ![Trade shows selling and buying posts side by side, with a selected item listing in the details pane.](https://raw.githubusercontent.com/ceramicwhite/AzerothClassifieds/master/docs/screenshots/trade.png) -->

## Browse Trade, Group Finder, and LF & LFW

- **Trade** splits `WTS` and `WTB` posts into separate columns. Show everything, item listings, or other offers.
- **Group Finder** collects posts that start with `LFG`, `LFM`, or `LF2M`-style requests. It also picks up posts from the LookingForGroup channel.
- **LF & LFW** puts players looking for a service on one side and players looking for work on the other. Try `LF Enchanter` and `LFW Enchanter`.

Type an item name, player name, channel, or phrase in the search box to narrow the current view. The addon keeps collecting posts with its window closed. Listings expire after an hour, and a repeat post moves its listing back to the top.

<!-- ![Group Finder shows recent group recruitment posts and the selected post's details.](https://raw.githubusercontent.com/ceramicwhite/AzerothClassifieds/master/docs/screenshots/group-finder.png) -->

<!-- ![The LF & LFW tab shows players requesting and offering services in separate columns.](https://raw.githubusercontent.com/ceramicwhite/AzerothClassifieds/master/docs/screenshots/services.png) -->

## Get alerts and filter out unwanted posts

Open **Options > Chat Rules** to add a **Notification** for something you want to find, such as `Black Lotus` or `Dire Maul`. A match plays a sound and shows a local chat alert, even when the window is closed.

<!-- ![The Notifications tab shows saved keywords that trigger a sound and a local chat alert.](https://raw.githubusercontent.com/ceramicwhite/AzerothClassifieds/master/docs/screenshots/notifications.png) -->

Add an **Ignore** rule to hide matching posts from your classifieds and silence their alerts. Both kinds of rules match without regard to case. A plain keyword can match anywhere in a message. Use `*` for varying text in a full-message pattern such as `WTB port *` or `WTB summon *`. Rules are saved between sessions.

<!-- ![The Ignore tab shows saved wildcard rules for port and summon requests.](https://raw.githubusercontent.com/ceramicwhite/AzerothClassifieds/master/docs/screenshots/ignore-rules.png) -->

## Make the window yours

- Switch between **Dark** and **Light** in Options.
- Drag the window or resize it from the bottom-right corner.
- Set how much the window fades while you move. It stays fully opaque on flight paths.
- Left-click the minimap icon to open or close the board. Right-click it to open Options.

## Chat commands

| Command | Opens |
| --- | --- |
| `/azc` | Toggles the main window |
| `/azc lfg` | Group Finder |
| `/azc services` | LF & LFW |
| `/azc rules` | Chat Rules |
| `/azc options` | Options |

Use `/azc clear` to clear the current listings.

## Installation

Made for **WoW Forever 1.60.1**. If installing manually, extract the single `AzerothClassifieds` folder into `Interface/AddOns/`, enable it in the game's AddOns list, then log in and type `/azc`.

The chat notification feature was inspired by **ChatWatcher** by Torick.
