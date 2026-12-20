# AIMP spectrum measurement

Measures a spectrum display from a 60 fps screen recording and fits `AIMPSkinAnalyzer`'s constants
to AIMP 5.40. The method and the measured values are in
`skills/aimp-skin-guide/reference/harness.md` § *Comparing a spectrum with AIMP's*.

- `meter.py <rec.mkv>...`: distinct frames/s, bar height median / p90 / share at full height, and the
  per-column profile; with two recordings, the profiles' correlation with the first.
- `speed.py <rec.mkv>...`: rise and fall speeds over 1/6 s windows, comparable across frame rates.
- `fit_window.py <track.mp3>`: the dB window from the track's own audio, against AIMP's spread.
- `fit_profile.py <aimp rec.mkv> <track.mp3>`: the dB window against AIMP's per-column means.

`meter.py` reads lit pixels as teal (7themes' bars: green and blue over 120, red under 90). Change
`heights()` for another skin's bar colour.
