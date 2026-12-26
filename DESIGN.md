# Conduct: design

**Core flow:** press a media key, the right player reacts. Everything else stays out of the way.

- **System parts first.** Settings are a sidebar with grouped forms, the menu is a plain menu. The only own controls are the
  shortcut recorder and the order buttons.
- **Say what is going on.** The menu's first line and the sidebar's header show who gets the keys. Without access the icon is
  faint and the menu leads to the Access page.
- **Never surprise.** No player is launched or stopped by accident, no volume jumps, no window at login, nothing is typed into a
  page that is not YouTube. In doubt: quieter, and do nothing.
- **Ask when it matters.** Permissions are asked for with a click and a reason. Undo instead of "Are you sure?".
- **Text.** System text styles, one line of help per row, plain words. English, German (du), Spanish, Turkish. `make test` finds
  missing, unused and broken texts.
- **Colour.** System colours in light and dark. Green and orange always come with a symbol or a text.
- **Motion.** Only the order list moves, and not with Reduce Motion.
- **Look at it:** `make snapshots LANGUAGE=de` draws every page in light and dark.
