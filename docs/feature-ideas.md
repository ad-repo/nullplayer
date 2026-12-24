# Feature ideas

Start with loudness leveling (1), because it fixes a weakness in something NullPlayer already ships.
AutoPlay (4) is probably the best return for the least work.

"Today" describes the code as read on 2026-12-23; nothing here has been built or measured. Platform
ports, mobile and car features, and anything NullPlayer already has are left out.

## Build first

### 1. Proper loudness leveling

- **Today:** Volume Normalization measures RMS over only the first 30 seconds of a track, so a quiet
  intro skews it. It does nothing for streams. The final gain is capped at 1.0, so quiet tracks can't
  be boosted at full volume. Code: `Audio/AudioEngine+Output.swift`.
- **Build:** read ReplayGain tags, and use the servers' own loudness values where they exist. Add an
  album mode that keeps quiet tracks quiet.
- **Also:** a limiter that stops EQ boosts clipping, and an optional headroom setting for when
  leveling is off.

### 2. Headphone correction from AutoEQ

- **Today:** the 31-band EQ Profiles are a good fit, but there is no import.
- **Build:** start with "Import AutoEQ file…" in Equalizer Studio. Add a bundled headphone catalogue
  later.
- **Catch:** profiles resolve track, then album, then artist. Headphone correction has to stack with
  that result, not replace it.

### 3. EQ per output device

- **Today:** nothing ties EQ to an output.
- **Build:** remember a correction for each device, so headphones and speakers switch automatically.
- **Dependency:** it uses the same extra EQ layer as headphone correction (2), so design the two
  together.

### 4. AutoPlay when the queue ends

- **Today:** radio mixes are finite, and no code was found that refills the queue.
- **Build:** add "Keep Playing", which continues with Track Radio from the last song. The Plex and
  local radio builders already exist, so this is mostly wiring.

### 5. Guest DJ

- **Idea:** drop related tracks into the existing queue as it plays, chosen by same artist, same era
  or similar sound.
- **Build:** combine the same radio builders with Play Next, and mark the inserted rows. Do it after
  AutoPlay (4).

## Bigger, still worthwhile

### 6. Signal Path

- **Idea:** show every step from file to speaker, and what stops it being lossless.
- **Why here:** so much in NullPlayer can alter the sound: two EQ stages, SRS, pitch, speed, DSP and
  casting. It would also help with support questions.

### 7. Sample-rate matching

- **Today:** no device-rate control was found in the code.
- **Build:** switch the DAC to the track's rate. A strict mode has to turn off crossfade between
  tracks with different rates.

### 8. Smart playlists

- **Today:** `LibraryFilter` covers only text, artist, album, genre and year.
- **Build:** live rules on genre, year, rating, play count, last played, codec and bitrate. Start
  with the local library.

### 9. Resume long tracks

- **Today:** no saved position was found for audio.
- **Build:** remember the place in audiobooks, DJ sets and long YouTube audio.

## Small wins

- **Sleep after album:** the timer only has timed, end of track and end of queue.
- **Skip to next album:** a menu item and shortcut.
- **Transfer settings:** export and import settings and EQ profiles as one file.
- **Shareable charts:** save a year's "Best of" from the Data tab as an image.

## Later, or not at all

- **A computed path between two songs:** distinctive, but it depends on Plex's sonic analysis. Later.
- **A built-in AI playlist maker:** skip it; the MCP server already covers AI playlists.
