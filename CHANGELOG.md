# Changelog

Notable changes to Beamhook. The signed & notarized official build for each
release is available on [Gumroad](https://ppixu.gumroad.com/l/beamhook) (€5,
one-time, includes all 1.x updates); building from source is always free.

## [1.5.10] — 2026-12-29

### Changed

- Apps and browser tabs appear in the menu much sooner after you open it.
  Beamhook now asks all your browsers' tabs at the same time, and starts as
  the menu opens rather than after its animation.
- Tabs that Chrome has put to sleep no longer hold up the rest of the list
  each time it refreshes.

## [1.5.9] — 2026-11-27

### Fixed

- Chrome media tabs now appear in Beamhook when another app runs a headless
  copy of Chrome. Playback and volume controls target the tabs in your browser.

## [1.5.8] — 2026-11-26

### Changed

- Hooking an app from the source-picker overlay slides its row smoothly to
  the top, and the app it replaced stays listed until the overlay closes.
- The menu-bar icon no longer bobs when an app is hooked; moving it made the
  menu bar jump and glitch.

## [1.5.7] — 2026-11-26

### Fixed

- A muted app no longer plays a second or two of sound when it opens a new
  window or tab. Chrome, Brave, Claude and other browser-based apps start a
  fresh process for those, and Beamhook now mutes it the moment it appears.

### Changed

- Rows in the menu and in the source-picker overlay slide to their new place
  when the order changes, and a row stays put while the menu is open instead
  of vanishing from under the pointer.
- Muted rows in the overlay recede in light mode instead of looking like a
  raised grey button.

## [1.5.6] — 2026-11-13

### Fixed

- The overlays now really use clear Liquid Glass that follows your light or
  dark appearance, with round corners matching the macOS volume overlay. 1.5.5
  still drew a flat panel with clipped edges and cut-off corners.

## [1.5.5] — 2026-11-13

### Changed

- The play/pause, volume and source-picker overlays use the same clear Liquid
  Glass as the macOS volume overlay, instead of a flat grey panel, with
  smoother rounded corners.

## [1.5.4] — 2026-10-30

### Fixed

- Beamhook no longer quits unexpectedly while it lists browser tabs. 1.5.3
  could crash with the menu open and Chrome, Brave, Arc or Vivaldi running.

## [1.5.3] — 2026-10-28

### Fixed

- Play/pause on Chrome, Brave, Arc and Vivaldi tabs works again, and every
  playing tab is listed in the menu. In 1.5.2, tabs went missing at random and
  presses on a browser tab could do nothing.

## [1.5.2] — 2026-10-28

### Fixed

- Playing tabs in Chrome, Brave, Arc and Vivaldi show up in the menu again
  when the browser has put other background tabs to sleep. With many sleeping
  tabs, they could take minutes to appear, or never did.

## [1.5.1] — 2026-10-16

### Fixed

- A playing browser tab now appears in the menu right after it opens, instead
  of a few seconds later.

## [1.5.0] — 2026-10-12

### Added

- **Headphone buttons control the hooked app.** Play/pause and next/previous
  on AirPods and Bluetooth headsets now reach the app Beamhook is hooked to,
  just like the keyboard's media keys. Taking an AirPod out pauses the hooked
  app and never starts playback. On by default; turn it off in Settings →
  General. Beamhook appears as Now Playing in Control Center to receive these
  buttons.

## [1.4.5] — 2026-10-08

### Fixed

- Menu-bar app and browser-tab volume sliders now adjust sound while dragging,
  without waiting for the mouse to be released.

## [1.4.4] — 2026-10-08

### Added

- **Spotifast is a built-in target.** The Spotify client has no AppleScript, so
  Beamhook presses its Playback menu items, and its volume and mute go through
  the per-app audio tap.

### Changed

- Muted apps and tabs, and any set below 25% volume, now stay in the menu's
  and the volume overlay's short list even after they stop playing, so they
  are easy to turn back up.

### Fixed

- Screen Sharing now appears in the full app list while running and joins the
  shortlist when audio is detected, including audio from its conferencing service.
  When FaceTime is also open, shared conferencing audio gets a separate row.
