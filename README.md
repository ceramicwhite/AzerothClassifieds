# AzerothClassifieds

Azeroth Classifieds is a World of Warcraft Forever addon that organizes public
chat into Trade, Group Finder, and LF & LFW listings. It supports search, linked
items, whispers, and light and dark themes.

Copy the `AzerothClassifieds/` folder into `Interface/AddOns/` and restart WoW.
Open the addon with `/azc` or the minimap icon.

Open **Options > Chat Rules** or enter `/azc rules` to add, edit, or remove rules.
**Notifications** play a sound and show a local chat message when a keyword
matches. **Ignore** skips matching posts in addon listings and notifications.
Rules match without regard to case. Plain keywords match anywhere in the
message. Use `*` for any text in a full-message pattern such as `WTB port *` or
`WTB summon *`.

Your character's own messages are hidden from listings and notifications by
default. Turn off **Hide your own messages** in **Options > Chat** to include them.

Recent listings carry over when you log into another character on the same
realm or Forever ruleset and faction. Listings expire after 15 minutes by
default, including time spent logged out. **Options > Listings** sets the
expiry and when the age beside the posted time changes from green to yellow
and then red. The default color changes are at 5 and 10 minutes.

**Share public listings** is on by default under **Options > Listings**.
Players on the same ruleset and faction can share Trade, Services, and Group
Finder listings from General, Trade, World, and LookingForGroup. Listings
travel through addon messages to guild or group members and connected
players. The addon can discover peers from World and LookingForGroup chat,
or you can enter `/azc connect First Surname` to connect to someone directly.
Both players need sharing enabled. A shared listing shows its original
author, channel, and posting time. Turning sharing off stops the exchange
and removes shared rows from your lists.

See [Repository Guidelines](AGENTS.md) for local development. The addon and
local playtest server are available under the [MIT License](LICENSE).

## Releases

Build an installable ZIP with `scripts/package.sh`. Update the TOC version and
changelog together, then push a matching tag such as `v2.3.1` to publish the
same ZIP to GitHub and CurseForge project `1863671`. A manual Actions run
builds an artifact for testing.

The CurseForge upload uses the `CURSEFORGE_API_TOKEN` repository secret. If
an upload fails, check the project's Files tab before rerunning the failed
CurseForge job so an accepted upload is not submitted again.
