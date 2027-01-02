# Roadmap

## What works

- **Tested**: done by hand with the real app, with version and date
- **Expected**: built for it and covered by `make test`, not yet tried with the real app
- **Unknown**: no copy of the app here, or no sign that it can be controlled

### Players

| Player | Play, next, previous | Volume | State |
| --- | --- | --- | --- |
| Spotify | AppleScript | yes | Tested 2026-12-26, reacts in under 0.1 s, volume and mute |
| Apple Music | AppleScript | yes | Tested 2026-12-26: play, pause, next, previous, volume, mute, starting the closed app, Auto mode beside a paused Spotify |
| VOX | AppleScript, words checked against another project | yes | Unknown |
| Swinsian | AppleScript, commands as in its documentation | not documented | Unknown |
| Doppler | AppleScript | | Unknown |
| Cider, DaftCloud | no sign of AppleScript support | | Unknown |

### YouTube and YouTube Music

| Browser | With JavaScript allowed | Without | State |
| --- | --- | --- | --- |
| Chrome | the tab that plays, nothing moves | YouTube is shown for a moment, the tab and app from before come back | Tested 2026-12-26 both ways: play, pause, next, two tabs, behind another tab, with Spotify open. 2026-12-27 with JavaScript: volume, mute, YouTube Music with all keys |
| Safari | the same | play and pause through macOS while it is heard, the rest and after a pause shown for a moment | Tested 2026-12-27 without JavaScript: play, pause, next, previous, mute, with Spotify open. YouTube Music: the same, and its volume |
| Edge | as Chrome | as Chrome | Expected, its scripts compile, no key tried yet |
| Search | not possible | everything from behind: its floating video or the player in its sidebar, at once. Else YouTube is shown inside Search's window for about a second. No app comes to the front | Tested 2027-01-02 with Search 1.0.31: single video, playlist, YouTube Music; floating and not; minimized (also with YouTube as the front tab), hidden, from another desktop, sidebar folded; macOS's picture in picture, also minimized; play, pause, next, previous, mute; three quick presses of next |
| Arc, Dia, Brave, Vivaldi, Opera, Chromium, Orion | as Chrome or Safari, if they use the same words | | Unknown |
| Firefox, Zen, Waterfox | not possible | only if YouTube is in front | Unknown |

Without JavaScript the volume keys change the Mac's volume for YouTube, and YouTube Music's own volume there.

### What the tests showed

- While macOS shows a permission question, every script and every look at permissions waits for the answer. That stopped all keys, so
  permissions are now looked up beside the key press.
- A key passed on to macOS goes to the app that is "Now Playing". With Spotify open and paused, Chrome never got it (9 of 9 keys went
  to Spotify), Safari did, but only while it was heard and shortly after. So this way is used only for WebKit browsers that are heard.
- An open sound output does not mean sound: WebKit keeps it open long after. The reasons apps give macOS to stay awake are reliable.
- Search never gets the reason that macOS holds for Safari. It says itself that a media element plays, at once and also while hidden.
- YouTube ignores "next" from macOS for a single video, so next and previous use its own shortcut.
- YouTube takes the arrow keys for the volume only while its player has the focus, otherwise the page scrolls. So they are not used.
- Its shortcut for "previous" works only in playlists. A single video starts again instead.
- While YouTube is shown for a moment, a key typed just then can land there. Allowing JavaScript avoids that.
- Search gives the media keys back ten seconds after a pause in the background (its setting "Keep media keys on a paused tab" is off at first).
  So macOS could pause it, but not start it again. Its floating window has a real play button, which works at any time.
- Search takes keys from behind, sent only to its process. Its floating video takes them directly once it is raised, which changes no order of
  windows and also works while the others are minimized. That takes 0.1 seconds. A hidden tab without it has to be shown first.
- Asking Search for its tabs takes 0.13 seconds, Accessibility a few thousandths. So the tabs are only looked at when nothing else fits.
- Return in "Search Tabs…" searches the web in a new tab if no open tab has the title. So it is only pressed if the first result is at YouTube.
- macOS's picture in picture has a button for play and pause. It comes back only if the video plays when its tab is left, so after next the
  tab stays until the new one plays. While a video loads, YouTube ignores next, so it is repeated until the address changes.
- A page just shown takes keys as soon as its player is there. Conduct checks play, pause and next by YouTube's play button or the address.
- From another desktop, Accessibility lists no windows of Search except its main one. A minimized window opens for about a second and is
  minimized again.
- Search's floating window hides YouTube's own buttons from Accessibility, and a click on a tab from behind does nothing. "Search Tabs…"
  can be filled in and brings the tab.
- Escape closes a small window of Search together with the video, and does not close its tab finder from behind. It is not sent there.
- Apple Music says it is ready, but a play in the first half second only loads the track. Conduct now looks and tries again (3 of 3).
- The `mute` of Apple Music sets the volume to 0 and never brings it back. Conduct remembers the volume itself, as for the others.
- Asking a browser for its tabs one by one took up to 4 seconds and delayed every key. All at once takes 0.03 seconds.

## Next

1. **Try the rest.** Edge, sleep and wake. Spotify playing on another
   device (Connect) keeps its volume at 100 there and did not take the volume keys: find out whether Conduct can tell, and say so.
2. **No warning at the first start.** Releases have a fixed signature since 1.1.0, which keeps the permissions. The warning of macOS
   needs a Developer ID and notarization.
3. **Players Conduct does not know** (Tidal, Deezer, Qobuz, Amazon Music, Podcasts, web apps). Passing the key on to macOS is not
   reliable while another player is open. To find out: which of them can be reached another way, for example through their menu bar.

## Later

- Drop or fix the players without a sign of AppleScript support
- Say in the Access page whether JavaScript is really allowed, per browser
- Repair `project.yml` (Sparkle is missing), new picture of the menu, website texts and contrast
- A pass with VoiceOver and the keyboard alone
