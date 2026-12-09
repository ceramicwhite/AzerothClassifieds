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

See [Repository Guidelines](AGENTS.md) for local development. The addon and
local playtest server are available under the [MIT License](LICENSE).

## Releases

Build an installable ZIP with scripts/package.sh. Update the TOC version and
changelog together, then push a matching tag such as v2.2.0 to publish a GitHub
release. A manual Actions run builds an artifact for testing.

For CurseForge, connect the GitHub repository under Automatic Packaging and
configure its push webhook. CurseForge uses .pkgmeta to build the release from
the tag. See [CurseForge Automatic Packaging](https://support.curseforge.com/support/solutions/articles/9000197281).
