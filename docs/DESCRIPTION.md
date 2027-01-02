# Driftcast: what it does, exactly

[![Download the latest version of Driftcast](https://img.shields.io/github/v/release/leechsoftware/driftcast?style=for-the-badge&label=Download&color=F0468F&logo=apple&logoColor=white)](https://github.com/leechsoftware/driftcast/releases/latest)

Disk image for macOS 13 or later, Apple silicon and Intel. [All releases](https://github.com/leechsoftware/driftcast/releases)

**Free · Open source (GPL-3.0)**

Driftcast is a macOS app from Leech Software that plays the video files on
your Mac on an Apple TV, a Chromecast or an AirPlay 2 TV, and on the Mac itself. It converts
only what the device can't play, while the video is playing, so your files play on any of these
devices without waiting and without quality loss where none is needed.

This document describes version 1.1.9 (build 27), released on 1 January 2027; what changed in it is
marked "since 1 January 2027". 1.1.8 was released on 12 December 2026 and
published again the same evening, under the same number, with what is marked "since 1.1.8
build 26"; what changed in it is marked "(new in 1.1.8)" or "since 1.1.8". 1.1.7 was released on 7 December 2026 and
published again the next day, under the same number, with what is marked "since 1.1.7 build
24" below. It is written from the source code, so every statement below corresponds to something the code
does. Where a feature has not been tried on real hardware, it says so. What changed in
version 1.1.1 is marked "(new in 1.1.1)", what changed in 1.1.2 "(new in 1.1.2)" or "since
1.1.2", what changed in 1.1.3 "(new in 1.1.3)" or "since 1.1.3", and so on through 1.1.8.

---

## Features

### Devices
- Plays to **Apple TV** and **AirPlay 2 TVs** (Samsung, LG, Sony, Roku, Vizio, Hisense and
  others) through the system AirPlay picker.
- Plays to **Chromecast** devices of every generation: Chromecast 1st to 3rd generation,
  Chromecast HD, Chromecast Ultra, Chromecast with Google TV, Google TV Streamer, Nest Hub
  and Nest Hub Max, and TVs, soundbars and receivers with Chromecast built in.
- Plays to **Google speakers and speaker groups** (Chromecast Audio, Google Home, Nest Audio,
  Nest Mini, JBL Link, Bose, Sony and other Cast speakers): the sound track only, listed
  separately as "Speakers (audio only)".
- **The video window's title** (new in 1.1.8; the user's request, 2026-12-12) is the video's
  name as the list shows it, an episode's name once it has been looked up, and the picture's
  quality from the file, its size and HDR (`MediaItem.windowTitle`, `MediaInfo.Video.qualityName`):
  "The Sopranos S4 E7 · Denial, Anger, Acceptance · 1080p", "Heat (1995) · 4K HDR10". It was the
  name alone. An episode's name that only says its number ("Episode 7") is left out, a name
  the person typed stays as typed with the quality after it, and while casting the window
  still says "Video". The episode's name comes from the details the playlist row looked up
  (or the lookup a video played the moment it was added started); films need none.
- Plays on **this Mac** in its own resizable video window. Since 1.1.3 the window has
  Driftcast's own controls in place of the standard macOS ones: a bar that shows while the
  pointer moves over the picture, with the timeline, Mute, Previous, back and forward 10
  seconds, Play/Pause, Next and full screen; a double-click on the picture is full screen
  too. The macOS controls grayed out Rewind and Fast Forward for a video Driftcast is
  converting as it plays (there is no way to make them skip), had no Next or Previous, and
  their timeline moved the player without Driftcast knowing, so the next skip could start
  the video over. What went with them: the speed menu, picture-in-picture, chapters and
  the share button in that window. The AirPlay button went with them too, leaving the
  window with no way to send the video to a TV (the user's report, 2026-11-22): a **cast
  button** (`CastButton`) is now at the right end of the bar under the picture (the
  captions bar, or the casting bar while a TV plays) and beside full screen in the controls
  over the picture, for full screen, where there is no bar. It opens the toolbar picker's choices (This
  Mac, each Chromecast, AirPlay, Disconnect; `OutputMenuItems`) and is tinted while the
  video is on a TV.
- **The video window stays in front of the main window** (new in 1.1.3). macOS brings forward
  only the window that was clicked, so a click on the main window used to cover the video,
  and a click on the main window with Driftcast behind another app brought the list back and
  left the video behind. Whenever the main window comes forward the video window is now put
  just above it, after every click there too; the keyboard stays with the list. When the
  main window is dragged the video window moves the same distance, so the two stay
  together (a resize moves nothing). A video window in the Dock, in full screen or on
  another desktop is left where it is. It is still an ordinary window: it doesn't float
  over other apps, and can be dragged anywhere by its own title bar. Since 4 December 2026 a
  place it was dragged to is given up once the window is mostly off the screens (more than
  half, as on a display since unplugged), and it opens in its first place again; and the
  half-size window opened while casting goes there too, at its own size.
- **Where the video window first opens** (since 1.1.8 build 26; the user's own arrangement,
  sent as a screenshot and asked for as the first one, 2026-12-12): over the main window's
  lower left, sticking out 101 points past its left edge, its foot 69 points up from the main
  window's, just above the playback bar's timeline (`VideoWindowGeometry.place(over:)`). It
  covers the start of the list and the foot of the sidebar and leaves the details panel, the
  playback bar and the toolbar in view. The first time it is 602 points wide with a 16:9
  picture (it was 960 by 540), then takes the video's shape. From 2026-11-20 until then it
  opened beside the main window (right, left, below or above, made smaller to fit), after one
  opened over the middle of it had hidden the list. Once the person drags it somewhere it
  opens there instead, as before.
- Finds Chromecasts automatically by Bonjour, tells screens from speakers by the device's own
  capability flags, and reconnects after a Wi-Fi dropout (three attempts over about twelve
  seconds), resuming where it was. When five seconds of searching find none, the list says
  "None found on this network" rather than searching on; a Chromecast that turns on later
  still appears as soon as it answers. A search that fails (as when macOS restarts its
  Bonjour service) starts again by itself after 2 seconds, then 4, doubling up to 60 (since
  4 December 2026; it stayed failed until Driftcast was reopened).
- **Remembers the Chromecast** (since 4 December 2026): the Chromecast picked last is chosen
  again when the search finds it after launch, but only before anything has played or
  another output was picked, so a TV turned on later doesn't take over. Choosing it doesn't
  wake the TV; the connection is made when something plays. Picking This Mac or AirPlay, or
  Disconnect, forgets it (`PlaybackController.restoreRememberedOutput`, `Prefs.lastCastDevice`).
- Shows the video's poster frame on the Chromecast while it loads and when paused.
- Warns when an AirPlay TV has connected but cannot fetch the video from the Mac (firewall,
  VPN or different networks), with a button to the Network settings.

### Files and formats
- Opens anything FFmpeg reads: MKV, MP4, M4V, MOV, AVI, WMV, FLV, WebM, TS, M2TS,
  MTS, MPG, MPEG, VOB, OGV, OGM, 3GP, DivX, ASF, RM, RMVB, F4V, MXF, DV and more, plus audio
  files (MP3, M4A, FLAC, WAV, AAC, OGG, Opus).
- **Direct play:** a file the device can read as it is (MP4/M4V/MOV for Apple devices,
  MP4/M4V/WebM for Chromecast, with codecs the device decodes) is served untouched over HTTP
  with byte ranges, so the device's own seeking is instant.
- **Repackaging without re-encoding:** when only the container is the problem (an MKV with
  H.264 or HEVC video, for example) the streams are copied into fragmented MP4 HLS segments.
  No quality is lost and almost no processor time is used.
- **Converting only what is needed:** video the device can't decode becomes H.264 using the
  Mac's hardware encoder (VideoToolbox), or x264 in software; audio the device can't decode
  becomes AAC, Opus, Dolby Digital Plus or FLAC. Each stream is decided separately: a file with
  playable video and unplayable audio converts the audio alone.
- **Video passed through** when the device supports it: H.264, HEVC (H.265) including 10-bit,
  HDR10, HLG and Dolby Vision, VP8, VP9 and AV1, up to 4K.
- **Video converted** when it isn't: MPEG-1, MPEG-2, MPEG-4 Part 2 (DivX, Xvid), VC-1, WMV,
  ProRes, 10-bit H.264, unusual pixel formats, and anything taller or faster than the device
  manages.
- **GPU first:** with "Convert on the GPU" on (the default), decoding, scaling and H.264
  encoding all run in VideoToolbox wherever the source allows, so the frames never come back to
  the CPU (about a thirtieth of the CPU time on a 4K film). Deinterlacing, drawn-in subtitles
  and rotated video need the CPU for that one step. If ffmpeg won't start that way, the stream
  steps down by itself: hardware encoding only, then x264.
- **Keeps the Mac cool and the disk free:** ffmpeg runs about five minutes ahead of the player
  and is then frozen until the player catches up; the temporary converted pieces that have
  been played are cleared from the system temp folder, so even a long film never needs room
  for a full copy. The video file itself is never touched. When the device fails to play the
  video, or a Chromecast is stopped from elsewhere, the conversion is stopped and its pieces
  deleted at once (since 4 December 2026; ffmpeg went on to five minutes ahead, and that much
  disk stayed taken until the next video).
- **Deinterlacing** (bwdif) for interlaced DVD, broadcast and camcorder video; frame rates above
  60 are capped at 60; audio above 48 kHz is resampled for AAC; phone video keeps its rotation.
- **Transport streams** (.ts, .m2ts) and recordings whose clock doesn't start at zero play and
  seek correctly.
- **HDR to SDR tone mapping** on the GPU (VideoToolbox `scale_vt`, PQ or HLG to BT.709), or
  in software (zscale and tonemap) with hardware conversion off, for
  devices without HDR.
- **Audio passed through:** AAC, MP3, FLAC, ALAC, Dolby Digital (AC-3) and Dolby Digital Plus
  (E-AC-3, including Atmos) to Apple devices; AAC, MP3, Opus and FLAC to Chromecast, plus Dolby
  Digital and Digital Plus when "Pass through Dolby surround" is on.
- **Audio converted:** DTS, DTS-HD, DTS:X, Dolby TrueHD, Vorbis, PCM, WMA and anything else
  becomes Dolby Digital Plus 5.1 (default for Apple devices), lossless FLAC up to 7.1, or
  stereo AAC or Opus, as chosen in Settings.
- Several audio tracks: choose any track in the file; the preferred language is picked
  automatically.
- **Volume booster** (dynamic range normalizer plus a limiter), **downmix to stereo**, and an
  **audio delay** adjustable from −2 s to +2 s in 0.05 s steps, each applied in the conversion.
  Since 4 December 2026 the three are kept for each screen (this Mac, AirPlay, or each
  Chromecast; `screenKey`) and taken up when a video next loads on that screen, so a delay
  set for Bluetooth speakers isn't set again at every launch; before, they went back to off
  at each launch (`PlaybackController.keepOptions`/`takeUpOptions`, `Prefs.audioAdjustments`).
- Honors each device's published limits: the original Chromecasts get at most 1080p at 30
  frames per second (720p above that) and H.264 level 4.1; Nest Hubs get 720p; Chromecast HD
  gets 1080p with HEVC and HDR; Ultra, Google TV and TVs with Cast built in get 4K, HEVC, VP9
  and HDR; only the Google TV Streamer gets AV1.
- Maximum resolution (4K, 1080p, 720p) and conversion quality (6, 12, 20 or 30 Mbps, doubled
  for 4K) are adjustable.
- **Convert This Video** (in a video's right-click menu and the Playback menu) converts one
  video whatever the device says it can play, for a black picture or stutter the device
  doesn't report; it is remembered for that video. A video sent untouched that the device
  won't start because it can't play the video itself (it refuses the load for its format or
  codec, or reports a decoding error within 30 seconds) is started again converted by itself,
  once, paused if it was to come up paused. Once the converted copy plays, the video is
  converted on that screen (this Mac, AirPlay, which macOS doesn't tell apart by device, or
  that Chromecast) from then on; when it fails as well, nothing is kept. A stop from another
  device or by voice, a lost connection and a stream the device couldn't reach are not
  retried (since 3 December 2026; build 20 retried every early failure and kept the
  conversion at once). Turning Convert This Video off forgets that too, and switching it
  reloads the playing video only when that changes what is sent. Both replaced
  the Settings switch "Always convert video" (until 2 December 2026), which converted every
  video.

### Film and show details
- **Marks and a Play button** (new in 1.1.8; the user's request, 2026-12-12, with Netflix's
  details screen as the pattern, "or close"). Under the title in the details panel, a row of
  marks for what the video is and what its file holds (`FeatureBadgeRow`,
  `MediaInfo.featureBadges`), each with a tooltip that says more:
  - the age rating in a gray box (until then it stood in the line under the title, "1h 0m ·
    TV-MA · AMC");
  - 8K, 4K, HD or SD in an outlined box, by the picture's size as `resolutionName` measures it
    ("4K Ultra HD, 3840 × 2160");
  - HDR10 or HLG in a box, and Dolby Vision as a bold "Dolby" over a small "Vision" (the
    tooltip gives its profile);
  - the best sound among the file's tracks as a bold word over a small one: Dolby Atmos
    (TrueHD or E-AC-3 with Atmos) and DTS:X after a head among sound waves
    (`person.spatialaudio.fill` on macOS 26, `person.wave.2.fill` before), then Dolby TrueHD,
    DTS-HD Master Audio, Dolby Digital Plus, DTS-HD, Dolby Digital and DTS. AAC, MP3, FLAC,
    PCM and the like get no mark;
  - 5.1, 6.1 or 7.1 in a box, for the most channels any track has;
  - a slanted "AD" with sound waves when a track is flagged for the visually impaired or named
    "Audio Description", "Descriptive" or "Described Video" (`MediaInfo.Audio.isDescription`);
  - a captions bubble when the video has subtitles to choose from, in the file or beside it
    (not with "I don't care about subtitles" on), with a small green checkmark at its lower
    right when the video's OpenSubtitles file was installed by itself (since 1.1.8 build 26;
    the same record as the "Installed automatically" pill, `FeatureBadge.checked`).

  The marks say what the file holds, not what a device is sent: a 4K HDR10 film converted
  for an older TV is still marked 4K and HDR10. They go on to a second line when the panel is
  too narrow. No Dolby or Netflix logos are used, only words and SF Symbols. Above the marks
  is a full-width rounded Play button (`PlayPillButton`): white with black words in Dark Mode,
  as on the user's screenshot, and black with white words in Light Mode, where white would
  vanish (the user left the color to Claude). It says Play, or Resume for a video started
  before (which goes on where it was left; the tooltip says where), and Pause or Resume for
  the video playing. It plays the video in the playlist on screen when it is there, else in
  the first playlist that has it, and is grayed out for a file that can't be read. Until then
  the panel had no Play, at the user's earlier word. Seen in pictures drawn off screen in both
  appearances; not yet looked at by Claude in the running app.

  The order (since 1.1.8 build 26, the user's placing over the same evening): for a film, the
  title, the year, length and network, the genres, then Play, the marks, and the review scores
  as a row of their own (`RatingBadges`; until then they sat beside the year and genres, or
  centered under them when they didn't fit, and in build 25 the marks came above Play). For
  an episode, Play and the marks come right under the episode's name, above the show's small
  poster and the facts beside it, with the review scores after those (`playAboveFacts`);
  until its details come in, an episode is laid out as a film.
- A **details panel** beside the playlist (toolbar button, ⌥⌘I, or View > Show Details, which reads Hide Details while it is open) shows
  the selected or playing video's poster, title, year, running time, age rating, network,
  genres, ratings, director, writers, cast and plot; for an episode, the show's details plus
  the season and episode number, the episode's name (since 1.1.2 on its own line under
  them, not after a colon), air date, still and synopsis. Since 1.1.3 an episode's still
  sits at the top, above the show's poster, and the panel is open every time Driftcast
  starts (it can be closed for the session). Since 4 December 2026 it shows only a video in
  the playlist on screen: switching playlists or clearing the selection sends it back to the
  playing video, and Add Subtitle File…, Find Subtitles Online… and ⌘I follow it (they went on
  with a video selected in the other list). It also reads the disk (the file's size and date,
  the subtitle files beside it) away from the main thread, so a network disk that has gone to
  sleep can't freeze the window. The ratings sit at the right edge beside the
  year and genre lines (`TitleFactsRow`; the user's request, 2026-11-22: they had a row of
  their own under the captions line); the genres keep to one line, a list too long for the room being cut
  short with "…" (the whole list is in its tooltip), so the ratings stay beside the text
  unless the first line itself doesn't fit next to them (a film's IMDb, Rotten Tomatoes and
  Metacritic), when they go under the text, centered, with an empty line between. The year, which leads the first line, is in black and the rest of the
  line gray (the user's request, 2026-11-22; all of it was gray). The toolbar's picker of where to play has "Play on" before
  the device's name ("Play on This Mac"), which alone didn't say what the menu chooses (the
  user's request, 2026-11-22). In the list, an episode's own name is in the gray line
  under its name, between the time left and the year. (In 1.1.4 it was at the end of the
  name line, "The Sopranos S4 E8 · Mergers & Acquisitions"; the user asked for the earlier
  style back, and since 1.1.5 it is in the lower line again. Since 1.1.8 it is bold and two
  points larger than the rest of that line, the user's request, 2026-12-12.) In the list, a video whose file is gone shows its warning
  triangle in red where its picture was (same day; it was gray, as it still is for a file
  that is there but can't be read). An episode's air date is the line under the genres, "Aired 2002-11-03" (the
  user's placing, 2026-11-22; it was a row of its own under the cast). A video with no poster (a film nothing was found for, or a plain video such as a screen
  recording) shows a picture taken from the file itself, the same one its row in the list
  shows. Since 1.1.7 that picture is at the top of the panel, where a poster goes, with the
  title and the captions line under it (the user's request, 2026-12-05; from 2026-11-22 it
  was under the captions line), and while it shows the panel is 420 points wide instead of
  330, going back to 330 for a video with a poster; a window too narrow for the wider panel
  widens to make room, and gives that room back when the panel narrows again (the user's
  request, 2026-12-07), going back where it was if it had been moved to stay on the screen.
  Only what the window itself took is given back: a window resized by hand in between keeps
  its size, and one that was wide enough already doesn't change. The picture is never a black frame (1.1.7): the frame a
  tenth of the way in is tried first, as before, and if it is black (a recording that fades
  in, or a quick grab that landed on a black keyframe) the exact frame there and then the
  frames 30% and 50% in are tried; a video black all the way gets no picture, in the panel
  or in the list, and that answer is kept so the file isn't searched again. Before 1.1.7 the
  caption buttons under the title were a row that couldn't narrow, so with long button
  titles the panel's contents were wider than the panel and spilled past both of its edges;
  the buttons now go on separate lines when one line doesn't fit. For an episode whose own picture is at the
  top, the show's poster is no longer under it at full width (the pair "looked a little
  weird"): it is small (64 points wide) under the episode's name, beside the year and
  genres, which start one line down from the poster's top, with an empty line between the
  episode's name and that row; the picture's place is kept in gray while it loads, and if it doesn't come the
  poster takes the top again. The main window opens 980 by 746
  points the first time (670 high in 1.1.2, 620 before), so that the panel shows an
  episode's still, the show's poster and the title lines under it without scrolling; after
  that macOS remembers the size. Since 1.1.8 build 26 a window kept from before that is
  shorter than 680 points, too short to show a film's Play button under its poster clear of
  the panel's scroll arrow, grows to 680 once, keeping its top edge, as far as the screen
  allows (the user's request, 2026-12-12; theirs was 649 high). Made shorter by hand after
  that, it stays so. With the panel shown the window can't be narrower than 960
  points (820 without it; 1050 while the panel is at its wider size for a video's own
  picture, since 1.1.7), and a narrower one is widened when the panel is shown, at launch
  included (since 4 December 2026; at 820 a video's name had about 50 points). The
  panel's own header has a button that folds it away (⌥⌘I brings it back; ⌘I, which
  opened the panel until 1.1.3, now opens the Details window described below). It is a
  fixed-width column inside the window, so opening it never makes the window bigger; the
  playlist gives up the room and the panel scrolls, with a floating arrow at its foot that
  scrolls smoothly to the end (and, from there, back to the top). The panel always has a real
  scrollbar to drag, for a mouse with no wheel.
- Under the title, a tinted **captions line**: "Closed Captions: English, Spanish", or — when
  the video has nothing in your subtitle language (a forced track in it counts) — a captions
  symbol behind a red circle-and-slash with just "No English captions" (since 1.1.5 build 15
  the symbol is a "CC" mark, as in the video window's bar). "Show" (or clicking the line) scrolls to
  the captions section, which lists what the video does have and the Find button. When
  OpenSubtitles has an exact match for the file (a subtitle made from this very file), a green
  **Add now** button ("Add match now!" for a few hours, too wide for the panel, then "Add now!"
  until 2026-12-01) stands where "Show" was and adds it in one click, with no bubble
  ("Adding…" while it downloads; if the download fails, a small popover says why). Since
  2026-12-01 a same-release match has the button too, its pill reading "MATCH Found online"
  (the user's wording; "Same release found" before). A close match keeps "Show", and its
  bubble says how near it is.
  **Installed automatically** (since 1.1.6; the user's request, 2026-12-01): with
  "Automatically install subtitles" on, as it is unless turned off, an exact or same-release
  match (the green ones, made for this file or its release, so they should be in sync) isn't
  offered at all. It is downloaded and added by itself as soon as the lookup finds it
  (`OnlineSubtitleLookup.installIfWanted`), once a run per video, but since 4 December 2026
  only for the video playing or starting to play: a video only selected in the list shows
  its match with Add now, which uses none of the day's downloads until clicked, and gets it
  by itself when it is played (arrowing down a folder had spent the day's downloads before
  the film that was then played). Nothing is installed by itself once the day's downloads
  are known to be used up. The pill reads
  "Installing automatically…" while it downloads, then "Installed automatically" under
  "Closed Captions: English". A close match is still offered as before. Once subtitles from
  OpenSubtitles are on the video, by themselves or by "Add now", Add Them or a menu, the
  button at the end of the line is **Remove**, which takes them off; after that, nothing is
  installed by itself for that video again, and the next match found is offered instead.
  A failed download (no downloads left today, no network, a firewall such as LuLu) leaves the
  offer for a click, and is tried again by itself, 20 seconds or more later, when the video
  is opened in the player or shown again while it plays (only once a run until 2026-12-02). The "found, add
  them?" bubble doesn't open by itself for such a match while the setting is on. Subtitles installed by themselves come on, as ones added by hand
  do, whatever the "Turn on" rules say (during playback at once): they are in the Settings
  language, which is the one to choose. For a few hours they followed the rules instead, and on a
  MacBook left at the default rule they installed but the menus said "Off" (the user's
  report, 2026-12-01). Which ones came by themselves is kept
  in `online-subtitles.json`. The setting is a switch of its own in Settings > Subtitles,
  below the rules, with one line under it, and **Install Automatically** is a checkmark item
  in the Subtitles menu, the details panel's captions menu, and the video window's and
  playback bar's subtitle menus; turning it on installs what was already found. Since 4
  December 2026 the item is grayed out in all of these menus, as the Settings switch is,
  while "I don't care about subtitles" is on or the build has no OpenSubtitles access.
- The foot of the panel is the **closed captions section**, in the same tint so it stands out:
  the languages the video has, the crossed-out note when yours is missing, a menu of every
  track and subtitle file with a button that turns the chosen one on while the video plays
  (or starts a video that isn't playing with it). A choice made there applies only to the
  video it was made for (since 4 December 2026; Off picked for a video whose file turned out
  to be missing went on to the next video played). When the video has no captions at all, the
  section instead offers **Find Subtitles Online…** (prominent; one step — pick a result and
  it downloads and comes on) beside Add Subtitle File…; without a key, Find opens the steps
  to get one and the search follows once it is entered. Both are also in the track menu.
- **Films** come from Wikipedia (poster and lead paragraph) and Wikidata (director, writers,
  cast in billing order, genres, age rating, running time, release year, the IMDb link, and
  the IMDb, Rotten Tomatoes and Metacritic scores where Wikidata records them);
  **shows and episodes** from TVmaze (poster, rating, network, genres, synopses, episode names
  and stills). None of them needs an account.
- **Clean names everywhere:** a video is shown by what it is, not its release name:
  "The.Sopranos.S04E07.1080p.BluRay.x265-RARBG" reads "The Sopranos S4 E7" and
  "Heat.1995.1080p.BluRay.x264-GRP" reads "Heat (1995)", without the dots, quality, encoding,
  release group or extension. When space runs short only the name is shortened ("The Sopr…
  S4 E7"), so the episode number or year stays readable. Everyday files are tidied the same
  way where possible: square-bracketed tags at the end ("[dQw4w9WgXcQ]", "[1080p]") and
  hyphens used as spaces go; the dots of a time or date stay ("at 10.30.15", "2024.01.02");
  and a number counts as a film's year only in brackets, at the end of the name or before
  release tags, never inside a date or in the future ("Blade Runner 2049" keeps its number).
  The same name goes to the title card, the Chromecast and the Now Playing panel. New in 1.1.1:
  a release word that is also an everyday word ("Extended", "Proper", "Limited") ends the
  name only when nothing but tags follows it, so "Our Extended Family Christmas" keeps its
  name; of two years in a row the second is the film's ("Wonder Woman 1984 (2020)"); "Heat
  [1995]" keeps its year; a year followed only by the name of a cut is the film's ("Movie 2010
  Directors Cut" is Movie (2010)); "Star Wars Episode 4 A New Hope 1977" is a film, not
  episode 4 of a show; "Spider-Man-2" reads "Spider-Man 2"; and a title corrected by hand is
  the name shown everywhere.
- **A Details window** (new in 1.1.3): Details in a video's right-click menu, or File >
  Details (⌘I) for the selected video (else the playing one), opens a small window (380 by
  720 points, resizable, closed with Esc) with everything the details panel shows, held to
  that video instead of following the selection: poster, title, year, running time, rating,
  genres, review scores, people, plot, the episode, the file with its streams and how it
  would be sent, and its closed captions. There is one such window; Details on another video
  shows that one in it. Until 1.1.3 the command opened the details panel, and with the panel
  already open on that video it changed nothing. The File section (in the panel too) now
  also gives how much has been watched, the file's size and the date it was added to its
  folder.
- **A name of your own** (new in 1.1.3): three ways turn a video's title into a text box
  holding the name, selected to type over. Right-click the video and choose Rename. Or, as
  in the Finder, click the title of the video that is already selected and leave the pointer
  on it: the box opens about a second after the click, unless a second click (a double-click
  plays), a key or a move off the title comes first. A click on any other title only selects
  its row. Or press on any title and hold the mouse button for 0.6 seconds without moving
  it. Return keeps what
  was typed; so does clicking elsewhere; Esc leaves the name as it was. The name is shown as
  typed, with no episode number or year added, in the list, the playback bar, the video
  window's title (since 1.1.8 with the picture's quality after it, "Tony's therapy one ·
  1080p"), the TV's pause and seek panel (as its one line) and the watched list, and
  it heads the details panel when nothing was found online. A Chromecast keeps the name it
  was sent until the video is next started. The name is kept by the file's path, so it is the
  same in every playlist. Since 4 December 2026 Delete File forgets it, and a title corrected
  by hand, so that a file put at the same path later isn't shown by the deleted one's name;
  taking a row out of a playlist keeps them. It says only what to call the video: the file is not renamed, and
  details, posters and subtitles are still looked up by the title read from the file name or
  corrected by hand. Nothing typed, or the name the video has anyway, gives it back the name
  made from its file. A press with Shift, Command, Option or Control held, a double-click,
  and a press that moves more than 4 points (a drag) never open the text box.
- Titles are read from file names: "Heat.1995.1080p.BluRay.x264" is Heat (1995);
  "Sopranos.S1.E11", "Show.S02E05", "Series 3x07" and "Episode 4" are episodes. Since 4
  December 2026 also two episodes in one file ("S02E12E13", "S02E12-E13", "S02E12-13"),
  shown as "S2 E12–13" and "Season 2, Episodes 12–13" (the lookup asks for the first; they
  were taken for a film), and a fan release's number in square brackets after the title
  ("Show [01]" reads "Show E1", looked up as season 1; a four-digit "[2019]" stays a year).
  A file named only by its episode number ("S01E01 - Pilot.mkv", "1x01", "E05") takes its
  show's name from its folder, or from the folder above when that one is a season's
  ("Season 1", "Series 2", "S01", "Specials"), which also gives the season to a name that has
  none; Downloads, Desktop, Documents, Movies, Videos and other folders for videos of every
  kind, home folders and the top of a disk don't count as a show's name. Read alone, such a
  name was a film called "S01E01 - Pilot". Since 1.1.7 build 24: a name that starts with a
  bare number of one to three digits, in a folder that says the season ("Breaking Bad/Season
  1/01 - Pilot.mkv", "Breaking.Bad.S03.1080p/07 One Minute.mkv"), is that episode of the
  folder's show (not a date, "01-02-2024", and not without a season's folder); an episode
  number may have four digits ("One Piece - 1071", "E1071", "[1071]") unless they could be a
  year (1920 to 2099); and three or more single letters with dots between them keep their
  dots ("Agents.of.S.H.I.E.L.D.S01E01" is "Agents of S.H.I.E.L.D", "M.A.S.H", "S.W.A.T";
  two letters, as in "L.A.Confidential", are read as before). A result must
  match the title (and the year, when both are known) or it is not shown. Since 4 December
  2026 a title with no episode number takes a TVmaze show only of its exact name, so a film
  is no longer given a show that merely shares part of its name ("Christmas 2019" took
  whichever "Christmas …" show began within a year). Until 1.1.5 build 15
  "Not this title? Search again…" (or "Search by Title…") let you correct the title and
  year; it was taken out, with its search, at the user's word (a correction made before
  still counts). When nothing is found, the panel says nothing about it (it said "No
  details were found for this title.").
- Under the details, a blue underlined **More details…** link, and nothing else: for an
  episode, the episode's own Wikipedia article or else its TVmaze page; for a film or show,
  its Wikipedia article or else the page the details came from. Only an exact article
  counts: a film's or show's is the one Wikidata ties to the same IMDb number (TVmaze gives
  a show's), never one found by name alone ("The Office" is the article about every
  version); an episode's must have the episode's name and be described as that episode of
  that season of that show ("7th episode of the 4th season of The Sopranos"). Articles
  found are kept on disk.
- The description of a show and of an episode is the opening paragraph of that exact
  Wikipedia article, when there is one, in place of TVmaze's words, which stay
  when there is none (since 1.1.5 build 15). A film's already comes from Wikipedia.
- The directors' names are blue underlined links to their Wikipedia articles, as Wikidata
  links each director (asked for in the same request as their names); a name with no
  article stays plain. Details from TVmaze name no articles. Its tooltip names
  the site and where the details came from. Until 1.1.5 build 15 the line read "Details
  from TVmaze" (or Wikipedia and Wikidata) with a gray "Open page" ("IMDb page") and
  Refresh.
- The film's or show's name at the top of the panel is 20 points, semibold (17 until 1.1.5
  build 15), on one line: a long name is drawn smaller until it fits, down to half size.
- Rows look up their details as soon as they appear. Since 4 December 2026 the selected
  video's and the playing one's requests go before the rows', and a show is searched for
  once, not once for each of its episodes, the answer kept an hour. A video played the moment it is added
  waits up to six seconds for that lookup, so the title card and the Chromecast's screen get
  the real poster rather than a frame; the lookup carries on in the background either way.
  Since 4 December 2026 a video no longer waits for its poster (the film's, or a frame of the
  video) as it starts: only the title card and a Chromecast wait for it, and a frame grab
  gives up after 15 seconds, so a disk that stopped answering can't hold up every start.
- Playlist rows show a film's year ("1995") or, for an episode, its name and the year it was
  first shown ("Pine Barrens · 2001"; the number is already in the title line). Until 1.1.2
  a row also showed the first review score ("IMDb 8.3", "TVmaze 8.8"); scores are now in the
  details panel only. The Chromecast shows the poster, with
  the film's year and director or the episode's show, number and name, on its loading and
  pause screens.
- **A title card when a video starts** (switchable): three seconds (five before 1.1.3) of the
  poster beside the title, year, running time, age rating, genres, director, cast and
  ratings, fading in and out. On this Mac and AirPlay it is a short clip stitched in front
  of the film inside the stream, encoded like the film (same codec, bit depth, frame rate and
  sound channels) because an Apple TV stops where the two differ; a Chromecast instead stays on its own poster-and-title
  screen for the same three seconds before playing. HDR films that are passed through get
  no card, so the TV does not switch picture modes twice.
- Only the title and year are sent, never the file; results and artwork are cached, the
  services are asked no faster than they allow, and "Look up posters and details online" in
  Settings turns the whole feature off. Names that cameras, phones and the screen recorder
  give their files ("IMG_2019.MOV", "Screen Recording …") are never sent; since 4 December
  2026 neither are iPhone screen recordings (RPReplay), WhatsApp videos, Samsung camera names
  ("20240102_103015"), Zoom recordings or Telegram videos, nor a name with no letters in it
  unless it has a year or an episode number or is a single number of up to four digits
  ("1917"), nor a name that is only an episode number in a folder that doesn't name its show.
  Since the same day, details found are asked for again after 30 days (after 3 for an
  episode found with no name or air date), a TVmaze match made while Wikipedia couldn't be
  asked is asked again an hour later instead of being kept for good, and an error answer
  from Wikipedia, Wikidata or TVmaze counts as a failure to retry, not as "not found". The
  requests say "Driftcast/<version> (https://github.com/leechsoftware/driftcast)" as their
  User-Agent, as Wikimedia's policy asks.

### Subtitles
- Subtitle tracks inside the file in every text format FFmpeg knows (SRT, ASS/SSA, WebVTT,
  MOV text, MicroDVD, SubViewer, SAMI, and more) are sent to the device as text, not drawn
  into the picture.
- Subtitle files next to the video are found automatically when their name is the video's
  name, or goes on from it with a language, a flag or the video's own extension (`Movie.srt`,
  `Movie.en.srt`, `Movie.en.forced.srt`, `Movie.mkv.srt`); "Alien" does not take
  "Aliens.en.srt". The language and "forced" are read from the end of the name; since 4
  December 2026 "forced" counts only among the flag parts after the video's name, so the
  subtitles of "Forced Vengeance (1982)" aren't all taken for forced ones. Since 1.1.3
  a `Subs` or `Subtitles` folder beside the video is searched too: a folder there named
  after the video, files there named after it, and everything in it when the video is the
  only one in its folder. Legacy Windows-1252 files are read correctly.
- **Any text encoding:** subtitle files are read as UTF-8, UTF-16 or UTF-32 (with or without a
  byte-order mark), or in the legacy code page their language used (Cyrillic, Central European,
  Greek, Turkish, Hebrew, Arabic, Vietnamese, Thai, Japanese, Chinese, Korean, Western).
  Since 4 December 2026 a file with a byte-order mark but one bad byte (or a last byte cut
  off) is read anyway, the way a file without a mark is, where it was refused; and a file
  that is nearly all UTF-8 (at least ten well-formed multi-byte sequences for each bad byte)
  is read as UTF-8 with the bad bytes replaced, instead of as Windows-1252, which turned "é"
  into "Ã©".
  Since 1 January 2027 a file that isn't Unicode is recognized by its text: it is tried in each
  language's usual code pages, and the reading with the most of that language's everyday words
  and the fewest letters foreign to it wins. The language in the file's name and the one in
  Settings only tip the balance; they used to decide alone, so a Croatian `Movie.srt` on an
  English Mac had "æ" and "è" for "ć" and "č", and Serbian in Latin letters came out Cyrillic.
  Chinese, Japanese, Korean and Thai, and files of only a few words, still go by the name and Settings.
- **Text encoding by hand:** "Text encoding" in Settings > Subtitles sets the encoding for every
  subtitle file that isn't Unicode, in place of Automatic. "Text Encoding" in the subtitle menus
  sets it for one subtitle of one video, is remembered for it, and reads the subtitle on the
  screen again at once. It works for text tracks inside a video too.
- **The language of a file whose name doesn't say it** ("Movie.srt") is read from its text since
  1 January 2027, so it is listed by its language, counts as captions in yours, and comes on by
  itself when Settings ask for captions. A language in the name still wins. Croatian, Bosnian and
  Serbian in Latin letters are too alike to tell apart: such a file counts as the one of them
  chosen in Settings, and otherwise keeps its name. When it isn't clear, the file stays as it was.
  The crossed-out captions mark no longer shows while a subtitle is on, whatever its language.
- Any subtitle file can be added by hand (SRT, ASS, VTT, SUP, IDX/SUB); it is remembered for
  that video.
- **Picture subtitles become text:** Blu-ray PGS and DVD VobSub subtitles inside an MKV, or as
  `.sup` and `.idx` files, are read with the Vision text recognizer (the vendored macSubtitleOCR
  code) the first time they are used and cached as SRT, so an HEVC film with PGS subtitles plays
  without converting the video. One the recognizer can't read is drawn into the picture during
  conversion instead, by itself. Until 2 December 2026 a Settings switch ("Convert picture
  subtitles (PGS, VobSub) to text") could turn the reading off; it was taken out as unneeded.
  A DVD index (`.idx`) that holds several languages is listed as one subtitle for each of
  them since 1.1.7 build 24 ("French · IDX · External"; "name · IDX · Track 2 · External"
  for one with no language); it was one subtitle, read in the language its `langidx:` line
  names or the first, and the others couldn't be had. Added by hand, the one in the
  Settings language comes on, else the first. A pick saved for the whole index earlier
  starts its first language. Remove Subtitle still lists the index as one file and takes
  all its languages away.
- Other picture subtitles (DVB, XSUB) are drawn into the picture.
- **Subtitles come on when the audio is in another language**, unless that is changed:
  Settings > Subtitles has a "Turn on closed captions" menu (Always, When the audio is in
  another language, the default, or Never; until 2 December 2026 two switches, "Always turn on
  closed captions" and "Turn them on when the audio is in another language"), in the caption
  language you choose (the language macOS runs in, until changed). Audio the file names no
  language for counts as yours, so an untagged English film starts without subtitles. A
  subtitle you pick for a video yourself (Off included) is remembered for it, so it starts
  that way the next time it plays (since 1.1.6 build 20; before, the rules chose again), and
  the details panel shows what it will start with. A subtitle file added to a video that
  isn't playing comes on when it next starts, over an earlier pick such as Off. Unless
  it is Never, a full track in that language is
  used, else a forced one (signs and foreign lines) in it. Until 1.1.6, "Search OpenSubtitles when the video
  has none in this language" made a video that lacked them wait a few seconds as it started
  while OpenSubtitles was asked and the best match downloaded; the switch, the search and the
  paragraph under the section were taken out at the user's word (2026-12-01), since the
  lookup with "Automatically install subtitles" finds them without the wait. The key is
  still defined (`Prefs.autoSearchSubtitles`) but nothing reads it.
- **While casting** the video window shrinks to half its size and shows the video under a gray
  veil with a big streaming mark and "Connected to <device>". Under that, new in 1.1.3, two
  short lines say what the file is and what is being done to it: "4K Dolby Vision · HEVC ·
  Dolby Digital+ 5.1" and then "Playing as is", "Repackaged, no quality loss", "Converting to
  1080p H.264", "Picture as is, sound converted to AAC Stereo" or "Sound only" (a speaker),
  with the subtitle that is on after it ("· English subtitles"). A converted picture is named
  the way a file's is, so a wide film sent as 1920x800 reads 1080p. Until the video has been
  read the line is "Streaming video…", as it was before. The picture is
  a silent copy that follows the device's position (the poster stands in until it has a
  picture), and the window keeps only play/pause and the timeline, which moves the position on
  the device. It goes back to its size when playback returns to this Mac. New in 1.1.3: the
  picture's foot shows where the video is and how long is left, in bold type sized by the
  window: the time in white in the lower left corner ("14:08") and what is left in yellow in
  the lower right ("22m, 14s left"; since 1.1.5 build 15; before it, both sat together at the left, with
  what is left in parentheses). What is left is counted to the end credits: the file's credits chapter when it has
  one, else the last 4% of the video (at least 30 seconds, at most a tenth), the point where a
  video also counts as finished. Past it the line gives what is left of the file: "1m, 40s
  to the end". An hour or more reads "1h, 23m, 18s left". Until the video's length is
  known only the time is shown.
- **Video window footer:** a thin bar under the picture has the CC mark and, just right of it,
  the same menu as the playback bar, reading "Off" or the language that is on (moved there
  from beside the cast button on 2 December 2026). Until that day "Closed Captions: English,
  Spanish" was written after it; now those words are the mark's tooltip, since beside "Off"
  they read as if English were on and beside "English" they said it twice. With
  nothing in your language it said
  "No closed captions" ("in this video" followed it until 1.1.3); since 1.1.5 build 15 a
  "CC" mark crossed out with a red circle and slash stands there instead, the words in its
  tooltip.
  From 1.1.2 the bar was shown only for a video that had captions; since 1.1.5 build 15 it
  shows whenever a video plays, so the cast button at its right end is always there ("No
  closed captions" for a video with none, whose menu has Find Subtitles Online…).
- **"I don't care about subtitles"** (Settings > Subtitles) empties that footer down to the
  cast button (until 1.1.5 build 15 it hid the bar) and hides the Closed Captions section of
  the details panel; the menus still work. Since 1.1.2 it is the first
  setting on the page and does more: captions never come on by themselves and nothing is
  looked up or installed by itself, whatever the rules below it say, and the rest of the page is
  grayed out until it is turned off. The rules keep their values and count again then.
- **Subtitle size** is one setting from 60% to 200%, remembered between launches: a slider in
  the menu bar's Subtitles menu (with Larger ⌥⌘= and Smaller ⌥⌘− above it), a Subtitle Size
  submenu with the same steps and presets in the playback bar's and the video window's
  subtitle menus, and the slider in Settings. A change applies at once: this Mac redraws the
  line already on screen at the new size (the player otherwise applies a new size only from
  the next line), and a Chromecast is told the new text style without reloading the video
  (in the style below). An AirPlay TV draws subtitles with its own caption
  settings and ignores the size, so while AirPlaying the size controls are hidden from the
  menus and a line in their place says to change it in the TV's caption settings; the
  Settings slider stays.
- **Subtitle style on Chromecast** (since 4 December 2026), in Settings > Subtitles: Outline
  (white text with a black outline, the default and the only look before) or Dark Box (white
  text on 75% black). A change reaches a TV that is playing at once, without reloading the
  video, as the size does. AirPlay TVs use their own caption style, and this Mac its own.
- **OpenSubtitles.com search** built in: searches by the file's hash and by title, shows
  language and download count, downloads as SRT and turns the subtitle
  on. Results made for this video are tagged and listed first: **EXACT** when OpenSubtitles
  matched the file's hash, **MATCH** when the subtitle's release name is the file's own or
  comes from the same release group and source (and names no other year or episode; in
  1.1.1 also no other film or cut, and not a whole season's pack). Since 4 December 2026 the
  file's own name counts only when it says which release it is (a group or a source): a
  subtitle named "Heat (1995)" for a video of that name is CLOSE, offered but never installed
  by itself, since it was timed to some copy of the film. The
  automatic search therefore downloads a matching subtitle first. After those (new in
  1.1.4) come ones tagged **CLOSE**: not this release, but with a name near the video's.
  That is one taken from the same kind of source (both Blu-ray, both DVD, both TV, both
  streaming) and naming no other cut, which is what mostly decides timing, or one that gives
  no source but shares two or more of the release's other words, at least one of them more
  telling than a resolution or a codec (a group, "remastered", "mux").
  Then come ones whose names don't say, then ones from another source or cut. Within each
  group the order is by how many of the video's release words the name shares, and only
  then by downloads. With nothing made for the video, a yellow line above the results says
  so: "No subtitles found for this exact file name. The first 3 are close to it.", or, when
  none is near, "No subtitles found for this file name, and none of these are close to it.
  They may be out of sync." A file whose own name describes no release (a renamed copy)
  can have no CLOSE results. The hearing-impaired column was taken out (the user's request,
  2026-11-21). **Looked up by itself** (new in 1.1.4): a video with no captions in the subtitle
  language is searched for on OpenSubtitles as soon as the details panel shows it or it
  starts playing (searches cost nothing; downloads do, so nothing was downloaded until asked,
  until "Automatically install subtitles" came in with 1.1.6, and since 4 December 2026 only
  for the video playing).
  When something is found, a pill beside "No closed captions" in the details panel and in the
  video window (whose captions bar then shows for that video) says how good a match it is:
  "Exact match found" (with a gold star on each side) or "MATCH Found online" (a same-release match; "Same release found" until 2026-12-01) in green, "Close match found" in blue. Only
  those likely to fit are offered: subtitles for the same title only (another source, or a
  name that says nothing) get no pill, bubble or card, and stay in Find Subtitles Online.
  In the video window's bar the pill says what was found, in your subtitle language. For an
  exact match (with the stars) or a same-release one it reads "Found English subtitles", with
  a green "Add now" button beside it that adds them at once ("Adding English subtitles…"; a
  failure is explained in a small popover). Until 2 December 2026 the pill itself read
  "Found English subtitles, add now" (with a "!" before that) and its click added them. A
  close (blue) match reads "Found English subtitles, not exact but should work". Clicking
  the pill opens the bubble, which says how near the match is.
  A bubble opens from the pill once per video, tagged EXACT MATCH, SAME RELEASE or CLOSE MATCH: for a subtitle made from this very file, "Found subtitles for
  this movie (or show). Would you like to add them?"; otherwise it says how near the subtitle
  is to the file. Add Them downloads and adds it (on at once while the video plays), Not Now
  closes it, "See all on OpenSubtitles…" opens the full search. The captions section of the
  panel has the same offer in a card of its own above the Closed Captions section, tinted
  by the match, with Add Them and the link to the full search; the section itself says
  "Looking on OpenSubtitles…" while it looks, or "None on OpenSubtitles either." In the
  panel's captions line the pill sits on its own line under "No closed captions". Lookups
  are kept in `online-subtitles.json`: a subtitle worth offering for 30 days, nothing (or
  nothing worth offering) for 3; a search that failed is tried again the next time the video
  is shown. Since 4 December 2026 each lookup also keeps the video file's size and date, so a
  file replaced at the same path is looked up again; of the lookups kept before then, only
  exact (hash) matches are looked up again. With "I
  don't care about subtitles" on, nothing is looked up or offered. **Remove Subtitle** (new in
  1.1.4, the user's request: one that wasn't in sync could only be turned off and stayed in
  the video's menus for good): a submenu in the Subtitles menu, the details panel's captions
  menu and the video window's CC menu lists the subtitle files attached to the video (added
  from the disk or from OpenSubtitles; tracks inside the video and files beside it can't be
  removed and aren't listed), and the details panel shows a Remove button beside the captions
  menu when such a file is the one chosen. Removing takes the file off the video in every
  playlist (`Library.detachSubtitle`), turns subtitles off if it was on, and leaves the file
  on the Mac. One that came from OpenSubtitles (told by the result number in its name,
  `OpenSubtitlesClient.fileID(ofDownloaded:)`) is remembered per video in
  `online-subtitles.json` and is passed over from then on by the lookup; the video is looked
  up afresh, so the next best can be offered. **In the subtitle menus**
  (the user's request, 2026-11-22: the match showed only in the bubble and the card): when
  the lookup has a likely match for the video, the Subtitles menu, the details panel's
  captions menu and the video window's CC menu carry an item named for it, "Add English
  Subtitles Found Online (Close Match)" (`OnlineSubtitleLookup.menuTitle`; a same-release
  match has no "(Same Release)" since 2026-12-01), which downloads
  it, adds it and turns it on in one click (`PlaybackController.addFoundSubtitle`); a
  failure shows in an alert, a menu having nowhere to say it. The item goes once the video
  has subtitles in the language. For an episode of a show the window says
  which one beside the title box ("Season 1, Episode 2"), since the search is narrowed to it;
  a film shows nothing there. Nobody is asked for a key:
  Driftcast sends its own (one per app, not per person), and since 1.1.4 the app has no
  screen, button or setting about keys. The key is built in from the builder's keychain, never
  kept in the repository or as plain text in the app (SHIPPING.md section 2a). OpenSubtitles
  counts downloads per network address; a refused key shows as "OpenSubtitles isn't answering
  Driftcast right now" and is logged. Since 4 December 2026, when OpenSubtitles answers 429
  (too many requests) or a 5xx error, Driftcast sends it nothing for as long as its
  Retry-After asks, else 60 seconds (never under 5 seconds or over an hour), and every search
  and download in that time fails at once with "OpenSubtitles is busy. Try again in a
  minute." or "OpenSubtitles is busy. Try again after <time>."

### Playlists and library
- Any number of named playlists in a sidebar; rename, delete, add videos or folders to each.
- Drag files or folders into the window, the sidebar, or onto the Dock icon, or use "Open
  With" from the Finder. Folders are searched recursively and sorted the way the Finder sorts.
  Through 1.1.2, a video opened from the Finder while Driftcast was
  already running was listed and then the app quit: SwiftUI answers an open by closing a
  single window and making it again, and closing the main window quits Driftcast. Both
  windows now decline such events (`handlesExternalEvents(matching: [])` on the scenes) and
  the app delegate alone takes the files.
- **Open…** (new in 1.1.2): File > Open… (⌘O), or the folder button beside the playlist's name,
  chooses videos or folders from the Mac, adds them to the playlist and plays the first, as
  opening a video from the Finder does. A video that is already listed plays from its row and
  isn't listed twice. Choosing something with no video in it says so.
- **Add Videos…:** the + button beside the folder, or File > Add Videos… (⇧⌘O), lists what is
  chosen and leaves whatever is playing alone. In 1.1.1 this was the only command, on ⌘O.
- **Show playlists:** dropping two or more episodes of one show (`Sopranos.S1.E11.mp4`,
  `Show.S02E05.mkv`, `Series 3x07`, `Episode 4`, names that differ only by a number) creates a
  playlist named after the show, in episode order, or adds to an existing one without
  duplicates. An unrelated film in the same drop stays where it was dropped.
- **A playlist for each season** (new in 1.1.2): the show's episodes are split by season, so
  dropping or opening seasons 1 and 2 of a show makes "Sopranos S1" and "Sopranos S2", each in
  episode order, with season 1 shown. A single season still gets its season in the name, so a
  later season lands beside it and not in it. Since 4 December 2026 an episode named only by
  its number ("Breaking Bad/Season 1/S01E01 - Pilot.mkv") is read with its folder's show
  name (see "Titles are read from file names" above) and joins that season's playlist.
  Episodes whose names carry no season number
  (`Episode 4`, names that differ only by a number) stay in one playlist named after the
  show. One episode added on its own stays where it is dropped, since a playlist isn't made
  for a single video, unless its season already has a playlist, which it then joins. Since
  1.1.3 episodes added to a season that is already listed go to their place in episode
  order (episodes 1 to 10 added after 11 to 13 come first) for as long as the list is still
  in file-name order; a list whose rows have been dragged about gets them at the end. An
  empty, untouched playlist that is dropped on becomes the first season's. A
  playlist made by 1.1.1 that is named after the show and holds a single season is renamed
  to that season when more of the show is added; one that mixes seasons is left alone.
- Each row shows a poster frame, the cleaned name, the time left (since 1.1.8 spelled out,
  "22m, 14s left" or "1h, 5m, 9s left", as the casting window says it; it was "22:14 left"), the
  stream summary (codec,
  resolution, HDR, audio, track and subtitle counts), and on the right the duration with a bar
  under it of how much has been watched. The bars form one column down the list: blue while
  there is more to watch, green once the video is finished. A video counts as finished where
  its end credits start; its row then says "Finished" instead of the time left and is faded,
  with a checkmark.
- **Sort** (new in 1.1.3), in the right-click menu of a video or of the empty space, puts
  the playlist in order once: By Name (the name each video is shown by, capitals ignored and
  numbers in counting order, so "E2" comes before "E10"), By Date Added (when each file
  arrived in its folder, as the Finder's Date Added has it, newest first; a file that can't
  be found goes last) or Unwatched First (finished videos after the rest). Videos that
  compare the same keep their order. Nothing stays sorted: videos added later go to the end,
  and the order is still yours to change by dragging.
- **Added videos are shown** (new in 1.1.3): after a drop, Add Videos… or Open…, the first
  video added is selected and the list scrolls to it. When everything dropped was listed
  already, the first of those rows is selected instead. Since 1.1.7 build 24, files dragged
  in from the Finder and let go between two rows go in there, where the line is drawn
  (they went to the end of the list wherever they were dropped); episodes of a show still
  go to their season's playlist. This drop was built the way the sidebar's is and has not
  been tried by hand.
- Under "Nothing playing" the playback bar says "Double-click a video to play it" (it said
  "Not playing" until 1.1.3, the same thing twice).
- Resume where you left off (positions saved every five seconds and on quit); "Play from
  Beginning" clears the position; mark videos watched or unwatched by hand. On this Mac and
  AirPlay a resumed video starts at the saved spot or the keyframe just before it (since 4
  December 2026; it could jump ahead to the next keyframe, skipping part of the film).
- Autoplay of the next video in the playlist; Next and Previous buttons and shortcuts.
- **Repeat Playlist** (since 4 December 2026), a checkmark item in the Playback menu: after
  the last video the first plays again, and Next on the last video goes to the first.
- Reorder by drag, move videos between playlists, take videos out of a playlist with the Delete
  key or the right-click menu (the file stays where it is), or delete a video's file from the
  right-click menu after confirming; remove with the Delete key or the right-click
  menu. Missing files are flagged.
- The library is a JSON file in Application Support, written after every change and again on
  quit.
- **A list of the videos you watch** (new in 1.1.1): each video that starts playing is added to
  a list with its file name, its cleaned name and when it was played. File > Export Watched
  Videos… saves it as a CSV spreadsheet with those three columns in that order, newest first.
  Starting the same video again within 30 minutes counts as the same viewing. It can be
  turned off in Settings > General. In 1.1.1 the list is two files in the Movies folder:
  "Videos I have watched on Driftcast" to read, and a JSON file (`filename`, `title`,
  `played`) under it.
- **The list is kept out of sight** (new in 1.1.2): it is one JSON file inside the app's own
  data folder, `~/Library/Application Support/Driftcast/watched-videos.json`, where nobody
  looking through your folders comes across it, and Export (the File menu, or the button in
  Settings > General) is how it comes out. The two files 1.1.1 put in Movies are taken in and
  removed when the app opens; one edited so that it can't all be read is moved into the data
  folder whole instead of being deleted. Out of sight is not locked: the file is plain JSON.
- **Clearing the list** (since 4 December 2026): Clear…, beside Export… in Settings >
  General, asks "Do you really want to clear the list of videos you watched?" ("Every video
  is taken off the list. This can't be undone.") with Clear List and Cancel. It empties the
  watched list and the copies kept beside it (of lists that couldn't all be read, and of
  1.1.1's), not the playlists' watched marks or resume points.
- **Undo** (new in 1.1.3): Edit > Undo (⌘Z) takes back Remove, Move, Sort, Rename, Add
  Videos, and New and Delete Playlist, and Redo puts them back. Since 4 December 2026 Undo no
  longer brings back a subtitle file removed after the change it takes back, and Undo or Redo
  of a rename also updates the playback bar, the video window's title, Now Playing and the
  TV, as Rename does.
- **Missing videos** (new in 1.1.3): a video whose file is gone says so in its row, checked
  off the main thread so a disk that has stopped answering can't freeze the list, and again
  when Driftcast comes to the front. Right-click > Locate… points one at its file's new
  place, keeping its name, subtitles, subtitle pick, Convert This Video and place in the list
  (Locate… itself can't be undone,
  and the steps before it are forgotten); Remove Missing Videos clears the ones that are
  gone. A video on a disk that is only unplugged is not counted as gone.
- **Playlists can be reordered** (new in 1.1.3) by dragging them in the sidebar.
- **A playlist from a drop** (new in 1.1.3): videos dropped between or below the playlists,
  from the Finder or dragged out of the list, get a playlist of their own where the line
  was drawn, named after them: the
  season of a show ("The Sopranos S4" for The.Sopranos.S04E12), the show when they span
  seasons (then split by season as usual), a film's title, or what their names share. A
  playlist of that name that is already there takes them instead. Rows dragged from the
  list onto a playlist move there (Option copies); the drag carries a Driftcast-only type,
  never the file, so a row dropped on the Finder copies or moves nothing. Which rows a
  drag holds is noted inside the app as it starts, because macOS would not hand the data
  back at the drop; and the space below the playlists takes rows as an insert into the
  sidebar's table, which otherwise claims a row's drag as a reorder of its own and refuses
  it.
- **Saved playlists that can't be read** (since 1.1.3) are never replaced: the list starts
  empty, and the first change moves the unreadable file aside as `library.unreadable.json`
  before anything is saved. The same goes for corrected titles, typed names and the watched
  list. Since 4 December 2026 one damaged entry no longer sets the whole file aside: the rest
  is read and kept, the file as it was is copied to `library.unreadable.json`, the error log
  says what was left out, and an alert tells the person when playlists or videos were. Only a
  file with no list of playlists at all is set aside as before.

### Playback controls
- Transport bar with Previous, back 10 s, Play/Pause, forward 10 s, Next, Stop, audio-track
  menu, subtitle menu, audio adjustments popover, and a volume slider that controls the device.
  Since 4 December 2026 the popover's audio delay follows ⌥⌘] and ⌥⌘[ in the Playback menu
  (the next − or + undid them), and its − and + buttons have VoiceOver names, "Earlier by
  0.05 seconds" and "Later by 0.05 seconds".
- A timeline with hover and drag **preview frames** (taken from the file with FFmpeg, so they
  work for MKV and AVI) and a lighter band showing how far the converter has got; seeking
  inside the band is instant, outside it restarts conversion at that point.
- The device does its own seeking: it receives the complete playlist before conversion starts,
  so the TV remote's skip and scrub work, and the device shows the real duration.
- Media keys and the Now Playing panel on the Mac: play, pause, next, previous, skip, scrub.
- Keeps the Mac awake while serving a device. Since 1.1.7 not for a video paused on this
  Mac itself, which needs nothing from it: one left paused (its window closed, say) kept
  the Mac awake until Stop or Quit. A TV paused on a stream from this Mac still does.
- Closing the main window quits the app. Closing the video window keeps a device playing, but
  pauses a video playing on this Mac; it also pauses if AirPlay ends while the window is closed,
  rather than going on as sound alone. A video still loading when its window is closed comes
  up paused, and its window stays closed (until 1.1.5 build 15 it played and the window came
  back). Play opens the window again.
- **A paused video stays paused when it is loaded again** (since 4 December 2026): after a
  change of subtitle or audio track, a change of setting, a subtitle installed by itself, or
  a seek that needs a new stream. A video window the person closed, the one shown while
  casting included, stays closed. Before, each of these played the video again and reopened
  its window. A change of screen keeps a paused video paused too, and shows its window.

### Menus and shortcuts
- **Driftcast:** About Driftcast (the full description, requirements, license and website),
  Check for Updates… (also a button in the About window), Settings… (since 1.1.6 also
  a gear button in the main window's toolbar, between the cast button and Details; the user's
  request and choice of place, 2026-12-01)
- **File:** Open… (⌘O) and Add Videos… (⇧⌘O) (new in 1.1.2; before, Add Videos… was ⌘O and
  there was no Open…), New Playlist (⇧⌘N; since 4 December 2026 it opens the new playlist's
  name in the sidebar for typing, as + New Playlist does), Details (⌘I; since 1.1.3 a window of its own,
  disabled with no video selected or playing), Show in Finder (⇧⌘R; since 4 December 2026 the
  selected video, else the playing one; before, only the playing one), Export Watched Videos…
  (new in 1.1.1).
- **View:** Show Details (⌥⌘I), plus the standard sidebar and toolbar items.
- **Playback:** Play/Pause (⌘P), Stop (⌘.), Skip Forward/Back 10 Seconds (⌥→ / ⌥←), Skip
  Forward/Back 1 Minute (⌥⇧→ / ⌥⇧←; since 1.1.7 build 24 skips made within about a third of a
  second of each other are added up from where the last was heading and sent as one seek
  when they stop, where each was counted from wherever the device last said it was, so six
  quick presses could move 20 seconds, and a video being converted began a conversion for
  each), Next/Previous Video (⇧⌘→ / ⇧⌘←), Repeat Playlist (a
  checkmark item, since 4 December 2026), Volume Up/Down (⌘↑ / ⌘↓),
  Mute (since 1.1.3; it follows a TV muted with its own remote), Audio Track submenu, Volume Booster, Downmix to Stereo, Convert This Video (since 1.1.6 build 20), Audio Delay (⌥⌘] later, ⌥⌘[
  earlier, Reset).
- **Output:** This Mac, Apple TV or AirPlay TV…, every Chromecast found (speakers in a
  submenu), Disconnect from Chromecast, Search for Devices Again.
- **Subtitles:** Off, every subtitle track and file, Add Subtitle File…, Find Subtitles
  Online…, Install Automatically (a checkmark item, since 1.1.6; grayed out since 4 December
  2026 while "I don't care about subtitles" is on or there is no OpenSubtitles access), Larger Subtitles (⌥⌘=), Smaller Subtitles (⌥⌘−), the Subtitle Size slider (these
  three are hidden while AirPlaying), Subtitle Settings…
- **Help:** Driftcast Help, Report a Problem…, Driftcast on GitHub,
  Driftcast Website, Show Error Log (new in 1.1.1).
- **Right-click on a video:** Play / Resume from 12:34 / Pause / Stop, Play from Beginning, Add
  Subtitle File…, Find Subtitles Online…, Convert This Video (one video clicked; since 1.1.6
  build 20), Details (the Details window), Rename (with one
  video clicked; new in 1.1.3), Show in Finder, Mark as Watched / Unwatched, Move to Playlist
  (any playlist or a new one; since 4 December 2026 New Playlist there names it after the
  videos, as a drop below the playlists does, or uses the playlist of that name already
  there, and opens a new one's name for typing), Select All, Sort (new in 1.1.3), Add Videos…, Remove from
  Playlist,
  Delete File… (asks "Do you really want to delete this file?", then moves the file to the
  Trash, stops it if it is playing, and takes it out of every playlist; the only command in
  the app that touches a file on disk). New in 1.1.1: a file listed twice is moved once, and a
  file already deleted in the Finder just leaves the playlists. A file that can't be moved
  stays listed, with the system's reason shown and written to the error log.
- **Right-click on a playlist:** Rename, Add Videos…, Delete Playlist. Since 1.1.2: New
  Playlist and Delete Playlist come first, then Rename and Add Videos…; the menu is the
  list's, not the name's, so it opens anywhere on the row; and a right-click in the empty
  space under the playlists offers New Playlist. Delete Playlist takes the playlist out of
  the sidebar at once, without asking; the videos' files are not touched, and the last
  playlist can't be deleted. Since 4 December 2026 New Playlist in the list's own right-click
  menu opens the new name for typing too, and starting a new playlist while another's name is
  being typed keeps what was typed.
- In the list: Space plays or pauses, Return plays the selected video, Delete removes it from
  the playlist (the file stays).
- **Select All** (new in 1.1.2): ⌘A selects every video in the playlist wherever the keyboard is
  in the main window, the sidebar included; while text is being typed it selects the text.
  Select All is also in the right-click menus. In 1.1.1, ⌘A worked only after a click in the
  list.

### Settings
- **General:** videos always resume where you left off (a switch here until 2 December
  2026) and the next one always plays on (a switch until 1.1.3); keep a list of
  the videos you watch, with Show in Finder (new in 1.1.1; since 1.1.2 the button is
  Export…, with Clear… beside it since 4 December 2026); look up posters
  and details online, show poster when a movie starts (the title card, three seconds);
  check for updates automatically, last check, Check Now. Since 4 December 2026 a cache row
  under the poster switch says "N MB cached" (or "Nothing cached", or "Measuring…") with a
  **Clear Cached Details and Pictures** button. It empties `Caches/Driftcast/Metadata`,
  `Artwork` and `Posters`, keeping `Keyframes` and the text read from picture subtitles;
  details and pictures are fetched again as videos are shown, and playlists and subtitles
  aren't touched. Until 1.1.3 it also chose which
  ffmpeg to use (the built-in copy, or a folder of your own); a folder chosen then is still
  used. Since 1.1.3 the Settings panes carry no explanatory paragraphs under the poster
  switch, "I don't care about subtitles" or the picture-subtitle settings.
- **Video:** convert on the GPU (VideoToolbox in the code; the switch's name lost the word on
  2 December 2026); conversion quality; maximum resolution; HEVC
  on Chromecast (automatic by model, always, never).
- **Audio:** preferred audio language (the Mac's language until changed); surround conversion for Apple devices (Dolby Digital
  Plus 5.1, lossless FLAC, stereo AAC); Chromecast stereo codec (AAC or Opus); pass through
  Dolby surround to Chromecast.
- **Subtitles:** turn on closed captions (always, when the audio is in another language, the
  default, or never); caption language (the Mac's language until changed);
  automatically install subtitles (on unless turned off);
  subtitle size; subtitle style on Chromecast (Outline or Dark Box, since 4 December 2026);
  "I don't care about subtitles".
- Changing a conversion setting while a video plays re-plans and restarts the stream at the
  same position a second later; since 4 December 2026 a paused video stays paused.

### Updates, about, license
- Checks the project's GitHub releases at launch and every 40 minutes (switchable; every eight
  hours until 1.1.6 build 17) and offers
  a new version in a dialog ("Update version X available"): Update Now (downloads it, checks it is signed by Leech Software, closes and reopens as the new version), Remind Me Later, Skip This Version.
  Since 1.1.7 build 24 the build number tells two copies of one version apart: a release
  whose notes carry `<!-- build N -->` (a comment GitHub doesn't show; else "(build N)" in
  the release's name) is offered to a copy of the same version with an earlier build, and
  the dialog, About and Settings then name it with its build ("1.1.7 (build 24)"). Skip
  This Version then skips that build alone. The downloaded app is held to the same rule
  (a later version, or the same one in a later build), and so is the check at the next
  launch that the swap worked. Builds before 24 compare the version alone, so a copy on
  build 23 is not offered build 24.
  Since 4 December 2026 the update must also be notarized by Apple (the ticket stapled to it
  answers that offline), and when this account can't replace Driftcast where it is (a
  standard user with it in /Applications, a disk image, a read-only folder) the dialog
  offers Download Update, which opens the release's disk image, instead of an Update Now that
  failed. The dialog no longer floats above other apps: an offer from the automatic check
  (or after Remind Me Later) waits while a video is starting or playing, or while Driftcast
  isn't in front, and shows when playback stops with Driftcast in front or when Driftcast is
  next brought forward. Check for Updates shows it at once. One network session serves
  every check (each check made a new one).
- About window with the version, "by Leech Software" linking to leechsoftware.com, how it
  works, what it plays, what you need, tips, the license statement, copyright, trademarks, and
  buttons for the license and acknowledgements.
- No trial, no time limit, no license key, no account, no ads, no analytics.
- Licensed under the GNU General Public License v3; FFmpeg (GPL) and macSubtitleOCR (MIT)
  are credited in `NOTICE.md`, which is also inside the app.
- Universal app (Apple silicon and Intel), Developer ID signed and notarized, macOS 13 Ventura
  or later. Nothing to install besides the app: FFmpeg is inside it. If that copy is missing
  or can't run, a banner says so ("Reinstall Driftcast.") with a **Download Driftcast**
  button to the latest GitHub release (since 4 December 2026; it was "Settings…", which has
  had nothing about ffmpeg since 1.1.3).

### Diagnostics
- Every request a device makes to the built-in server and every player event is logged to the
  unified log (subsystem `com.leechsoftware.driftcast`), readable in Console or with
  `/usr/bin/log stream`.
- **Error log** (new in 1.1.1): each failure is written as one line to
  `~/Library/Logs/Driftcast/Errors.log` with the time, the version, what was being done, the
  file, the system's reason and its error numbers. Logged: a video that won't start or stops
  with an error, a TV that connects over AirPlay but never asks for the video, a file that
  can't be moved to the Trash, a failed subtitle search or download, a failed update, a failed
  Chromecast search, a poster card that couldn't be made (ffmpeg can't make one for Dolby
  Digital Plus in 6.1 or 7.1; the film plays without it), and a watched list that can't be
  written. New in 1.1.2: playlists that can't be saved, saved playlists found changed by
  something other than this copy, and another copy of Driftcast that was closed, or made way
  for, at launch. Since 4 December 2026: the video server stopping and being restarted (three
  times in a row at most), saved playlist entries that couldn't be read, and playlists
  written by a later version. Help > Show Error Log shows the
  file in the Finder. Past 512 KB the older half is dropped.
- The details panel's File section shows a file's streams and, for the current output
  device, exactly what would be passed through, converted or drawn in, and why. Since
  1.1.3 Container is one name, chosen by the file's extension ("MP4"), where it used to
  list the whole family ffprobe's reader covers ("mov,mp4,m4a,3gp,3g2,mj2").
- The audio adjustments popover shows the same "Stream" notes for the playing video.

---

## How a video reaches the TV

1. **You pick a video** (double-click, Return, the right-click menu, or autoplay). Driftcast
   saves the previous video's position, then probes the file with `ffprobe` (JSON output,
   cached per file): duration, container, bit rate, the video stream (codec, profile, level,
   pixel format, size, frame rate, color transfer, Dolby Vision side data), every audio stream
   (codec, profile, channels, language, title, default flag), every supported subtitle
   stream (codec, language, title, default and forced flags), the title written into the file,
   and the chapters, from which the start of the end credits is taken.

2. **Tracks are chosen.** The audio track is the first one in your preferred language (default
   track first), else the file's default track. The subtitle is none, unless "Turn on closed
   captions" is Always (or When the audio is in another language, the default, and the audio
   is tagged with a language other than yours): then a full subtitle in your language (text before
   picture). Subtitle files next to the video and ones you attached are included.

3. **A plan is made** (`StreamPlanner`) for the output device's profile:
   - Video is **copied** unless: conversion is forced; the codec isn't in the device's list;
     the picture is taller than the limit (device limit, your setting, and the device's
     over-30 fps limit); H.264 is 10-bit or above the device's level; the pixel format is
     unusual; the file is HDR and the device isn't; or a picture subtitle must be drawn in.
     Otherwise it is **converted** to H.264 at the lowest of the file's height and the limit,
     at the chosen bit rate (doubled for 4K), with the hardware or software encoder.
   - Audio is **copied** unless: the codec isn't supported; it has more channels than the
     device takes (two for Chromecast without passthrough, eight otherwise); the booster or
     downmix is on. Otherwise it is **converted**: stereo sources and downmixes become AAC
     (192 kbps) or Opus (160 kbps); surround for Apple devices becomes Dolby Digital Plus 5.1
     (640 kbps), FLAC, or stereo per Settings; surround for Chromecast becomes Dolby Digital
     Plus 5.1 with passthrough on, else stereo.
   - **Direct play** (the device reads the original file) happens only when the file's
     extension is one the device opens natively, nothing is converted, no picture subtitle is
     drawn in, there is no audio delay, the chosen audio track is the first one (devices
     always play the first), the device isn't a speaker, and, for Apple devices, there is no
     text subtitle (AVPlayer can't side-load one) and HEVC is tagged `hvc1`. A local file
     whose own title tag differs from its cleaned name (release files often carry the release
     name there) is repackaged instead, since a TV reading the file shows that tag; the HLS
     output carries no tags. Everything else goes through HLS.
   - The plan carries human-readable notes ("Video: HEVC 4K HDR10, sent untouched", "Audio:
     DTS 5.1 converted to Dolby Digital Plus 5.1 (DTS isn't supported)"), shown in Media Info
     and the adjustments popover.

4. **The device is connected.** For a Chromecast, a TLS connection is opened to port 8009 and
   the Default Media Receiver is launched (see below); the Mac's address on the interface that
   reaches the Chromecast becomes the host of every URL. For this Mac and AirPlay, the address
   of the Mac's primary network interface is used (the system's primary interface when it is a
   real link, else the first live Wi-Fi or Ethernet port, never a VPN tunnel unless nothing
   else is up).

5. **Subtitles are prepared.** Text subtitles are extracted to WebVTT cues with ffmpeg (external
   files are first decoded as "Any text encoding" above describes, then a `.vtt` is parsed
   directly and others go through ffmpeg as UTF-8). Picture subtitles go through OCR if allowed, with a cached SRT per file and track.

6. **A session is created** (`StreamSession`) with a random 16-character id. For HLS, a
   **segment grid** is decided before any conversion: a fixed 4-second grid when video is
   converted (ffmpeg is forced to put a keyframe at every multiple of 4 s), or one segment per
   source keyframe when video is copied (keyframe times come from `ffprobe` packet flags and
   are cached). The complete VOD playlist is therefore known up front. Since 4 December 2026
   one keyframe scan is shared by every load of the file, so a seek or a change of track
   during "Indexing keyframes…" no longer starts it over; a scan no load is waiting for is
   ended 15 seconds later. Since 1.1.7 a keyframe list is kept only when the read got to
   the file's end (within a minute of it for a film, ten seconds for a clip): a read that
   stopped part-way, the file's disk having dropped out, still ended well with what it had,
   and that list, kept for good, ended every later showing of the film where the read had
   stopped. Also since 1.1.7 the fixed grid has no last segment shorter than a tenth of a
   second (12.00 s of picture under 12.06 s of sound gave a fourth segment that no
   conversion ever wrote, and the video ended in an error instead of ending); a longer
   overhang of sound is served as a last segment of sound alone, placed by its sound track;
   and a conversion or copy from the film's beginning always holds the film's first
   segment, however late and close together its first keyframes are (a first keyframe 1.5 s
   in and a second 0.6 s later left the first segment unserved, and the film couldn't be
   played from its start).

7. **The title card** (when on, for this Mac and AirPlay) is drawn by the app at the stream's
   picture size and encoded by a second ffmpeg into a short clip with silent sound while the
   first segments are produced, in the film's own formats (`TitleCard.Format`: HEVC Main 10
   before 10-bit HEVC, H.264 before converted video, and the film's audio codec, channel
   layout and sample rate). The playlist places it before the segment where playback
   starts, between `EXT-X-DISCONTINUITY` tags with its own `EXT-X-MAP`. Every position the device reports is mapped back to film time, and
   subtitle cues are moved past the card. Starting from the beginning is exact; resuming
   starts the film at the segment boundary just before the saved position. A file that could
   have been played directly is repackaged (not converted) so the card can be included.

8. **Conversion starts** where playback starts. One ffmpeg job writes fragmented MP4 segments
   from that time with `-copyts`, so timestamps stay absolute. If playback starts mid-file, a
   short job at the start produces the one init segment the device will use for the whole
   stream. Playback begins as soon as the first segment at the start time exists.

9. **The device fetches** the playlist, init segment and segments from Driftcast's HTTP server.
   A segment that isn't produced yet makes the server wait for the job; a request far from any
   running job starts a new job there (at most two jobs; the least recently used is stopped).
   Since 1.1.7 build 24 finding the job and starting one is a single step, so requests
   that come together for the same far place (right after a seek) share one new job where
   each started its own (four at once started three). When the later of two segments is
   asked for first, the earlier one still gets a job of its own: a run can't go back.
   A request the device gives up on (it hangs up, as in a fast scrub) starts no job (since 4
   December 2026; abandoned requests started jobs that put out the one being played, over
   and over).
   Segments from different jobs are joined onto one timeline by rewriting each fragment's
   decode time (`tfdt`) and blanking `sidx` boxes (`MP4Boxes.rebase`).

10. **Status flows back** every second (Chromecast media status polling, AVPlayer time
   observer): position, state, volume, finished or error. Progress is saved; once the end
   credits start the video is marked watched, and at the end the next one starts.

---

## The media server

- An HTTP/1.1 server on Network.framework listening on every interface at port **48100** (or a
  system-chosen port if that is taken), handling GET, HEAD and OPTIONS with keep-alive. Since
  4 December 2026 the port is no longer opened for sharing: a second copy (a test copy, or
  another person logged in) that finds 48100 in use takes a free port, and its URLs carry
  the port it really has, where both could listen on 48100 and get each other's requests.
  Since 1.1.7 build 24 it answers only this Mac and the networks it is on: a caller's
  address must be loopback, link-local, in a private range (10, 172.16 to 172.31, 192.168,
  100.64 to 100.127, IPv6 fc00::/7) or on the network of one of this Mac's interfaces (an office that hands out
  internet addresses); anyone else is hung up on before a request is read, and the first
  one turned away in a run goes in the error log. A stream's address has a random id nobody
  outside could guess, but the port itself answered whoever could reach it.
- **Limits** (since 4 December 2026; before, the server closed nothing, and an unplugged
  Chromecast's connections stayed open for good): at most 64 connections, past which the one
  that has waited longest for a request is closed (or, with all 64 busy, the new one is
  refused); 15 seconds for a request's headers to arrive; a kept-alive connection closed after
  60 seconds idle; and a response that makes no progress for 30 minutes closed, long enough
  that a paused player keeps its connection. A device hanging up cancels the work for its
  request, such as a segment ffmpeg was making for it.
- **Restarts itself** (since 4 December 2026): if the listener stops, it is made again after
  1 second, doubling up to 30, on the port it had, so that URLs already handed out work
  again. Until it is back, playback fails with "Driftcast's video server isn't running, so
  there is nothing for the screen to play. Try again in a moment, or quit and reopen
  Driftcast." rather than handing the device a URL that nothing answers.
- Paths, all under a random per-session id so nothing else on disk is reachable:
  - `/s/<id>/media.<ext>`: the original file with byte ranges (direct play).
  - `/s/<id>/master.m3u8`: HLS master for AVPlayer and AirPlay, with a WebVTT subtitle
    rendition when subtitles are on. Its `BANDWIDTH` is the same estimate as the Chromecast's
    (since 1.1.5; it was a fixed 20 Mbps, which a TCL Roku TV refused over AirPlay).
  - `/s/<id>/cast.m3u8`: HLS master for Chromecast with `BANDWIDTH`, `CODECS`, `RESOLUTION`,
    `FRAME-RATE` and `VIDEO-RANGE`, the codec strings read from the stream's own init segment
    (for example `hvc1.2.4.L120.90,ec-3` or `avc1.64001F,mp4a.40.2`).
  - `/s/<id>/stream.m3u8`: the complete VOD media playlist (`EXT-X-VERSION:7`, independent
    segments, `EXT-X-MAP`, every segment listed, `EXT-X-ENDLIST`).
  - `/s/<id>/init.mp4`, `/s/<id>/segNNNNN.m4s`: produced on demand.
  - `/s/<id>/intro-init.mp4`, `/s/<id>/intro-0.m4s`: the title card clip.
  - `/s/<id>/subs.vtt`: the whole subtitle file (Chromecast text track).
  - `/s/<id>/subs.m3u8`, `/s/<id>/subs-N.vtt`: 10-second subtitle segments (AVPlayer).
  - `/s/<id>/poster.jpg`: artwork for the Chromecast.
- CORS headers on every response (`Access-Control-Allow-Origin: *`, allowed and exposed
  headers for ranges), which Chromecast requires for adaptive streams and subtitles.
- Byte ranges on files and on in-memory bodies (206, 416), `Cache-Control: no-cache` on
  playlists and subtitles.
- Each request is logged with method, path, status, time taken, range, caller address and
  user agent. Requests from the Mac's own addresses are told apart from a device's, which is
  how the AirPlay warning knows the TV never asked for the stream.

---

## Chromecast, in detail

- **Discovery:** Bonjour `_googlecast._tcp` with TXT records: `fn` friendly name, `md` model,
  `id` stable id, `ca` capability flags (1 video out, 4 audio out, 32 speaker group). Devices
  without video output are listed as speakers; the model name is the fallback. The search
  runs from launch; after five seconds with nothing found the menus say so ("None found on
  this network", "No Chromecasts on this network"). A failed search starts again by itself
  after 2 seconds, doubling up to 60, forgetting the devices it had (since 4 December 2026).
- **Connection:** TLS to the device (its certificate is accepted as is; Cast devices use
  Google's own authority), IPv4, 15-second connect timeout, 20 seconds overall for the first
  message; a connection that is "waiting" (for example while macOS asks you to allow local
  network access) is not treated as a failure.
- **Protocol:** Cast v2 messages are hand-encoded protobuf (`CastMessage`: protocol version,
  source, destination, namespace, payload type, UTF-8 payload) framed by a 4-byte big-endian
  length. Namespaces: `tp.connection` (CONNECT/CLOSE), `tp.heartbeat` (PING every 5 s, PONG
  on request, a 25-second silence drops the link; time this Mac spent asleep doesn't count
  toward it: since 1.1.7 build 24 any sleep of more than 5 seconds gives the link its 25
  seconds afresh, where only one of more than 30 did, so a lid closed for 20 to 30 seconds
  dropped a healthy link), `receiver` (GET_STATUS, LAUNCH, STOP,
  SET_VOLUME), `media` (LOAD, PLAY, PAUSE, SEEK, STOP, GET_STATUS).
- **Session:** CONNECT to `receiver-0`; GET_STATUS to join the Default Media Receiver
  (`CC1AD845`) if it is already running, else LAUNCH it and poll until its transport id
  appears; CONNECT to that transport; LOAD.
- **LOAD request:** `contentId`/`contentUrl` (the stream URL), `contentType`
  (`application/x-mpegURL` or the file's type), `streamType` BUFFERED, `duration`, metadata
  with title and poster image, `hlsSegmentFormat` and `hlsVideoSegmentFormat` set to `fmp4`
  for HLS, `autoplay`, `currentTime` (the resume point), and, when subtitles are on, one TEXT
  track (`text/vtt`, named and tagged with its language) activated through `activeTrackIds`,
  with a text style at your text size: white with a black outline, or since 4 December 2026
  white on a box of 75% black (`#000000BF`), as Settings > Subtitles says. A change of either
  is sent to the playing TV with `EDIT_TRACKS_INFO`, without reloading.
- **Status:** media status is polled every second and applied: playing, paused, buffering,
  idle with reason (FINISHED ends the video, ERROR reports the detailed error code), current
  time, device volume.
- **Volume** is the device's receiver volume; **Disconnect** stops the receiver app on the TV
  and closes the connection. Since 4 December 2026 quitting while a connection is being made
  or remade stops the player on the TV too, where it was left on the receiver screen (or a
  video being reconnected played on until its stream stalled); quitting waits up to two
  seconds for that, and not at all when nothing of the kind is under way.
- **Reconnection:** a dropped connection is retried three times (2, 4 and 6 seconds apart),
  the session rejoined and the video reloaded at its position.
- **Since 1.1.3** only Driftcast's own media session on the TV is followed, so another
  phone casting to the same TV is not taken for Driftcast's video; the volume slider follows
  the TV's own volume and mute; playback stopped by voice or from another device is noticed;
  and a dropped connection shows "Reconnecting to …" in the bar and rejoins the playing
  video where it was, paused if it was paused, without relaunching the player on the TV.
- **Not yet verified on hardware.** No Chromecast was available during development. The
  implementation follows Google's documentation and the pychromecast and node-castv2
  projects, and the playlist attributes Google's player documents as required are present.
  That includes all of the 1.1.3 changes above.

---

## This Mac and AirPlay, in detail

- Playback on the Mac uses `AVPlayer` with the standard `AVPlayerView` controls, floating
  controls, full screen and picture in picture. AirPlay is `AVPlayer`'s external playback: the
  TV fetches Driftcast's URLs itself, so HEVC, HDR and Dolby audio reach it untouched.
- The AirPlay list is the system's own. The toolbar's AirPlay button and the "Apple TV or
  AirPlay TV…" items in the Output menus open it through the AirPlay button of the video
  window's player (`AVPlayerView`), the only picker that moves the video: an
  `AVRoutePickerView` the app makes lists the same devices, but on macOS 26 choosing a TV in
  it leaves the video on the Mac. With a video loaded and its window closed, the window opens
  first; with nothing loaded, the toolbar's own picker is the fallback. Confirmed on an
  AirPlay TV.
- Since 1.1.7 build 24, This Mac in the Output menus, chosen while an AirPlay TV shows the
  video, opens that same list: this Mac is one of the devices in it, and choosing it there
  brings the video back. (It did nothing: the output was this Mac's player already.) And
  AirPlay turned on or off under a loaded video loads it again where it is, when the other
  screen has its own audio delay, downmix, booster or Convert This Video. Neither was tried
  on a TV.
- The TV's own pause and seek panel shows the cleaned name, short enough not to wrap: an
  episode is its season and episode alone, "Season 4, Episode 7", without the show's name
  (the user's request, 2026-12-02; in 1.1.5 build 15 it was "The Sopranos · Season 4,
  Episode 7" when that fitted on a line, else the name over the number, and before that always
  the two lines); a film is its name, without the year
  once it has been found online (the title card showed it), with the year when it hasn't. The
  panel itself is drawn by the TV.
- HLS streams for Apple devices use `master.m3u8`, where subtitles are a WebVTT rendition
  (10-second segments with `X-TIMESTAMP-MAP`) that AVPlayer lists as a legible option and
  Driftcast selects. Direct-play MP4 files are served whole.
- Stalls, item errors and failed-to-play events are logged with the player's error log entries.
- A video that isn't ready to play within 30 seconds fails with "The video didn't start
  within 30 seconds." and isn't tried again converted (since 4 December 2026; seeking a
  player item that wasn't ready could crash Driftcast).
- If an AirPlay TV is connected and has not fetched anything for 15 seconds after playback
  should have started, a banner explains the likely causes (different network, VPN, firewall)
  with a button to Network settings.

---

## Audio, in detail

- Passthrough and conversion rules are in "Features" above. Conversions resample with
  `aresample=async=1` so the sound stays in step.
- **Volume booster:** `dynaudnorm` (frame 150 ms, gauss 15, peak 0.9, max gain 10) followed by
  `alimiter` at 0.95, applied whenever on (forces audio conversion).
- **Downmix:** forces a two-channel conversion.
- **Audio delay:** the audio stream is read from a second input with `-itsoffset`, so the
  picture and sound shift relative to each other; positive delays the sound. Changing it
  restarts the stream after a 0.9-second pause so several clicks become one restart.
- Audio-only devices (speakers, groups) receive HLS with the video dropped.

---

## Subtitles, in detail

- Text subtitles inside the file are extracted with `ffmpeg -f webvtt` and parsed into cues;
  external files likewise, `.vtt` read directly. Cues are served either as one WebVTT document
  (Chromecast side-loaded track) or as HLS subtitle segments (Apple).
- Picture subtitles: PGS and VobSub inside MKV are read by the vendored MKV parser; `.sup`
  and `.idx`/`.sub` files directly. Each image is recognized with the Vision framework in the
  track's language, your preferred language and English; results are written through an SRT
  fixer and cached in Application Support/Driftcast/OCR keyed by file, modification date and
  track. Without OCR (or for DVB/XSUB), the subtitle is overlaid onto the video during
  conversion.
- Since 1.1.7 build 24 a track's pictures are kept as the run-length data the stream holds
  and decoded when the recognizer takes each (`EncodedPicture`, decoded in
  `SubtitleImageSource.createImage`); every picture was decoded when the track was read and
  held, a byte a pixel, until the last was recognized. Measured: 2,000 full-frame DVD
  pictures held 818 MB and now hold 14 MB; 500 full-frame 1080p Blu-ray pictures 1,000 MB
  and now 15 MB. Each picture is decoded once more than before (once as the track is read,
  so that a damaged one is skipped as it was and a Blu-ray picture shown twice is still one
  line; 0.3 to 0.7 ms each). A track stops at 50,000 pictures or 1 GB of run-length data
  (it was 2 GB decoded, which a long track of full-frame pictures could reach and be cut
  off); a file made to repeat one huge picture holds little memory now but can take
  minutes of one core to read, and stops with the video.
- One language of a multi-language `.idx` is `SubtitleChoice.external(url, track:)`: its
  place among the index's languages (`VobSubIDX.languages(in:)`: one for each `index:`
  number among the sections that have timestamps, in file order, which is how the bundled
  ffmpeg numbers its subtitle streams of an index; measured) and its `id:` code. The reader
  takes that section, burn-in maps `[n:s:<place>]` where it always drew the first, and the
  kept reading is per language. The index (up to 4 MB) is read whenever a video's subtitles
  are listed. Tried only on indexes the harness builds, not on a ripped disc's, and the
  burn-in only on the software route.
- Since 1.1.3 the MKV reader keeps every element inside its parent and the file (a file
  still being written, or a damaged one, ends the reading instead of looping), reads tracks
  packed with zlib or header stripping (bzip2, LZO and encrypted ones are burned in), and
  reads only the track that was chosen. The pictures go through Vision's older request
  (`VNRecognizeTextRequest`): macOS 15's newer one crashed inside Vision when several
  pictures were read at once on macOS 26.2, and was about three times slower one at a time.
  One reading uses Vision at a time; it reports its progress, stops when the video is
  stopped, and a track that failed is not tried again until the next launch. "Read Subtitles
  Again" in the subtitles menu throws the kept text away and reads the pictures again.
- Limits on damaged or hostile files (since 4 December 2026): reading a picture track stops,
  keeping what it has, at 2 GiB of decoded pictures or 50,000 pictures; an MKV's compressed
  subtitle blocks may unpack to 512 MB in all (and one track's data hold 512 MB). A cue whose
  time isn't a finite number or is past 10,000,000 seconds (about 115 days) is dropped, in
  picture subtitles and text ones alike; such a time could crash Driftcast.
- Languages: three-letter container codes are mapped to two-letter codes and localized names;
  a file suffix is treated as a language only when the system knows a name for it, so
  `Up.srt` isn't "language up".
- OpenSubtitles: REST API v1 with the app's or your key; search parameters sorted and
  lower-cased as the API requires; the 64-bit movie hash (file size plus word sums of the first
  and last 64 KiB) finds exact releases; downloads land in Application
  Support/Driftcast/Subtitles as `Title.lang.id.srt` (`Title.lang.forced.id.srt` for one that
  covers only the foreign-language lines) and are attached to the video. A file already
  downloaded is used again. Since 4 December 2026 the title is cut so the whole name fits the
  255 bytes a file name may have (a long video name made the save fail after the download
  had been counted), and Cancel in Find Subtitles Online during a download keeps the file,
  which was counted, but doesn't attach it. Portuguese, Chinese and Norwegian are asked for as `pt-br,pt-pt`,
  `zh-cn,zh-tw` and `no`. Forced-only results are listed last and marked, and the automatic
  search never picks one. Since 1.1.7 build 24 up to three pages of results are read (150;
  only the first 50 were, in no order that put this copy's first), a result on two pages is
  listed once, and a subtitle OpenSubtitles marks as translated by a machine (`ai_translated`
  or `machine_translated`) is listed after a person's of the same kind and marked MACHINE in
  the search sheet. The sheet's language menu is the sheet's own since then: it starts as the
  language in Settings > Subtitles and no longer changes it.

---

## Library and playlists, in detail

- `library.json` in `~/Library/Application Support/Driftcast/` holds playlists (id, name,
  items with id, URL and attached subtitle files), progress per file path (position, duration,
  updated), the set of watched paths and the selected playlist. Writes are coalesced (0.5 s)
  and forced on quit. Since 1.1.2 they go through one queue, so they land in the order they
  were made and the write at quit waits for one already under way; a write that fails goes to
  the error log. Reading the file at launch writes nothing; until 1.1.3 it scheduled a save
  of the list just read. Since 4 December 2026 the file carries a `format` number (2; a file
  without one is 1), and a file written by a later version is copied to `library.newer.json`
  before this version saves over it. Also since then, at launch the settings kept by path
  for files in no playlist (the subtitle pick, Convert This Video, the screens a video failed
  on) are forgotten; watched marks, resume points and typed names are kept, so a video
  removed and added again comes back as it was. This is skipped when the file could be read
  only in part or came from a later version.
- **One copy at a time** (new in 1.1.2): every write replaces the whole file with the list
  the running copy holds, so two copies open together each erased what the other had added.
  That happens without anyone meaning it: macOS opens a double-clicked video with the newest
  copy of Driftcast it knows of, in whatever folder, even while another copy is running (one
  in Applications and one in Downloads, or one still on its disk image). The copy being
  opened now asks any copy already running to quit, which makes it save its playlists and
  the place in what it was playing, waits up to six seconds for it to go, and only then
  reads the playlists. If the other copy doesn't quit (it has a question on screen), the new
  one brings it forward and quits instead, touching nothing. Both are noted in the error
  log. A copy that finds the file changed by something else notes that too, once. Versions
  before 1.1.2 know nothing of this, so an older copy opened after a newer one still runs
  beside it. `-AllowSecondCopy YES` on the command line lets a copy start beside another,
  for a test run with its own data folder.
- Progress rules: a video is finished where its end credits start. When the file has a
  chapter named for them in its second half ("End Credits", "Credits", "Abspann",
  "Générique", "Titoli di coda" and other languages), that chapter's start less 10 seconds
  counts (new in 1.1.1: the first such chapter, so a "Post-Credits Scene" chapter doesn't move
  it later); otherwise the last 4% of the file (at least 30 s, at most 10%) is taken as the
  credits. Positions under 10 s are not saved (so a rewind to the start keeps the old resume
  point); "Play from Beginning" clears it.
- Show detection (`SeriesName`): episode markers `S01E02`, `S1.E11`, `1x02`, `Season 3`,
  `Episode 4`/`Ep 4`/`E4`/`Part 2`/`Chapter 5`/`Volume 1`/`Disc 2`/`CD1`, ` - 03`, or a common
  prefix of at least four characters and half the shortest name that doesn't cut a word.
  Dots and underscores become spaces, release tags are trimmed, and a show needs at least two
  files.
- An untouched playlist still called "Playlist" or "Playlist 2" is renamed to the show when a
  whole drop is one show; otherwise a new playlist is appended, and existing playlists with the
  same name (case-insensitive) are reused without duplicate files.

---

## Files and folders Driftcast uses

| Where | What |
|---|---|
| `~/Library/Application Support/Driftcast/library.json` | playlists, positions, watched marks |
| `~/Library/Application Support/Driftcast/Subtitles/` | subtitles downloaded from OpenSubtitles |
| `~/Library/Application Support/Driftcast/OCR/` | text read from picture subtitles (SRT) |
| `~/Library/Caches/Driftcast/Posters/` | poster frames (JPEG, keyed by path and modification date); emptied by Clear Cached Details and Pictures (since 4 December 2026) |
| `~/Library/Caches/Driftcast/Keyframes/` | keyframe indexes for copied video; since 1.1.7 build 24 a list not read for 120 days is removed at launch, and beyond 3000 lists the ones read longest ago (a list is kept under its video's path and date, so one for a video since moved or deleted was never removed) |
| `~/Library/Caches/Driftcast/Metadata/`, `Artwork/` | film and show details and their posters; emptied by Clear Cached Details and Pictures (since 4 December 2026) |
| `~/Library/Application Support/Driftcast/title-overrides.json` | titles corrected by hand |
| `~/Library/Application Support/Driftcast/title-names.json` | names typed in the list with Rename (new in 1.1.3) |
| `~/Library/Application Support/Driftcast/online-subtitles.json` | what OpenSubtitles had for each video looked up by itself (new in 1.1.4): the best result, kept 30 days when worth offering, else 3, with the video file's size and date since 4 December 2026; and, per video, the results that were added and then removed, which are not offered again |
| `~/Library/Application Support/Driftcast/watched-videos.json` | the list of videos played (since 1.1.2; in 1.1.1 it is `~/Movies/Videos I have watched on Driftcast.txt` and `.json`) |
| `~/Library/Logs/Driftcast/Errors.log` | the error log (new in 1.1.1) |
| `$TMPDIR/DriftcastStreams/<pid>/<session>/` | HLS segments while a video plays; removed when it stops and at quit; folders of copies that are no longer running are cleaned at launch |
| `~/Library/Preferences/com.leechsoftware.driftcast.plist` | settings |
| `Driftcast.app/Contents/Resources/ffmpeg/` | the bundled ffmpeg and ffprobe with their licenses |
| `Driftcast.app/Contents/Resources/Licenses/` | `LICENSE.txt` and `NOTICE.txt`, opened from About |

Network: TCP 48100 inbound from the device (any port if 48100 is busy), TCP 8009 outbound to a
Chromecast, Bonjour (mDNS) for discovery, outbound HTTPS to en.wikipedia.org, www.wikidata.org and api.tvmaze.com (film and show
details, switchable),
api.github.com and github.com (update check and download) and
api.opensubtitles.com (for a video with no captions in your language, and when you search). macOS 15 and later ask once for
local-network permission.

---

## What is untested, and known limitations

- **Chromecast on real hardware:** never tried. The protocol, playlist attributes and
  per-device limits follow Google's documentation; the logic harness verifies the playlists,
  codec strings and conversions that a Chromecast would receive, with AVPlayer standing in as
  the player.
- **Side-loaded subtitles with HLS on Chromecast:** Google documents side-loaded WebVTT tracks
  for MP4 and requires CORS, which is in place; whether its player accepts them with an HLS
  stream has not been confirmed.
- **Older macOS:** the app and FFmpeg were compiled for macOS 13 and 12 respectively and FFmpeg
  checked against those limits, but the app has only been run on macOS 26.
- **Intel Macs:** the whole test suite passes as Intel code under Rosetta on an Apple silicon
  Mac, using FFmpeg's Intel build; no real Intel Mac has been used. If an Intel GPU refuses part
  of the GPU route, the conversion steps down by itself.
- **Dolby Vision profile 5 converted to H.264** can't be accurate (no tool here reshapes it),
  and the note in the stream details says so. Passed through, it is labeled correctly.
- No spatial audio virtualization, no phone remote, no network speed test.
- Dolby Vision is passed through as HEVC to devices that report HDR support; whether a given
  TV shows the Dolby Vision layer or only the HDR10 base layer depends on the TV, and
  dual-layer (profile 7) files have not been tested.
- AirPlay to a device the Mac cannot reach on its chosen address (two networks, VPN, firewall)
  shows the warning banner but cannot be fixed from inside the app.
- **One copy at a time** was tried with two hidden test copies under a test identifier: the
  running one saved and quit and the new one carried on; a copy frozen so it couldn't answer
  was left alone and the new one quit. It has not been tried by double-clicking a video in
  the Finder with two real copies installed, and a copy older than 1.1.2 opened second is
  not stopped.
- **What was fixed for 1.1.7** (7 December 2026), after a second review of the whole
  source. Each of these has a check in the logic harness (841 checks in 1.1.7) unless it
  says otherwise:
  - *Conversion and streaming.* The three segment fixes and the keyframe list described
    under "A session is created". With the title card first and the film's first keyframe a
    moment in (0.2 s), the subtitles' playlist had one more discontinuity than the video's;
    both now break in the same place. A double quote or a line break in a subtitle's name
    no longer ends the name early in the playlist. A length no film has (more than thirty
    days, negative, or not a number, from a damaged header) is taken as not known.
  - *Pictures.* The poster's three tries (10%, 30% and 50% in) of a clip a few seconds
    long fell in one two-second stretch of the frames remembered, so the second and third
    were answered with the first's black frame and the clip was put down for good as
    having no picture; each try is now remembered by its own place. Posters are written
    whole or not at all (that one not checked).
  - *Names.* A film numbered within its series and named with its year ("Harry Potter - 02
    - Chamber of Secrets (2002)") is a film, not episode 2. A sound file's number is its
    track's: "Pink Floyd - The Wall - 05 - Another Brick in the Wall.flac" was shown as an
    episode and looked up as one; sound files are now shown by their names as words and
    never as episodes. A show named with hyphens for spaces ("the-sopranos-s01e01") was
    put in a playlist called "The-Sopranos S1", beside the "The Sopranos S1" it belonged in.
  - *Watched list.* A list file that opens but isn't the list made Export say "No videos
    have been played yet"; it now says the list couldn't be read. At Quit the list and the
    error log finish writing first (not checked by the harness).
  - *Subtitles.* A PGS line marked forced was taken for a cropped one and dropped, so a
    track of forced lines only came out empty. A DVD subtitle index with a comment that
    isn't UTF-8 couldn't be opened. "ª", "º" and "µ" no longer count as foreign letters
    (not checked).
    Text read out of a file whose clock doesn't start at zero came that much late. A
    subtitle download whose file didn't arrive asked for a new link at every try, each
    counted against the day's downloads; the link already given is now used again. A
    subtitle in several files (a film split over discs) is never "the same release" (not
    checked). A
    kept lookup written by an earlier version is read entry by entry, so one that can't
    be read no longer loses the lists of what was taken off and what was installed. In
    matching by name: another country's show ("The Office UK" for "The Office US") and
    another disc ("CD1" for "CD2") are mismatches; a title's own words aren't a source
    ("Charlotte's Web" named no streaming copy); "Final Cut", "Ultimate Edition", "Special
    Edition", "Alternate Cut", "Assembly Cut", "Rogue Cut" and "DC" are cuts; and another
    film's name ("Alien 3" for "Alien") is never a close match.
  - *Playback* (none of these checked by the harness; the Chromecast ones not tried on a
    device). Pause pressed while a Chromecast showed the poster was undone when the
    poster's hold ended. A video that had already failed isn't started again when the
    Chromecast's link comes back. Closing the main window, or Update Now, while casting
    left the TV on the player: the quit waited on work that couldn't run until the quit
    itself returned. On this Mac and AirPlay a video resumed part-way played a moment
    from its beginning before jumping to its place. A video whose file is on a disk that
    has stopped answering held the whole app, Stop included, before its time limit could
    count: the file is now looked for, and its folder listed, away from the main thread.
    Stop pressed during "Looking up details…" left a player that took neither Play nor
    Space. A load that failed before the device was asked left the last video playing on
    under this one's error. A drag on the timeline cut off by the video ending froze the
    position of every later video. The keyboard's Previous key started a video after Stop.
    An audio delay set while AirPlay was on was saved for this Mac. A setting switched on
    and back off within a second reloaded the video for no change.
  - *Main window and details panel* (drawn off screen and measured, see below; not
    checked by the harness). The panel asks for its wider size only for a frame that is
    wider than tall, not across an empty panel, and not on a screen too narrow for it; the
    window gives back the width it took. The list's highlight goes with the panel when the
    panel moves to another video by itself. The notes on opening captions use the
    library's copy of the video. "The file couldn't be found" comes before ffprobe's own
    words. The captions menu no longer says "Off" beside a button reading "Turn Off" after
    a video was started some other way. Play in the panel plays the row of the playlist on
    screen. A subtitle bubble or a failed download's words no longer stay up for the next
    video. The casting controls' Play/Pause button has a VoiceOver name.
  - *Release scripts.* `make-release.sh` stopped at neither a failed signature check nor a
    failed Gatekeeper check ("check && echo" under `set -e`), waited twenty minutes after
    an export that had failed, and would have released a copy with no key for online
    subtitle search when the keychain didn't give one; it now stops at each (a fork with
    no key of its own sets `DRIFTCAST_NO_SUBTITLE_KEY=1`). `bundle-ffmpeg.sh` puts the
    new folder together beside the downloads and moves it into place whole.
- **What was added and fixed for 1.1.7 build 24** (8 December 2026): everything the review
  of 7 December had found and left alone, and its list of possible additions. Each has a
  check in the logic harness (938 checks in build 24, 841 in build 23) unless it says otherwise:
  - *Updates.* The build number, as described under "Updates, about, license": the
    comparison, the names shown, the comment in a release's notes, the record of a swap.
    The dialog's own wording and the download of a same-version build were not tried
    against a published release.
  - *Playback.* Skips are added up (the rule for where one lands is checked; the timing of
    a run of presses is not). AirPlay turned on or off under a loaded video makes the
    screen another one, with its own saved audio adjustments (delay, downmix, booster) and
    its own Convert This Video; the video played on with the other screen's until the next
    load. Two seconds after the change it is now loaded again where it is, when either
    differs (the rule is checked; the reload was not tried on a TV). "This Mac" in the
    output menus did nothing while an AirPlay TV showed the video, the output being this
    Mac's player already; it now opens the system's list of AirPlay devices, where this Mac
    is one of them. macOS gives an app no call of its own that takes a video off an AirPlay
    device; not allowing the player external playback may leave the sound on the TV, and
    was not used. Not tried on a TV, and not checked.
  - *Chromecast.* The sleep rule under "Protocol". The pretend receiver in the harness
    gained checks for the poster's hold (loaded with autoplay off, reported as starting,
    PLAY sent once when it ends), Pause during the hold, SEEK, and the heartbeat's PING.
    Still nothing here was tried on a Chromecast.
  - *Conversion.* A stream that stops ends its jobs and kills an ffmpeg that hasn't gone
    after 4 seconds (`TranscodeJob.end`; `stop` alone left one stuck on a disk that had
    stopped answering running until Driftcast quit), and removes its folder once they are
    gone. The short run that makes the init segment for a part-way start is ended when the
    start is given up, and the title card's ffmpeg is canceled with its stream. A canceled
    `FFmpeg.run` with no time limit answers its caller after 4 seconds and kills the tool,
    where the caller waited for good (checked with a shell that ignores the signal).
    Finding a job and starting one are one step (checked: four requests together for a far
    segment leave the files of one new job, which serves the next segment too; the same
    four started three jobs before).
  - *The server* answers this Mac and its networks only (the address rule and a server
    turning a caller away are checked).
  - *Names:* four-digit episode numbers, a bare number in a season's folder, an
    abbreviation's dots, as described under "Titles are read from file names".
  - *Subtitles.* More pages of OpenSubtitles results, machine translations after people's
    and marked, the search sheet's own language (the reading and the order are checked; the
    sheet is not, and the two marks are OpenSubtitles' documented `ai_translated` and
    `machine_translated`, not seen in a live answer here).
  - *Picture subtitles.* Each language of a DVD index is a subtitle of its own, and a
    track's pictures are decoded as they are read instead of all at once, as described
    under "Picture subtitles become text" and in the technical notes on subtitles.
  - *List and details* (the app builds with these; none has a harness check, and none was
    tried by hand): files dropped between two rows go in there (`ForEach.onInsert` for file
    URLs; `Library.add` took a place already). The right-click menu asked the disk about
    every selected file as it opened, on the main thread; several selected videos are now
    asked about when they are selected, away from it, and one video is asked about as
    before. While a frame is taken from the file for the details panel, its place shows a
    small spinner in the frame's shape; the film icon stays for a video with nothing to
    show. The Details window takes the name a video is given while it is open. The
    speaker icon on the playing row has the VoiceOver name "Now playing".
  - *Housekeeping.* Keyframe lists are pruned (see "Files and folders Driftcast uses"). A sound file
    with no cover (`MediaInfo.hasPicture`) no longer starts ffmpeg for a frame each time
    its row is drawn; one with a cover still shows it.
- **Left from that review:** nothing on its list. What stays untried is said above and
  under each feature: AirPlay and every Chromecast path on real devices, and the drop
  between rows by hand.
- **What was added for 1.1.3** (20 November 2026). The logic harness (659 checks then; 810 on 4 December 2026, after the fixes from a review of the whole source; 841 in 1.1.7; 938 in 1.1.7 build 24; 949 in 1.1.8 (builds 25 and 26); 679 in 1.1.4, the new ones on the built-in key's file,
  subtitle closeness and order, the search's notice and the lookup's offers and cache) covers the
  names, the orders, the time left, playlists and their saved files, missing videos, where
  later episodes go, the updater, the subtitle readers and the Chromecast messages. The rest
  was tried on screen on macOS 26.2, in a separate copy of the app driven with posted mouse
  and key events:
  - Rename from the menu, by a press held on a title, and by a click on the selected title
    and a wait; that a first click, a double-click, a click followed by a key or by moving
    off the title, open no text box.
  - ⌘ with an arrow in the title box; the arrow keys after Return; Space starting the
    selected video with nothing playing.
  - The video window opening beside the main window in the video's shape (over its lower left since 1.1.8 build 26, not yet tried that way on screen), staying in front
    after a click on the main window, keeping its shape when resized, and coming back where
    it was.
  - Files dragged in from another program onto a row of the list, onto the empty part of
    the list and onto playlists in the sidebar, given as paths and as file references;
    two earlier episodes dropped on a season of three going in ahead of them.
  - A row of the list dragged, by its title and from beside it, to a new place in the list,
    onto a playlist (it moved there) and below the playlists (a film made a playlist of its
    name); a file from another program dropped below the playlists and onto one.
  - The video window's own bar: its seven controls are there, and forward 10 seconds moved
    the clock by ten; the window moving with the main window, staying in front after clicks
    in it, and coming back from the Dock in front.
  - A playlist dragged to a new place in the sidebar; Undo and Redo of a drop and of Remove
    Missing Videos; Mute from the Playback menu; a video whose file was taken away saying
    "File not found" and offering Locate… and Remove Missing Videos.
- **Not tried for 1.1.3:** a drag from the Finder itself (a stand-in program supplied the
  files); several rows dragged at once to the sidebar; full screen from the video
  window's bar, a double-click or the green button; Space with the keyboard in the video
  window; when the bar shows and hides; Next and Previous selecting their row; an
  episode's still above the poster on screen; Locate…'s file panel; a drag of the video window by its title bar (posted events
  don't move a window on macOS 26); the Details window on screen (its view was drawn off
  screen and looked at); the time label and the details lines while casting (the wording
  is checked by the harness, and the layout was drawn off screen at two window sizes and
  looked at); anything on a Chromecast or AirPlay
  device; the subtitle search sheet's forced mark and downloads-left line, and the
  OpenSubtitles requests behind them, against the real service; Read Subtitles Again and
  the OCR progress in the bar on a real disc rip; mkvmerge and MakeMKV files (compressed
  tracks were tested with files built by the tests). Undo belongs to the main window: with
  the keyboard in the video window, ⌘Z does not reach the list.

---

## Requirements, building, license

- macOS 13 Ventura or later, Apple silicon or Intel; the Mac and the device on the same network.
- Build with Xcode 16 or later from `Driftcast.xcodeproj`; run `Scripts/bundle-ffmpeg.sh` once
  to fetch the media engine (see `SHIPPING.md` for the universal build and notarization). `Tests/run-harness.sh` runs the logic checks.
- Copyright 2026 Leech Software, Inc. GNU General Public License v3 or later (`LICENSE`);
  third-party components and trademarks in `NOTICE.md`; how to contribute in `CONTRIBUTING.md`.