- Per-app volume no longer silences an app whose audio plays from one channel
  only, such as a right-speaker-only test in Safari.
- If per-app volume can't replay an app's audio, Beamhook releases it and the
  app plays normally again instead of staying silent until Beamhook quits.
- Without System Audio Recording permission, per-app volume and playback
  detection now stay off and Settings shows the permission hint, instead of
  silencing the app while reporting the permission as granted.
- An app whose captured audio stops arriving while it is still playing gets a
  fresh audio tap automatically instead of staying silent.

## [1.4.3] — 2026-10-04

### Changed

- Moving to the last shortlisted overlay source reveals the full app list for
  that session, keeping the selected source in place.
- Overlay selection has a brighter fill and visible outline in light mode.
- Muted app and browser-tab sliders in the menu dim and show “Muted.”

### Fixed

- Opening or refreshing the volume overlay no longer crashes from overlapping
  reads and writes of its source list.
- Menu audio discovery runs in the background instead of freezing the menu
  every two seconds. Closing the menu discards pending scan results.
- Menu-row hook icons draw at display resolution instead of using fractional
  image scaling, matching the sharper overlay rendering.

## [1.4.2] — 2026-10-04

### Fixed

- Volume-key overlays open from cached app data immediately, with slow audio
  discovery moved off the main thread.

## [1.4.1] — 2026-10-04

### Fixed

- Expanded-overlay play/pause icons keep their adaptive color when dimmed,
  fixing white icons on light glass.

## [1.4.0] — 2026-10-04

### Added

- **⏭ and ⏮ skip ahead and back on podcasts.** Spotify episodes, Apple
  Podcasts, long YouTube videos and web pages with no next button skip a few
  seconds instead of changing track. YouTube playlists and Bandcamp albums keep
  next/previous. On by default; a sub-option makes the keys always skip
  wherever Beamhook can seek.
- **Apple Podcasts is a built-in target.**

### Changed

- Only the hooked app shows a hook in the menu. Other rows drop the dim hook
  and keep its space, so names stay aligned.
- A hooked browser tab shows the hook on the tab only, not on the browser too.
- Long tab titles are cut short in the play/pause overlay instead of stretching
  it across the screen.

### Fixed

- Per-app volume, mute and sound detection work when the output device has
  inputs of its own, such as a USB audio interface with a microphone input.
  Beamhook previously rejected every app's audio on these devices, so apps
  like Safari, QuickTime Player and Podcasts showed an error, couldn't be
  adjusted, and never appeared as playing. Sound detection also ignores the
  device's own inputs, so a live microphone can't make an app look active.
- The volume overlay follows a switch between light and dark mode right away
  instead of keeping the old look until Beamhook restarts. This also fixes
  play/pause icons that turned white and hard to see after a switch.

## [1.3.3] — 2026-10-04

### Added

- QuickTime movie picker: select an open movie by title and keep media keys
  aimed at it when windows are reordered.

### Fixed

- QuickTime play/pause now uses valid AppleScript and preserves playback position.
- Unknown playback state no longer appears paused. Blocked Automation access
  shows a Settings link, and failed commands no longer report success.
- Both next/previous key-code pairs route to the hooked app. Unsupported
  commands do not reach an unrelated player, and repeats do not skip extra tracks.
- Playback subtitles use 50% black in light mode and 50% white in dark mode.
- Running players such as VLC now enter the shortlist when playing, even
  without audible samples. Playback discovery no longer depends on an app's
  row already being visible under “Show all.”

## [1.3.2] — 2026-10-03

### Fixed

- Sound detection now checks every sample instead of skipping through the
  buffer, fixing missed right-channel and repeating audio signals. This also
  restores active-app discovery and speaker feedback for affected apps,
  including Unity.
- Spotify's small playback subtitle uses the correct dim text color in both
  macOS appearances.
- Active menu hook icons are black in light mode and white in dark mode, and
  render directly at their final size for sharper edges.

### Changed

- Speaker arcs pulse outward in both the menu and overlay. The volume setting
  determines how many arcs react, with at least one whenever sound is detected.
