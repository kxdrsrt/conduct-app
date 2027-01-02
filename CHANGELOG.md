# Changelog

All notable changes to Conduct are documented here.

## [Unreleased]

## [1.1.2] - 2027-01-02

### Fixed

- Search: pause looks whether it arrived. If macOS gave the key to another player, Conduct pauses the video itself

## [1.1.1] - 2027-01-02

The media keys now control YouTube in the Search browser while it stays in the background.

### Fixed

- Search: all keys work while it stays in the background, also minimized, on another desktop and with YouTube in a hidden tab
- Search: play works again after a pause, before it did nothing once ten seconds had passed
- Search: with several YouTube tabs, Conduct controls the one that is heard
- Search: nothing is typed into another page, and the tab from before comes back

### Changed

- Search: with the floating video or the player in the sidebar, pause and play take about 0.1 seconds and nothing moves. Otherwise YouTube is shown inside Search's window for a moment
- Search: works with its own floating window and with the picture in picture of macOS

Tested with Search 1.0.31: [ROADMAP.md](https://github.com/kxdrsrt/conduct-app/blob/main/ROADMAP.md)

## [1.1.0] - 2026-12-27

Conduct finds the right player at every key press, controls YouTube in the browser reliably, and says when a command did not arrive.

**Coming from 1.0.0:** Please download this version once by hand and replace the old app, 1.0.0 cannot install it by itself. Updates have a new signing key. From 1.1.0 on they install automatically again.

**Before you update:** Conduct now needs macOS 14 or later. After this update macOS may ask for the Accessibility permission once more.
If the keys do not react, remove Conduct under System Settings > Privacy & Security > Accessibility and add it again. Later updates keep the permission.

Which players and browsers are tested: [ROADMAP.md](https://github.com/kxdrsrt/conduct-app/blob/main/ROADMAP.md)

### Fixed

- Automatic update checks start with the app, not with the first look at the About tab
- Auto mode asks the players at every key press, instead of keeping the last target for five minutes
- Auto mode no longer pauses or launches players when it has not looked for them yet
- VOX is recognized as playing and can be paused
- Volume keys keep working for the Mac when no player is open to take them, holding mute no longer reaches macOS
- Unmuting returns to the volume from before, not to 50 %
- Resume on wake plays only what played before sleep, and never launches or pauses a player
- The media keys start to work whenever the Accessibility permission is granted, not only within five minutes
- YouTube: finds the tab in any open browser and controls the one that plays, not the first one
- YouTube: next and previous no longer need the browser in front when JavaScript is allowed
- YouTube: works in the background without JavaScript, the tab and app from before come back
- YouTube: never types into another page, right shortcuts for YouTube Music, stays in full screen
- The hint "Conduct - Media Key Router" no longer gets stuck on the screen
- A second instance always quits, two would both react to every key
- A hung player, or an open question of macOS about permissions, no longer blocks the keys
- Apple Music: play from stop works in every system language and leaves shuffle alone
- Apple Music: starts to play after Conduct opened it, instead of staying paused
- Apple Music: unmuting brings the volume back
- YouTube: next and previous work in browsers with WebKit, which ignored them for a single video
- YouTube: previous starts a single video again, also without JavaScript
- YouTube: without JavaScript the volume keys change the Mac's volume instead of scrolling the page
- The shortcut to switch apps skips apps that are not installed and returns to Auto
- Notifications ask for their permission (now off by default, they never appeared before)
- German, Spanish and Turkish texts with broken characters
- Shortcut names follow the keyboard layout, leaving the page ends a recording
- No window at login, closing the introduction no longer hides the settings
- Reset leaves the update settings alone

### Changed

- Releases are signed with a fixed certificate, so updates keep the permissions from then on
- Settings with a sidebar: General, Player, Keys, Access, About
- One page of introduction instead of five, the permission is asked for with a click
- The menu shows the current target and only installed players, and the icon is faint while access is missing
- Opening Conduct shows the settings, the separate status window is gone
- Settings are reset at once and can be undone
- Requires macOS 14 or later

### Removed

- The double-tap setting: it never had an effect

### Added

- A command that does not arrive is shown: a warning sign in the menu bar and the reason in the menu
- The Search browser
- The Access page shows both permissions, for each player
- Auto mode notices YouTube playing in a browser
- `make test` (offline checks) and `make snapshots` (windows as pictures)

## [1.0.0] - 2026-06-22

The first public release of Conduct - a lightweight menu bar conductor for your media keys.

### Media Key Routing

- Route media keys (play/pause, next, previous) to your preferred music app
- **Auto mode** - smart detection of the currently active/playing player, with a configurable priority order
- **9 supported players**: Apple Music, Spotify, Doppler, Vox, Swinsian, Cider, DaftCloud, and YouTube
- **YouTube browser control** - JavaScript injection with a keystroke fallback across 13 browsers
- Volume key redirection to in-app volume
- Double-tap next/previous for skip-two or restart
- Global hotkey to cycle the target app
- Pause other players on play, and resume playback on wake

### Settings Window

- **Sizes to fit each tab** - every section sizes to its own content, so the full Auto Priority list is always visible without scrolling
- **Rock-solid tab bar** - the navigation row never jumps or drifts when switching sections, even on the largest size changes
- **Sliding selection indicator** - the highlight glides smoothly between tabs at a constant size, with no stretching or jank
- **Live animated drag-reordering** - Auto Priority entries shuffle dynamically with a spring animation as you drag
- **Auto Priority and Detection** - sorted by popularity (Spotify, Apple Music, YouTube, DaftCloud, Doppler, Cider, Vox, Swinsian), with larger app icons
- **Global shortcut row** stays visible (greyed out) when disabled, instead of disappearing
- CMD+W closes the frontmost window
- Donation links (Ko-fi, GitHub Sponsors, Open Collective, Patreon, Liberapay) in the About tab

### System

- Launch at login (SMAppService on macOS 13+, LaunchAgent on 11-12)
- First-launch onboarding wizard with an **"Everything It Does"** feature tour
- Hiding the menu bar icon runs the app silently in the background with no Dock icon; re-open from Spotlight or Finder to access settings
- Localized in English, German, Spanish, and Turkish

### Project

- `FUNDING.yml` enables the Sponsor button on the repository
- Support section on the project website with donation buttons
- `CONTRIBUTING.md` with localization contributor guide
