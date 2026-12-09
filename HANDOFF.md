# AzerothClassifieds handoff

## Read this first

The user will move and rename the entire project in Finder from `/Users/jazzy/Downloads/ChatWatcher_LFG_TRADE` to `/Users/jazzy/Documents/GitHub/AzerothClassifieds`. The next Local Codex session should open the destination, restore the existing `master` commit from the bundle, and resume development from version **2.2.0**. The project is MIT-licensed. The user wants the LAN playtest server available while development continues.

## Current state

- The Downloads folder is the active workspace until the user moves it. It has no `.git` directory. The verified `AzerothClassifieds.bundle` contains all committed source and `refs/heads/master` at `09a83e57180fbb04da1c9bba1c0837c27d1f5bb3` (`Establish Azeroth Classifieds for repeatable addon releases`). The commit was created in a temporary local checkout and that checkout was clean. Restore the bundle instead of creating duplicate history.
- The user confirmed earlier addon changes worked in-game and later said they installed only the `AzerothClassifieds/` folder. The 2.2.0 UI, chat routing, and archive were checked headlessly. Live in-game testing of 2.2.0 is still pending.
- The last verified listener was the Python dev server on `192.168.1.104:8003`, PID 10352 at handoff time. Treat that PID as historical and identify the current process before touching it. The original dev server on port 8002 belongs to a separate workflow.
- GitHub and CurseForge publication are still unconfigured. The repository includes workflows and packaging metadata. There is no published release, Git remote, or authorized webhook setup in this workspace.

## What changed during this session

| Stage | Work and decisions |
| --- | --- |
| Starting point | The original WoW Forever 1.60.1 addon was `ChatWatcher_LFG_TRADE`, a standalone Lua file and TOC. It watched Trade and group recruitment chat, captured listings for 60 minutes, and opened its window at login. Added `AGENTS.md` with contributor guidance. |
| 1.1.0 | Added a bottom-right resize grip and responsive listing row counts. The window starts hidden and still collects listings. Added a draggable minimap launcher with a custom chat icon, left-click window toggle, and right-click Options. Put the Options action beside Clear. Added persisted window dimensions, minimap visibility and ring position, Reset Window, and Escape registration. |
| Playtest server | The shared port 8002 server belonged to a different project. This session could read its layout but lacked write access to its downloads directory. Built a separate Python dev server on port 8003 that serves ZIPs from `dist/` and accepts text and files from Windows. Created a macOS launcher that leaves it running in the background. The user successfully started it from macOS outside the sandbox. |
| 1.2.0 | Making the window movable only from the title area was frustrating for the user. Added drag handlers across blank header, toolbar, listing, and detail surfaces. The window can sit partly off-screen and recenters if moved out of reach. Added Auctionator To Go-style movement fade, a 10–100% opacity slider, and full opacity on taxi flights. Fade defaults to enabled at 40% while moving. |
| 2.0.0 | Rebranded the addon as Azeroth Classifieds, including the installed folder, TOC, saved variable, visible text, colors, and icons. The new minimap art is an original gold notice with a teal pin. Added `/azc` and `/azerothclassifieds`, and kept `/cwatch` and `/chatwatch` as aliases. Temporarily shipped a manifest-only legacy folder to carry settings over from the old install. |
| 2.1.0 | Redesigned the full interface with separate view tabs, prominent search, better buying and selling cards, draggable scrollbars, selected-row states, and a dedicated detail pane. Dark is the default. Options > Theme applies Dark or Light immediately and persists it. Light-theme item link colors are darkened for contrast while clickable link targets are preserved. |
| 2.2.0 | Added the LF & LFW tab and `/azc services`. `LF Enchanter` and `LFW Enchanter` go into separate columns, with search, selection, and Whisper. Added player `/say`, verified General and `/yell`, and maintained Group Finder routing for `LF2M`. Removed the old migration folder and its TOC dependency at the user's request. The current ZIP installs only `AzerothClassifieds/`. |
| Repository setup | Added root and packaged MIT licenses, README, changelog, Git ignore and line-ending rules, a release ZIP script, push/PR CI, a tag/manual release workflow, and CurseForge `.pkgmeta`. The sandbox blocked writing repository metadata in the Downloads workspace, so the initial commit was created in a separate checkout and saved as a bundle. |

## Where the implementation lives

- `AzerothClassifieds/AzerothClassifieds.lua` is the standalone addon. Start at `GetClassifiedType` and `GetChatSource` for routing, `AddClassifiedListing` and `AddLFGListing` for storage and deduplication, and `RenderListingPanel` and `SetView` for navigation and list display. `ApplyTheme`, `CreateOptions`, and `LoadSettings` manage appearance and preferences. `UpdateFadeTarget` handles movement and taxi detection.
- `AzerothClassifieds/AzerothClassifieds.toc` declares client interface `16001`, version `2.2.0`, and `AzerothClassifiedsDB`. That saved table holds preferences. Listings stay in memory. The existing internal main-frame name `TradeWatchFrame` preserves the WoW layout-cache key.
- Trade classifies anchored `WTS` and `WTB` tokens from General, Trade, Say, and Yell. Group Finder recognizes `LFG`, `LFM`, and `LF<number>M` from those sources and World. The dedicated LookingForGroup channel also supplies unprefixed group posts. Standalone `LF` and `LFW` with content go to their own tab across all watched sources, including World and LookingForGroup. Service posts from LookingForGroup are routed once. The parser keeps `LF2M` in Group Finder and skips unrelated channels, secret chat values, and player-message events outside the watched set.
- Matching repeat posts refresh their channel, timestamp, and expiry. Clear empties every view. Resizing adjusts the reusable row pools, and the Trade filter choice is retained when switching tabs. Keep listing rows, item links, search, and buttons clickable while blank areas remain draggable.
- `AzerothClassifieds/Media/minimap.tga` is the 64×64 uncompressed 32-bit TGA used by the minimap, title bar, and TOC. Visual QA previews are under `.omx/state/azeroth-ui/` and `.omx/state/azeroth-services/`. They are headless widget renders.
- `AGENTS.md` holds repository conventions. The user wants `.omx/` ignored. `.gitignore` also excludes the local `feedback/` inbox, generated `dist/` ZIPs, and the recovery bundle. Keep this handoff local.