- Expanded overlay controls follow the menu order: hook and name, play/pause,
  speaker, then volume.

## [1.3.1] — 2026-10-03

### Added

- Spotify artist and song tickers in the menu and expanded overlay, plus a
  smaller track subtitle in the playback overlay.
- Hook the selected overlay source with Command-H.
- When a browser has no remembered media tabs, Play can discover a playable
  video or audio tab and start it.

### Changed

- Restored the volume-key toggle at the bottom right of the menu, with options
  back at the top right. When enabled, plain volume keys open the expanded
  selector, its shortcuts work without Command, and Command-volume controls
  system volume even while the selector is open. With the toggle off, the
  existing Command shortcuts remain.
- Menus and the expanded overlay focus on apps producing sound or heard within
  the last two hours, while keeping the hooked source available. Use Show all
  in the menu to see the remaining apps.
- Browser tabs use smaller, single-line overlay rows. Refined selection and mute
  contrast, hook indicators, shortcut spacing, and playback feedback.

### Fixed

- Hooked Safari tab volume now uses the exact tab's cached level and a targeted
  write instead of rediscovering browser media for each read and write.
- Raising an app or tab's volume clears its mute.
- Idle browser audio helpers no longer disable volume controls for temporary
  stream-format failures. Improved audio setup diagnostics and error wording.
- Keep Safari visible consistently in both lists when it has a remembered tab,
  and keep both browser and selected-tab hook indicators active.
- Dismiss the menu before positioning the expanded overlay, prevent the options
  menu from flickering, and update overlay playback feedback promptly.

## [1.3.0] — 2026-10-03

### Added

- **Per-app volume, even without AppleScript.** Adjust the volume of sounding
  apps through Core Audio process taps, including Safari, Brave and other
  whole-browser app rows. Browser-tab sliders remain independent. Levels are
  saved per app and preserved when muting and unmuting. Requires macOS 14.2+
  and System Audio Recording permission; audio is processed live and never
  stored. Native app controls remain in use where available.
- **An expanded volume overlay.** Press Command with a volume key or Play to
  open the app-and-tab list. Command plus any arrow also expands a regular
  Beamhook overlay while it is visible. Command-Up/Down selects a source;
  Command-Left/Right adjusts its volume. Command-Page Up/Page Down also select.
  The list stays open while Command is held.
- **Playback and mute from the list.** Command-Play toggles the selected source;
  Command-Mute mutes it. While the list is open, volume keys adjust the selected
  source, and plain Mute does too when volume keys are hooked. Muting a tab
  preserves its previous level without silencing the whole browser.
- **Recently played tabs stay available for two hours.** Tabs Beamhook observes
  playing remain eligible after pausing, even when the browser goes silent or
  the menu closes. Playback renews the window; closed tabs are removed on the
  next scan. Up to three relevant tabs are displayed per browser. History is
  kept in memory and clears when Beamhook quits; an explicitly hooked tab
  remains available independently of its playback history.

### Changed

- The expanded overlay identifies the hooked source, animates speakers for
  sources producing sound, dims inactive volume bars, and labels muted bars.
  Muted rows have a distinct background. Playback indicators appear only on
  sources that support playback control, including individual browser tabs
  rather than whole-browser rows.
- Improved overlay text space, rounded selection highlights, contrast in both
  appearances, and shortcut labels with explicit Command symbols.
- Settings now calls the audio feature **Per-app volume and mute**. Turning it
  off restores normal output and clears saved levels and mutes. Process volume
  supports mono/stereo Float32 output; unsupported formats leave the original
  output intact and report the limitation.

## [1.2.1] — 2026-09-02

### Changed

- **Mute buttons are on by default.** They are the menu's answer for apps
  Beamhook can't otherwise control, so they no longer wait behind a setting.
  The System Audio Recording permission behind them is now requested the first
  time Beamhook starts after this update — right after Accessibility on a fresh
  install — instead of on the first mute. Turn the buttons off under
  Settings → General if you'd rather not have them.

## [1.2.0] — 2026-09-02

### Added

