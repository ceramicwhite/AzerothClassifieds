# Repository Guidelines

## Project Structure

- `AzerothClassifieds/AzerothClassifieds.lua` contains configuration, chat parsing, in-memory listings, UI rendering, and event and slash-command handlers for WoW Forever 1.60.1.
- `AzerothClassifieds/AzerothClassifieds.toc` declares interface version `16001`, addon metadata, and Lua load order. `AzerothClassifieds/Media/` contains the minimap icon.

## Local Development

- Extract the `AzerothClassifieds/` folder into `Interface/AddOns/`. Enable Azeroth Classifieds in the client and use `/reload` after Lua edits.
- Run `luac -p AzerothClassifieds/AzerothClassifieds.lua` for a syntax check. The client loads the Lua file directly from the manifest.
- Use `/azc` to toggle the window, `/azc lfg` for Group Finder, `/azc services` for LF & LFW, and `/azc clear` to reset listings. `/azerothclassifieds`, `/cwatch`, and `/chatwatch` also work.
- Use Options > Theme to switch between Dark and Light. Theme changes take effect immediately and are saved across sessions.

## Coding Style

Use four-space indentation, `PascalCase` for helper functions, `camelCase` for local state and fields, and `UPPER_SNAKE_CASE` for constants. Keep new helpers local, reuse the existing listing and rendering functions, and preserve CRLF line endings in the Lua and manifest files. This checkout has no configured formatter or linter.

## Testing

This checkout has no automated test suite or coverage target. Smoke-test with chat from another character. Verify that `WTS` and `WTB` from General, Trade, `/say`, or `/yell` land in Trade. Check that `LF Enchanter` and `LFW Enchanter` land in separate columns and that `LF2M` in World and unprefixed LookingForGroup posts appear in Group Finder. Exercise search, duplicate refresh, item links, and Whisper.

## Commits and Pull Requests

Use an intent-first commit subject and record verification in Git trailers. In the pull request, describe the behavior change, record the in-client checks you ran, link the relevant issue when available, and include screenshots for visible UI changes.