## Reference addon and lessons

The user asked to learn from Auctionator To Go at `/Users/jazzy/Documents/GitHub/AuctionatorHistory`. The reference was read without edits. Useful starting points are `AuctionatorToGo/UI/Window.lua`, `UI/Minimap.lua`, `UI/Settings.lua`, `UI/Fade.lua`, `Core/Main.lua`, `tests/ui_stub.lua`, `scripts/package.sh`, the GitHub workflows, and `.pkgmeta`.

Patterns carried over include loading saved preferences on the addon's own `ADDON_LOADED` event, opening the window on demand, reusing visible rows, keeping the launcher independent of the window, polling movement only while needed, separating live WoW verification from widget-stub tests, and shipping an install-ready ZIP keyed to the TOC version.

## Restore Git after the Finder move

Start a new **Local** Codex chat in the destination and have it read this file. From that chat or macOS Terminal, confirm the moved folder contains `AzerothClassifieds.bundle`. If there is already a `.git` entry, inspect it before running any initialization.

```sh
cd /Users/jazzy/Documents/GitHub/AzerothClassifieds &&
git bundle list-heads AzerothClassifieds.bundle &&
test ! -e .git &&
git init -b master &&
git bundle verify AzerothClassifieds.bundle &&
git fetch ./AzerothClassifieds.bundle refs/heads/master &&
git reset --mixed FETCH_HEAD &&
git log -1 --oneline &&
git status --short --branch &&
git check-ignore .omx/state/session.json
```

Expect `master` at `09a83e5`. The mixed reset restores the index and commit while preserving working files. Review unexpected changes before staging. `HANDOFF.md` can show as untracked. Keep it local through `.git/info/exclude` or remove it after the new session has read it.

## Dev server after the move

- `Start ChatWatcher Dev Server.command` is the existing launcher filename. It starts `dev_server.py` in the background, serves `dist/`, and saves text and attachments into `feedback/`. File uploads are limited to 30 MiB each. The startup log is `.omx/state/chatwatcher-server/server.log`.
- The old process was started from Downloads and uses the old absolute download path. After the move, coordinate stopping that verified process and relaunching from the new project folder. Verify the Windows page at `http://192.168.1.104:8003/`. A launcher rerun while the old listener occupies port 8003 will report that the port is already in use.
- The earlier running server only listed ZIP names beginning with `ChatWatcher_LFG_TRADE-`, so releases temporarily had compatible download aliases. The current server code accepts and lists the canonical `AzerothClassifieds-*.zip` names after relaunch. Use `dist/AzerothClassifieds-2.2.0.zip` for the current release. Its packaged license and changelog were added after the older live alias was built.
- The shell sandbox denied both listening on the LAN port and connecting with curl, even when the listener was up. Native macOS Terminal successfully started it. A Mac browser was used to confirm the live ZIP listings. Avoid changing the unrelated port 8002 service.

## Verification and release checklist

1. Run `luac -p AzerothClassifieds/AzerothClassifieds.lua` and `scripts/package.sh`. The package script checks the TOC, changelog, packaged MIT license, and ZIP integrity. `scripts/package.sh v2.2.0` additionally validates the tag version.
2. If still present, the latest headless regression command is `lua /private/tmp/azeroth-classifieds-services-tests.lua`. It passed under Lua and LuaJIT and uses the Auctionator To Go widget stub on this Mac. The helper scripts in `/private/tmp` are temporary and outside the bundle. `/private/tmp/azeroth-services-visual.lua` produced headless previews, and `/private/tmp/azeroth-server-smoke.py` tested uploads and downloads without a LAN bind. The committed CI currently runs Lua syntax and packaging checks.
3. For WoW testing, install the single folder under `Interface/AddOns/`. Verify LF and LFW prompts in the new tab, LFG routing, clickable item links, window movement, instant theme switching, and taxi opacity. Use the dev server to get Windows feedback.
4. Before a hosted release, confirm the intended GitHub remote and visibility with the user if they are unspecified. Connect the intended CurseForge project to the repository webhook when authorized. The GitHub workflow supports matching version tags and a manual artifact-only run. Keep the TOC version and changelog in sync. No tag has been pushed for this setup.

## What blocked the local move

Git initialization at the original Downloads path failed with `Operation not permitted` for `.git`. Creating or moving to `/Users/jazzy/Documents/GitHub/AzerothClassifieds` produced the same error. The session's granular approval policy rejected the elevated move. Retrying after the user changed app settings still failed in that session. The bundle and Finder move preserve a complete project without relying on the old session's permissions.