- **Mute any app from the menu — even ones Beamhook can't otherwise control.**
  Turn on "Mute buttons next to apps" under Settings → General and every app in
  the menu gets a speaker button. It works at the audio-system level, through a
  Core Audio process tap, so it needs no AppleScript: Electron apps, chat apps
  with notification chimes, and whole browsers can all be silenced with one
  click. Mutes survive Beamhook restarts; quitting Beamhook unmutes everything.
  Muting needs macOS 14.2 and the System Audio Recording permission, which
  macOS asks for on the first mute. Beamhook only listens for its own mute and
  never records or stores any audio. The setting is off by default.
- **The speaker shows what is actually making sound.** While an app or a
  browser tab plays, its speaker icon animates like a level meter. The signal
  is real rather than "has an audio stream open": a browser's playing tabs, a
  player's own reported state, and a live audio meter for apps that report
  nothing — so a paused player, or a Unity session sitting silent in play
  mode, stays still. When a browser plays from a page with no media player (a
  Web Audio chime, a voice chat), the row says so instead of hinting at a tab
  that isn't there.
- **⌘ + mute toggles the hooked app's mute.** The mute key follows the same
  rule as the volume keys: with "Volume keys" off, ⌘ + mute mutes the hooked
  app; with it on, the plain mute key does and ⌘ + mute reaches the system.
  Needs the mute setting above. An overlay confirms each press.
- The menu-bar icon draws a slash through the hooked app's badge while that
  app is muted.

### Changed

- Browser playback is now detected from the browser's audio helper process.
  Chrome, Brave, Arc and Vivaldi play audio in a helper that macOS's list of
  running apps doesn't include, which is why the "recently playing" list could
  miss a Chromium browser; the same fix is what lets a browser be muted.
- The switches in Settings are smaller.

## [1.1.11] — 2026-08-28

### Added

- **⌘ now flips which volume the hardware keys control.** The volume keys are
  routed to the hooked app only if you tick "Volume keys" for it, and that has
  always left the other direction unreachable: with the box unticked there was
  no way to change the hooked app's volume from the keyboard, and no reason to
  hold ⌘. Now the modifier means the same thing in both states — whichever
  volume the plain keys don't control.

  | "Volume keys" | volume key | ⌘ + volume key |
  |---|---|---|
  | off (default) | system | the hooked app |
  | on | the hooked app | system |

  The plain keys keep their existing behaviour exactly, macOS gives ⌘ + a
  volume key no meaning of its own, and the whole chord can be turned off under
  Settings → General. The hint beside the "Volume keys" checkbox and the one on
  the overlay now name whichever side ⌘ leads to, instead of only appearing
  when the keys were hooked.

### Fixed

- The volume keys are no longer swallowed while the hooked app isn't running.
  With "Volume keys" ticked for an app you had since quit, every press
  disappeared into a target that could not act on it; they now fall back to the
  system volume until the app is running again.

## [1.1.10] — 2026-08-09

### Added

- **The overlay now says when macOS handled a press.** With a browser hooked
  but tab control unavailable — JavaScript from Apple Events off, or the
  browser not running — Beamhook deliberately leaves the transport keys to
  macOS, which gives them to whichever app most recently played (often the app
  you just hooked away from). That silent hand-off made a hooked Brave appear
  to keep controlling Spotify. Play/pause now flashes "macOS handled
  Play/Pause" with the reason, so the degraded mode is visible and fixable at
  the moment it bites. Governed by the same Settings toggle as the play/pause
  overlay.

### Fixed

- Hooking a browser now scans it for media tabs immediately instead of waiting
  for the popover's refresh loop. Closing the popover right after choosing a
  browser could leave a fully set-up browser passed through to macOS until the
  menu was next opened.
- A play/pause press while Beamhook's picture of the hooked browser is stale
  (say the browser started after it was hooked) now triggers a rescan, so tab
  control recovers without reopening the menu.

## [1.1.9] — 2026-08-01

### Added

