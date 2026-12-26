# Roadmap

## What works

- **Tested**: done by hand with the real app, with version and date
- **Expected**: built for it and covered by `make test`, not yet tried with the real app
- **Unknown**: no copy of the app here, or no sign that it can be controlled

### Players

| Player | Play, next, previous | Volume | State |
| --- | --- | --- | --- |
| Spotify | AppleScript | yes | Tested 2026-12-26, reacts in under 0.1 s. Volume expected |
| Apple Music | AppleScript | yes | Expected |
| VOX | AppleScript, words checked against another project | yes | Unknown |
| Swinsian | AppleScript, commands as in its documentation | not documented | Unknown |
| Doppler | AppleScript | | Unknown |
| Cider, DaftCloud | no sign of AppleScript support | | Unknown |

### YouTube and YouTube Music

| Browser | With JavaScript allowed | Without | State |
| --- | --- | --- | --- |
| Chrome | the tab that plays, nothing moves | YouTube is shown for a moment, the tab and app from before come back | Tested 2026-12-26: play, pause, next, two tabs, behind another tab, with Spotify open |
| Safari | the same | through macOS while it is heard, else shown for a moment | Tested 2026-12-26 without JavaScript: play, pause, also after a longer pause, with Spotify open |
| Edge | as Chrome | as Chrome | Expected |
| Search | not possible | through macOS while it is heard, else only if YouTube is in front | Expected |
| Arc, Dia, Brave, Vivaldi, Opera, Chromium, Orion | as Chrome or Safari, if they use the same words | | Unknown |
| Firefox, Zen, Waterfox | not possible | only if YouTube is in front | Unknown |

YouTube Music, volume and mute in the browser are built and expected to work, not yet tried by hand.

### What the tests showed

- A key passed on to macOS goes to the app that is "Now Playing". With Spotify open and paused, Chrome never got it (9 of 9 keys went
  to Spotify), Safari did, but only while it was heard and shortly after. So this way is used only for WebKit browsers that are heard.
- An open sound output does not mean sound: WebKit keeps it open long after. The reasons apps give macOS to stay awake are reliable.
- Asking a browser for its tabs one by one took up to 4 seconds and delayed every key. All at once takes 0.03 seconds.

## Next

1. **Try the rest.** Edge, Search, Apple Music, YouTube Music, volume keys, sleep and wake.
2. **A fixed signature for releases.** Releases are signed ad hoc, so every update loses the Accessibility permission. A Developer
   ID would solve it.
3. **Players Conduct does not know** (Tidal, Deezer, Qobuz, Amazon Music, Podcasts, web apps). Passing the key on to macOS is not
   reliable while another player is open. To find out: which of them can be reached another way, for example through their menu bar.

## Later

- Drop or fix the players without a sign of AppleScript support
- Say in the Access page whether JavaScript is really allowed, per browser
- Repair `project.yml` (Sparkle is missing), new picture of the menu, website texts and contrast
- A pass with VoiceOver and the keyboard alone
