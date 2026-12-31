# NullPlayer: a platform for media player development

**Title:** I built an open-source Mac media player that's really a platform, and it comes with a full agent automation pipeline

I'm the developer of NullPlayer, a free, open-source macOS media player: https://github.com/ad-repo/nullplayer

**It's a platform, not just a player.** Skin engines and visualizers plug into shared, documented seams. It already runs eight skin families: Winamp 2 and 5, Windows Media Player, Sonique, AIMP, Panic's Audion faces, and two of its own. It plays local files, Plex, Jellyfin, Emby, Navidrome/Subsonic, YouTube and radio, and casts to Sonos, Chromecast, DLNA and AirPlay.

**It ships with an agent automation pipeline.** Clone the repo and your coding agent (Claude Code, Codex, Cursor) finds 63 skills, one for every subsystem. They tell it how to build, launch, drive and screenshot the app, how to fix and verify a skin, and how every change is reviewed and qualified before it merges:

- A fresh agent reviews every branch before the PR opens.
- Every finding is recorded in the PR.
- Before merge, a live UI test runs on each skin family the change touches.
- Skins are checked against the real programs (Sonique and AIMP running under Wine), not guesswork.

**It works.** 4,400+ commits in 11 months, about 70% of them co-authored by Claude. That's 294k lines of Swift and about 4,500 tests.

**The app speaks MCP too.** Any AI client can play music, search your library and switch skins in the running player.

Everything is clean-room. No Winamp, Windows Media Player, Sonique or AIMP source code was used, and the project isn't affiliated with any of them.

If you want to build a skin engine, a visualizer or a media-server integration, the pipeline is already there. Star it, try it, or open a PR.