- **Play/pause now flashes the overlay too.** Pressing play or pause shows the
  hooked app under a play or pause glyph, so a press that goes somewhere
  invisible still confirms where it landed. The glyph reflects the state the app
  reports back, not the direction of the press; an app that reports none gets a
  neutral mark. On by default; turn it off in Settings → General.

### Changed

- The overlay's "⌘ + volume for system volume" hint draws the real speaker
  symbol instead of an emoji, matching the popover's hint and the menu bar.
- Adding your own app is marked experimental in Settings → Apps, since a
  hand-written definition can only be as good as the app's own AppleScript.

### Fixed

- The overlay's title now sits beside its glyph instead of a few points above
  it. Its label column stretched to the height of the glyph next to it and hung
  the text off the top, which showed up in every one-line overlay — the new
  play/pause one, and "Starting …" since 1.1.7.
- Running the app-target tests no longer asks for Accessibility. The tests run
  the app as their host process, and that host is built unsigned, so it could
  never hold the grant the real build has — every test run popped the system
  prompt, and an unsigned process claiming the same bundle id could leave the
  granted build's own entry stale. A test host now starts no input at all.

## [1.1.8] — 2026-07-31

### Added

- **Click an app's name in the popover to go to it.** Clicking a listed app
  brings it to the front; clicking one of a browser's media tabs brings you to
  that exact tab, not just to the browser. The tab is found by the page's own
  identity, so reordering or replacing tabs can never land you on the wrong one.

### Changed

- The Hook/Unhook buttons and the target menu now highlight under the pointer,
  and a clickable name shows a pointing-hand cursor. macOS gives a small
  bordered button inside a popover no hover feedback of its own, which left the
  rows looking inert.
- Apps that aren't installed are greyed out in the target menu instead of being
  offered as targets the media keys could never reach.

### Fixed

- The popover no longer changes shade partway through opening. Its backdrop
  followed the window's active state, and the window only became key after the
  show animation finished — so it animated in wearing the material's flat,
  transparent inactive form and brightened just as it landed.
- The Quit button no longer sticks out past the right edge every other control
  lines up on. The footer's ideal width exceeded the popover's fixed width, and
  because Quit can't truncate, the whole row drew outside the frame.

## [1.1.7] — 2026-07-31

### Added

- **Play/pause now launches the hooked app.** If it isn't running, pressing
  play starts it and begins playback once it's up, instead of doing nothing.
  On by default; turn it off in Settings → General if you'd rather the keys
  stay silent when the target is quit.

### Changed

- Settings moved out of the popover into their own window, opened from the
  gear icon in the popover's footer, with separate General and Apps tabs.
- Builds from source now install as **Beamhookdev.app** with their own bundle
  id, so a local build and the official one can be granted Accessibility
  separately and coexist. Previously they shared an identity, and whichever was
  granted last silently took the permission from the other.

## [1.1.6] — 2026-07-28

### Fixed

- Spotify's play/pause button no longer flickers back to its old state while
  Spotify catches up after a click. Playback checks that began before the click
  can no longer overwrite the immediate button response either.

## [1.1.5] — 2026-07-28

### Added

- When macOS is blocking Beamhook from controlling an app, the menu now says so
  and offers a button to the right Settings pane, instead of quietly showing
  "system volume only" as though the app had no volume control. Denying that
  permission only costs the volume slider — the media keys keep working.

### Removed

- TIDAL, which was added in 1.1.4 but does not actually respond. Its menu is
  readable, but pressing its playback items has no effect, and a target that
  ignores the keys is worse than one that isn't offered.

## [1.1.4] — 2026-07-28

### Added

- Five new targets that have no AppleScript at all: IINA, Amazon Music, TIDAL,
  Plexamp, and Deezer. Beamhook drives them by pressing their own menu items in
  the background — the app never comes forward and nothing is typed into it. Only
  IINA has been tested so far; if one of the others does nothing when you press
  play, please open an issue. These targets have no volume slider, because a menu
  can only step the volume rather than set it.
- The menu bar icon now shows what you have hooked, with a badge for Safari,
  Chrome, YouTube, Spotify, and Apple Music. Anything else keeps the plain hook.
