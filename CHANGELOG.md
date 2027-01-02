# What's changed in Driftcast

What is new and what was fixed in each version, newest first. Downloads and the notes for
earlier versions are on the [releases page](https://github.com/leechsoftware/driftcast/releases).

## 1.1.9 (1 January 2027)

### New

- **Text encoding** in Settings > Subtitles sets the encoding for older subtitle files, such as Windows-1250 or ISO-8859-2.
- **Text Encoding** in the subtitle menus changes it for one subtitle that looks wrong.

### Fixes

- **Subtitles in older encodings** are recognized by their text, so č, ć, š, ž and đ show correctly in Serbian, Croatian and Bosnian.
- **The crossed-out CC** no longer shows while a subtitle is on.
- **Subtitle files with no language in their name** are recognized by their text, and can come on by themselves.

## 1.1.8 (12 December 2026)

### New

- **A Play button** in the details panel starts or resumes the video. A film has it under the genres; an episode, above the show's poster.
- **Icons under the Play button** show what the video's file holds. Hover over one for details, such as "4K Ultra HD, 3840 × 2160".
  - **TV-MA, R, PG-13:** the age rating, in a gray box.
  - **4K, HD or SD:** the picture's size.
  - **HDR10, HLG or Dolby Vision:** high dynamic range.
  - **Dolby Atmos or DTS:X**, with the spatial sound icon: sound placed all around you.
  - **Dolby TrueHD, Dolby Digital Plus, Dolby Digital, DTS-HD Master Audio or DTS:** the best sound in the file.
  - **5.1 or 7.1:** surround sound.
  - **AD:** an audio description track for blind and low-vision viewers.
  - **Speech bubble:** subtitles, in the file or beside it, with a green checkmark when they were installed automatically.
- **The video window's title** names the episode and the picture's quality: "The Sopranos S4 E7 · Denial, Anger, Acceptance · 1080p".

### Changed

- **Ratings** sit under the icons.
- **The video window** first opens over the lower left of the main window, above the playback bar.
- **The main window** opens tall enough to show a film's Play button.
- **Time left** in the list reads "22m, 14s left".
- **Episode names** in the list are larger and bold.

## 1.1.7 (7 December 2026)

### Changed

- **The details panel** shows a video's picture at the top, and is wider for a video's own frame.
- **The window** widens for the wider panel and narrows again afterward.
- **Videos that start black** show a real frame in the list and the panel, short clips too.
- **Subtitle matching** tells apart discs ("CD1", "CD2"), countries ("The Office UK") and more cuts ("Final Cut", "Special Edition").
- **DVD subtitle files with several languages** list each language.
- **Picture subtitles** take far less memory while they are read.
- **Subtitle search** reads more results and lists machine translations after people's, marked MACHINE.
- **Episode names:** four-digit numbers ("One Piece - 1071"), files numbered inside a season's folder ("Season 1/01 - Pilot") and abbreviations ("S.H.I.E.L.D") are read.
- **Files dropped between two rows** land there instead of at the end of the list.
- **The details panel** shows a placeholder while a video's frame loads.
- **Skipping several times quickly** adds up to one jump.
- **Updates** reach you when a version is published again with fixes.
- **The media server** answers only this Mac and the networks it is on.

### Fixes

- **The details panel** no longer spills past the window's edge.
- **A converted video whose sound outlasts its picture** ends normally instead of with an error.
- **Videos whose first keyframes come late** play from the start.
- **A video read from a disk that dropped out** no longer ends early every time after.
- **A missing file or a sleeping network disk** no longer freezes the app when a video starts.
- **A resumed video** no longer plays a moment from its beginning first.
- **Pause on a Chromecast** holds when pressed while the poster is up.
- **A video that failed** isn't started again when the Chromecast reconnects.
- **Closing the window or updating while casting** stops the Chromecast.
- **A video paused on this Mac** lets the Mac sleep.
- **Forced-only PGS subtitles** are read instead of coming out empty.
- **DVD subtitle indexes** with accented comments open.
- **A failed subtitle download** is tried again without using another of the day's downloads.
- **A subtitle named only for the film** ("Charlotte's Web") or split over several discs isn't installed by itself.
- **Text read from picture subtitles** is in time in files that don't start at zero.
- **Music files** aren't shown or looked up as TV episodes.
- **Numbered films with a year** ("Harry Potter - 02 - Chamber of Secrets (2002)") aren't taken for episodes.
- **Shows named with hyphens** ("the-sopranos-s01e01") join the right playlist.
- **Export** reports a damaged watched list instead of saying nothing was played.
- **The list's highlight** follows the details panel to the next video.
- **"This Mac" chosen during AirPlay** opens the AirPlay list instead of doing nothing.
- **AirPlay turned on or off during a video** takes up that screen's audio settings.
- **A short sleep of the Mac** no longer drops the Chromecast connection.
- **A converter that won't stop** is ended a few seconds after its video stops.
- **Requests arriving together after a seek** no longer each start a conversion.
- **Right-clicking many selected videos** no longer waits on a slow disk.
- **The language picked in Find Subtitles Online** no longer changes the one in Settings.
- **The Details window's title** follows a Rename.
- **Smaller fixes** to the timeline, the Previous key, the captions menu, audio delay with AirPlay, sound files' pictures and old cache files.

## 1.1.6 (2 December 2026)

### New

- **Subtitles install themselves:** a new "Automatically install subtitles" setting, on by default. Subtitles found online that match your file are added and turned on in your Settings language.
- **Install Automatically** is a checkmark item in the subtitle menus.
- **"Installed automatically"** pill under the poster, with a Remove button to take them off.
- **A Settings gear** is in the main window's toolbar, by the Details button.
- **Repeat Playlist** in the Playback menu plays the list again from the top.
- **Your Chromecast is remembered** and chosen again when Driftcast starts.
- **Audio delay, downmix and volume boost** are remembered for each screen.
- **Subtitle style on Chromecast:** an outline or a dark box, in Settings > Subtitles.
- **Clear Cached Details and Pictures** in Settings > General shows how much space they take.
- **Clear…** beside Export… empties the list of videos you've watched.

### Changed

- **The subtitle menu** no longer shows "(Same Release)" after a found match.
- **"Search OpenSubtitles when the video has none"** was removed, so videos no longer pause at the start to search.
- **The OMDb key field is gone** from Settings; film ratings come from Wikidata.
- **Subtitles install by themselves only for the video you play**, so browsing the list doesn't use up the day's downloads.
- **Subtitles without release details in their name** are offered, never installed by themselves.
- **Episodes named only "S01E01"** take the show's name from their folder; double episodes and "[01]" numbering are recognized.
- **Updates** wait until you've finished watching, and must be notarized by Apple.
- **Phone, WhatsApp and Zoom recordings** aren't looked up online.
- **New Playlist** opens its name for typing wherever you start it.
- **Show in Finder** reveals the selected video.
- **The privacy notes, README and descriptions** match all of this.

### Fixes

- **Videos the TV can't play** are retried converted, but no longer when playback was stopped or the connection dropped.
- **A subtitle file you add** to a video now comes on the next time it plays, and the details panel shows the subtitle a video will start with.
- **Locate…** keeps a video's subtitle choice and Convert This Video.
- **A paused video** no longer starts playing by itself after a subtitle or audio change.
- **Resume** no longer skips a few seconds ahead.
- **Videos start sooner**, without waiting for their poster.
- **A network disk that stops answering** no longer holds up playback or freezes the details panel.
- **Films** are no longer matched to TV shows that share part of their name.
- **Damaged subtitle files** can't crash Driftcast, and accented text reads correctly.
- **Quitting while connecting to a Chromecast** closes the player on the TV.
- **Undo of a rename** updates the playing video's name.

## 1.1.5 (26 November 2026)

### Fixes

- **AirPlay works on more TVs with subtitles on.** Driftcast now tells the TV a realistic bitrate for the video instead of always asking for 20 Mbps, which fixes playback on TCL Roku TVs. Thanks to [AnanthVivekanand](https://github.com/AnanthVivekanand).

## 1.1.4 (21 November 2026)

### New

- **No OpenSubtitles key needed:** Find Subtitles Online works right away.
- **Subtitles found for you:** a video with none is looked up on OpenSubtitles by itself, and a bubble offers a likely match.
- **Add from the menu:** a found match is also in the subtitle menus, one click to add.
- **Closest subtitles first:** results are sorted by how near their name is to your file's, not by downloads.
- **CLOSE tag** on subtitles from the same kind of source as your file, which are likely in sync.
- **A yellow notice** says when nothing was made for your file, and whether the first results are close.
- **TV episodes** show their season and episode beside the search box.
- **Remove Subtitle:** takes a subtitle that isn't in sync off the video, and it isn't offered again.

### Changed

- **The key settings are gone** from Settings, the Subtitles menu and the details panel.
- **Ratings** sit at the right of the details panel, beside the year and genres.

## 1.1.3 (21 November 2026)

### New

- **Drag videos** onto a playlist to move them, or below the playlists for a new one named after the show or film.
- **Rename videos,** reorder playlists, and undo most changes with ⌘Z.
- **The video window** has its own controls, with Next, Previous and working 10-second skips, and moves with the main window.
- **While casting,** the video window shows the time left and what is being done to the video.
- **A Details window** (⌘I), and **Locate…** for a video whose file was moved.
- **Mute,** from the bar or the Playback menu.

### Changed

- **The next video always plays,** and Next and Previous select it in the list.
- **The details panel** is open at launch, with an episode's screenshot above the poster.
- **Settings** are shorter.

### Fixes

- Opening a video from the Finder while Driftcast was running quit the app.
- A playlist file that couldn't be read could be replaced by an empty one.
- Picture subtitles could crash Driftcast; their OCR is now faster and shows its progress.
- A dropped Chromecast connection now rejoins the video, and wide films fit a 1080p Chromecast.
- The Chromecast's volume now follows the TV's own.

## 1.1.2 (20 November 2026)

### New

- **Open…** (⌘O, or the folder button) adds a video to the playlist and plays it.
- **Add Videos…** (⇧⌘O, or the + button) lists videos without playing them.
- **Select All** (⌘A) works wherever the keyboard is in the main window.
- **Right-click a playlist** for New Playlist and Delete Playlist, anywhere on its row or below the list.

### Changed

- **A playlist for each season:** a show's episodes go to "Sopranos S1", "Sopranos S2", in order.
- **The watched list is out of sight,** inside Driftcast's own data; Export Watched Videos… saves it as a spreadsheet.
- **"I don't care about subtitles"** now stops captions coming on and being searched for, not only the notices.
- **No caption bar** under a video that has no captions.
- **An episode's name** has its own line in the details panel.
- **Rows show the year** in place of the review score.
- **A taller window** the first time Driftcast opens.

### Fixed

- **Videos could vanish from a playlist** with two copies of Driftcast open; only one copy runs now.
- **Saving the playlists:** saves land in order and a failed save is logged.
- **The caption bar** is no longer cut off in a short window.
- **A folder opened twice** from the Finder plays its first video.

## 1.1.1 (19 November 2026)

### New

- **A list of the videos you watch:** each video that starts playing is added to "Videos I
  have watched on Driftcast" in your Movies folder: the file's name, its cleaned name, and the
  date and time, newest first. The same list sits under it as a JSON file (`filename`,
  `title`, `played`) for anything that wants to work with it. Starting the same video again
  within 30 minutes counts as the same viewing. Turn it off in Settings > General. The list is
  in the Movies folder because an app can write there without asking; Documents, Desktop and
  Downloads each put up a permission question first.
- **Export Watched Videos…** in the File menu saves that list as a CSV spreadsheet (File,
  Title, Played) wherever you choose.
- **An error log:** when something fails, a line goes to `~/Library/Logs/Driftcast/Errors.log`
  with the time, the version, what was being done, the file, the system's reason and its
  error numbers. An alert is gone once you close it; the log is what to read, or attach to a
  report, afterwards. Help > Show Error Log shows the file in the Finder. Logged: a video
  that won't start or stops with an error, an AirPlay TV that connects but never asks for the
  video, a file that can't be moved to the Trash, a failed subtitle search or download, a
  failed update, a failed Chromecast search, a poster card that couldn't be made, and a
  watched list that can't be written.

### Fixed: deleting a file

Right-click > Delete File… could end in "Some files couldn't be deleted" when nothing was
wrong.

- **A file listed twice:** with both rows selected, the file went to the Trash for the first
  row and the second then failed, because the file was no longer there. A file is now moved
  once however many rows name it.
- **A file already deleted in the Finder:** there was nothing left to move, so the command
  failed and the row stayed in the playlist. Such a file now just leaves the playlists. A file
  on a disk that isn't connected is different: it stays listed, and the alert says why.
- Every file that can't be moved is written to the error log with the system's reason.

### Fixed: names

Version 1.1 began showing a cleaned name in place of the file name. These are the names it
got wrong.

- **Everyday words read as release tags:** words such as Extended, Proper, Limited, Internal
  and Dolby mark a release ("Heat.1995.EXTENDED.1080p"), and the name was cut at the first
  one. "Our Extended Family Christmas 2023" showed as "Our (2023)" and "A Proper Wedding" as
  "A". Such a word now ends the name only when nothing but tags follows it, so those keep
  their names and "Some.Film.Extended.Cut.1080p" is still "Some Film".
- **A year in square brackets was lost:** "Heat [1995]" showed as "Heat" with no year, because
  bracketed tags at the end of a name were removed before the year was read. The online lookup
  then searched without a year and could bring back another film of the same name.
- **Numbers before a year were read as a date:** "Fahrenheit.9.11.2004.DVDRip" and
  "Die.Hard.4.0.2007.1080p" lost their year, because two short numbers before a year looked
  like a day and a month. They count as a date now only when they can be one (4.0 can't) and
  no release tags follow the year. "Party 12.05.2023" is still a date.
- **Two years in a row:** "Wonder.Woman.1984.2020.1080p" showed as "Wonder Woman (1984)". The
  second year is when the film came out; it now reads "Wonder Woman 1984 (2020)".
- **A year followed by the name of a cut:** "Movie 2010 Directors Cut" kept the year in its
  name and was looked up without one. It is now "Movie (2010)". A cut's own word (cut,
  edition, version) has to be there, so "Project 2023 Final" keeps its name.
- **A film with "Episode" in its name:** "Star.Wars.Episode.4.A.New.Hope.1977.1080p" showed
  as "Star Wars E4", an episode of a show, with no year. "Episode 4" with no season, then more
  of the name, then a year is now a film: "Star Wars Episode 4 A New Hope (1977)".
- **A hyphenated title with a number:** "Spider-Man-2" showed as "Spider Man 2". It now reads
  "Spider-Man 2".
- **A title you corrected was shown in one place only:** after Search by Title… in the details
  panel, the corrected name appeared there but the list, the window, the Now Playing bar, the
  TV's panel and the watched list still showed the name made from the file. They all use the
  corrected title now, and the list updates at once.

### Fixed: subtitles

- **MATCH on the wrong subtitle:** a result was tagged MATCH when it came from the same release
  group and source as your file, without checking that it was for the same film. A subtitle
  for "Aliens" from the group that released your "Alien", for the extended cut when you have
  the cinema one, for a sequel, or for a whole season's pack could be tagged, listed first,
  and downloaded by the automatic search, and then run out of sync. MATCH now also needs the
  same title, the same cut and the same episode.
- **Codec names read as the release group:** in a name ending "WEB.H-264" the group was taken
  to be "264", and in "DTS-ES" to be "es", so two unrelated releases could look like one
  group's work. A group now needs letters, can't be a known tag ending, and is only read from
  a name that has release tags; "Spider-Man" on its own has no group "man". A language with a
  region after the group ("-GRP.pt-BR") is skipped like a plain language code.
- **The size slider out of place after AirPlay:** the size controls are hidden while
  AirPlaying. When AirPlay ended the slider could come back below its usual place in the
  Subtitles menu. It is put back under Smaller Subtitles.
- **A double flicker when changing the size quickly:** two quick changes could each redraw the
  subtitle on screen. Only the last one does.

### Fixed: playback and casting

- **Casting to a speaker blanked the window:** a speaker is sent the sound alone, and the
  casting window's silent copy of that stream has no picture, so the poster was replaced by a
  gray veil over black for the whole cast. The poster now stays.
- **"Finished" came late, or early:** the credits were taken from the last chapter with
  "credit" in its name. With "End Credits" followed by a "Post-Credits Scene" chapter the
  later one was used, so stopping as the credits began left the film unfinished with minutes
  to go. The first credits chapter in the second half now counts. "Credit" inside another
  word or name ("The Credit Crunch", "Accreditation") no longer counts as the credits.
- **A video window in the Dock counted as closed:** with the window minimized, pressing play
  brought it back out, and AirPlay ending paused the video as if nobody could see it. A
  minimized window is an open one now.
- **The year missing on the TV's panel:** a film found online drops its year from the TV's
  pause and seek panel because the poster card has just shown it. It was dropped with the
  card turned off too. The year stays when there is no card.
- **The casting window's silent copy:** it could present itself to macOS as what is playing,
  and so reach Now Playing and the media keys. It could also go on following a stream that
  had failed to load, and take a late answer about a replaced stream for the current one.
  All three are fixed.

### Known limits

- The poster card can't be made for a film whose sound is Dolby Digital Plus in 6.1 or 7.1
  and is passed through unchanged: ffmpeg can't write silent sound in that layout. The film
  plays without the card, and the error log says so. 7.1 in AAC, FLAC, ALAC and Opus is fine.

### Also

- The privacy policy lists the watched list and the error log among what stays on your Mac.
- British spellings in the README and code comments changed to American.