- A help page at [beamhook.app/help](https://beamhook.app/help) walks through
  enabling "Allow JavaScript from Apple Events" in Safari and Chrome, with
  pictures. The browser notice in the menu links straight to it.

## [1.1.3] — 2026-07-27

### Changed

- Browser media controls respond noticeably faster. Beamhook now checks the tab
  it last saw a source in before falling back to searching every open tab, so
  play/pause and the volume sliders act straight away instead of after a scan.
- Media keys aimed at a hooked browser take the same fast path, so pressing
  pause reaches the tab without waiting on a full scan first.

### Fixed

- Pressing play/pause twice in quick succession no longer sends two commands.
  The button now ignores further presses until the one in flight finishes, so a
  double-press can't toggle a source back to where it started.

## [1.1.2] — 2026-07-27

### Fixed

- Video calls in Safari and Chrome — Google Meet, Teams, Discord and the like —
  no longer offer a play/pause button. Pressing it only froze your own view of
  the call. Their volume slider stays, so you can still turn a meeting down.
- A call tab can no longer quietly claim the media keys. Because a meeting
  counts as "playing" for its whole duration, it could be picked as the hooked
  browser source ahead of the music you actually meant to control.

## [1.1.1] — 2026-07-25

### Fixed

- Browser controls now keep targeting the same media source when tabs or
  windows are reordered, and safely stop if that source navigates away.
- Invalid non-finite volume values from an app's AppleScript no longer crash
  Beamhook.
- Media-key routing state is synchronized between the menu and event-tap
  threads.

### Changed

- The chosen browser media source is now remembered for as long as that page
  stays open, instead of being saved by tab position. Reloading the page,
  navigating away, or quitting Beamhook clears the choice, and the menu falls
  back to whatever is playing — a stale position could previously control an
  unrelated tab.

### Security

- Official updates now require a signed appcast and verify the archive before
  extraction. Sparkle is pinned to 2.9.4 for reproducible release builds.
- Adding custom AppleScript now clearly warns that scripts run with the user's
  permissions and asks for confirmation before hooking the app.

## [1.1.0] — 2026-07-25

### Added

- **Automatic updates.** The official build now checks for updates in the
  background on launch and installs them via Sparkle. Builds made from source
  do not auto-update.
- **Per-tab volume sliders** for browser sources that are actively playing,
  when "Allow JavaScript from Apple Events" is enabled in the browser.

### Changed

- Volume sliders now appear for any scriptable app that is currently playing
  audio, whether or not it is the hooked target.

## [1.0.0] — 2026-07-23

First tagged release.

### What Beamhook does

Hooks your Mac's hardware media keys (play/pause, next, previous — and
optionally the volume keys) to **one app you choose**, so macOS can't redirect
them to Apple Music, a YouTube tab, or whichever player it last remembers.
Native apps are controlled via AppleScript; browser targets control the active
YouTube tab.

### Highlights

- Built-in targets: Spotify, Apple Music, Apple TV, Safari, Chrome, Brave,
  Arc, Vivaldi, VLC, VOX, QuickTime Player, and Downcast — plus custom apps
  with your own AppleScript commands.
- Per-app volume sliders for scriptable apps that are currently playing audio.
- Optional routing of the hardware volume keys to the hooked app; hold ⌘ with
  a volume key to adjust the Mac's system volume instead.
- **New:** an explicit "Nothing" target — unhook the media keys entirely and
  hand them back to macOS, and the choice survives relaunch.
- **New:** the on-screen HUD hints at ⌘+volume when the volume keys are
  hooked, and uses a contrasting light/dark appearance so it stays legible on
  any desktop (including macOS 26 glass).
- Menu-bar popover shows what's actually playing, pins the hooked app to the
  top of the list, and offers one-click Hook/Unhook per app.

Requires macOS 14.0 or later. The active-audio source list requires macOS 14.2.

[1.1.1]: https://github.com/ppixu/beamhook/releases/tag/v1.1.1
[1.1.0]: https://github.com/ppixu/beamhook/releases/tag/v1.1.0
[1.0.0]: https://github.com/ppixu/beamhook/releases/tag/v1.0.0
