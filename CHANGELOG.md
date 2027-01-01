# Changelog

## Unreleased

### New features

- **Balloon Mode.** **Windows ▸ Window Toys ▸ Balloon Mode** (⇧⌘B) turns every open window into a balloon with the window live on its
  front (a still picture with Reduce Motion on; a video stays blank), which floats to the top of the screen. Toss them around; double-click one and the windows come back. **Balloon
  Style** picks Latex, Foil or Hot Air, **Helium Lift** how fast they rise, and **Inflation** how high they
  float, or a different height for each. On Apple silicon MacBooks moving the Mac makes a
  breeze that blows them about in three dimensions, stronger the faster it moves (#1359).
- **Games in Marble Mode.** **⇧⌘G** drops the marbles and starts **Hoops**; again goes to **Bubble Pop**, and then to none. In Hoops you toss a marble
  through a hoop that moves after each basket; off a wall it counts double. In Bubble Pop each bubble more in the
  same toss is worth 100 more. Baskets and pops go off with sparks and big words, under an arcade scoreboard that keeps your hi-score. There is no clock. They are also under **Marble Mode ▸ Game** and in a marble's right-click menu (#1367).
- **Plexamp skins can leave their box.** Pick a **Shape** in the player's right-click menu, the Windows menu, or with the button that
  appears over the player, or step through them with ⌥⌘] and ⌥⌘[. **Unboxed** puts the skin's own objects straight on the desktop.
  **Song-shaped** draws the track's loudness round the player, and seeks. **Solid** is a thick slab with the queue on its back, and **Gatefold**
  a record sleeve that opens, folds both ways and turns in your hand, with the artist and title down its spine when shut. **Diorama** stands the player out from a board you can turn, and **Scatter** cuts it into pieces to
  put where you like, or close. One choice goes for every Plexamp skin that can take it, or give each its own (#1369).
- **Lyrics in Plexamp skins.** Skins that show lyrics now do, such as PS2 Crystal Clock, with each word lit as it is sung when the lyrics
  are timed by the word. Press the skin's **Lyrics** key to put them up; scroll to read ahead, and click a line to go to it (#1392).
- **Your library in Plexamp skins.** Skins that list albums now do, such as Wii Music Channel: the latest added, more by the artist
  playing and, on Plex, what sounds like the album playing. Skins can list artists, songs and genres too, and have library pages you go
  into and back out of, with a key or Escape. Shelves of covers slide under the wheel, a trackpad or a drag, and have scroll bars. They come from the library the browser shows; click one to open it there (#1392).
  On Plex they can go by style and mood and show artists like the one playing, and a skin can list every song. Skins show the playing album's and
  artist's own numbers and stars, and its keys rate them (#1418). Skins with a Related page, such as Hard Bop and Metronome, fill it on
  Plex: songs that sound like the one playing, and songs by its artist and similar ones, with keys to queue them (#1431). Skins that list every song or artist of a big Plex library now have them all, and a row's play count
  goes up when its song ends (#1432). With Plex, skins such as Hard Bop, Metronome and
  Contact show the artist's own picture instead of the album cover, as lists of artists now do in every skin (#1434).
- **Plexamp skins make their sounds.** Skins such as Tape and Silverline click under their keys and dials. **Skins ▸ Plexamp 5 ▸ Skin
  Sounds** turns them off (#1418).
- **Plexamp skins up to engine level 41** (Plexamp 5.1.0-beta.6) are supported; it was level 35 (#1418).
- **Names in Plexamp skins are links.** Click the artist, the title or the album in skins such as Shelf to open it in the library. Where a song lists its artists one by one (local files, Subsonic, Jellyfin, Emby), each opens their own; Plex keeps "A feat. B" as one name. Skins that name the playlist you are playing open it
  the same way, and those that show how often a song was played now know it for a server's songs. A long title that
  slides holds still while the pointer is on it. Swiping a song out of the queue now works on every skin's list and looks as it does in Plexamp (#1418).
- **A new skin with each song.** **Skins ▸ Change Skin with Each Song** changes to another of your skins, of any family,
  when a new song starts: **In Order** or **Random**. **Favorites Only** keeps it to the ones you starred. Off by default (#1364).

### Fixes and improvements

- **Window Toys.** Marble Mode, Balloon Mode and Tamagotchi Mode are together under **Windows ▸ Window Toys**, and in the player's
  right-click menu, with the one that is on ticked. ⇧⌘T now turns the player into the Tamagotchi. Right-click a marble, a balloon
  or the egg for its own menu; the player's menu is under **NullPlayer** there (#1359).
- **Winamp Modern skins:** the mute button in Quinto Black CT and GrayZ brings the sound back on the second click, where it stayed
  at 0 (#1412).
- **The skin you pick last stays.** Picking one while another was still being added or removed could bring back the wrong skin at the next
  launch, or the built-in player at once. In Audion, Sonique, AIMP, Plexamp and Windows Media Player skins (#1424).
- **The Equalizer keeps its size under a Plexamp skin.** Docked under the player, it came back as wide as the player after a
  restart (#1429).
- **Spectrum Analyzer:** the vis_classic mode moves with the music again. In 1.2.0 it showed its background and no bars (#1363).
- **Plexamp skins:** swiping to the queue is smooth on heavy skins, where Bleeding Edge drew about 4 frames a second, and pulling
  the player down no longer shows a black bar above it (#1369).
- **Dials in Plexamp skins turn the right way.** A strip, such as Contact's lens rings, follows a drag along it, where it went
  the wrong way or didn't move. A ring steps as finely as its skin asks, a click wheel turns from its keys too, and a dial that
  rates the track does.
- **Hard Bop** (Plexamp skin) no longer crashes NullPlayer in full screen, and prints its covers and titles in the cover's
  colours, where they came out nearly white (#1388).
- **Text in Plexamp skins stays on its line.** A label too long for its place is cut with "…", as in Plexamp, where NullPlayer ran it
  on below. Vice Neon's clock no longer has a stray digit under it, and its keys show their own symbols (#1387).
- **Plexamp skins you drag and play now work.** Solitaire Amp deals and moves its cards, and Vinyl's arm drops on the record where you
  let it go, or lifts off to pause. Other skins with parts to drag answer the mouse too (#1390).
- **Keys in Plexamp skins are pressed where they are drawn.** In Amp Hero and other skins that shrink or move their keys, a click
  landed on another key or on none (#1389).
- **Text in Plexamp skins sits where Plexamp puts it.** Lines are no longer rounded up to a whole point apart, and letters a skin turns or
  shrinks, as in Raygun and Haight, line up as in Plexamp.
- **Plexamp skins no longer stutter while music plays.** Starline Terminal's analyzer and blinking cursor stalled for up to a third of a
  second at a time, as the skin was taken to be standing still. Other skins with a blocky or slow display run smoothly too. A skin's scope
  now follows the music, where it stood still between ten updates a second (#1386).
- **The queue sits where Plexamp puts it.** With **Side by side** on, it stays beside the player in a tall window too where there is room, and is
  as wide as the skin asks. Amp Hero, TT Yellow and others keep it below, as they do in Plexamp. Beside the player it now scrolls in every skin; in 19, such as
  Canon, Flow and Vinyl, it stood still. The skin's backdrop is the whole window's, so Apollonian's rings and Indra's pattern are in its middle, with no seam at the queue (#1436).
- **Plexamp skins drawn as a device fit the window.** GBA SP, Nintendo DS, Silverline and Wheel were a little too big, and GBA SP was cut off at the foot. Marble keeps its
  marbled cover when you resize the window (#1436).
- **Plexamp skins are laid out more like Plexamp.** Captions no longer drift apart line by line, a skin's own margins count under the
  window's buttons, and a skin with a close key of its own no longer gets a second one. Crossbar's FLAC badge is back beside its caption.
  Shuffle and repeat are in line with the other keys in twenty-two skins, Kaleido, Tracer and Vinyl among them, where they hung over the edge, and have
  Plexamp's icons, with a dot under one that is on.
- **Long titles in Plexamp skins slide.** In many skins a title set to slide was cut with "…" and stood still. Hebrew and Arabic
  slide, and light up as they are sung, from their right (#1392).
- **Plexamp skins are drawn much closer to Plexamp.** Words stand in the middle of their boxes and in Plexamp's own faces, outlines and shadows
  fall where they should, and icons fill their keys. Keys that can do nothing, such as Next with nothing queued, are faded. Volume
  knobs turn with a drag up or down, and a sideways scroll turns a dial. A film strip, such as Contact's, slides sideways only (#1418).
- **Plexamp skins open in place.** A skin that keeps still as its window comes back, from the Dock, from hiding or from
  behind another window, now does, where it animated each time.
- **NullPlayer's other windows follow Plexamp skins.** They take the colours a skin takes from the cover, as the skin does (#1369).
- **Plexamp skins remember what you switch with their buttons.** In many skins, buttons that change the skin itself, such
  as one that shows the cover in place of the plots or picks a colour scheme, now stay as you left them after a restart
  or after wearing another skin (#1357).
- **Classic skins that leave out some of their pictures:** the balance slider is drawn like the skin's volume slider, where
  it was a plain blue bar, and the equalizer is the built-in Silver skin's, where it was a plain window whose buttons
  had no names (#1351).
- **Winamp Modern skins:** the player keeps its size across a restart at any UI Size. Above 100% it opened larger each
  time. A library page left closed stays closed, so Big Bento no longer expands at launch (#1350).
- **Media Player skins:** UI Size stays as you set it when you change to one from another kind of skin, where it fell to 100%
  for that skin and every one after it. Above 100% the player no longer opens larger, and the skin's other windows no longer
  open lower, at each launch (#1374).
- **Bento and Big Bento:** the dividers between the player, the song info and the playlist can be dragged, and
  Big Bento's song info is no longer cut off at the bottom. The song title no longer runs past its display's edge (#1349).
- **Winamp Modern skins show their own colours.** Colour themes are worked out as Winamp does it: MMD3's display is bright orange, where
  it was a dark mustard, and Winamp Modern Holiday 2005 and Quinto Black CT have their own greens, reds and yellows. Other skins
  can look different once you pick another of their colour themes. The playlist of MMD3 and the ZDL skins has the skin's own background
  too, where MMD3's was black. Minima is light blue with a navy display, where it was lilac and black (#1409).
- **Winamp Modern:** the song title is centred in its display, where it sat 5 px too far right (#1349).
- **AIMP skins:** closer to AIMP in three more places (#1404):
  - The time left has its minus sign, as in `-00:50`, in the 90 or so skins that show it and have room for it.
  - Fixed labels show while nothing plays. The side lists in J.R Black on Black and J.R ThunderStorm were only icons.
  - CYBERWAVE, Nexus, Singularity, ICS AIO and Antares keep their size. Dragging an edge only added empty space.
- **AIMP skins:** windows open and size as they should:
  - iTunes10 and 35 other skins open with room for about ten tracks. They opened too short to show one (#1377).
  - M5's Mini Player keeps its height, and shows the title once however wide it is (#1384).
  - LP's window no longer offers to grow taller, which only added empty space. It still gets wider, as in AIMP (#1382).
- **AIMP skins:**
  - Clocks stay inside their frames. Clocks in Luminescence, Kvadro, Magmatic 2 and Andro AIO ran off to the right of theirs (#1383).
  - Luminescence's playlist panel is filled in; it had a see-through square (#1383).
  - J.R ThunderStorm's right edge is whole. It had two gaps beside the playlist (#1380).
  - JD_Vifaru opens. One oversized picture kept the whole skin from loading (#1381).
  - The playing title is no longer written over other text in skins that ask for none there, such as Pandemic AIO
    Simple's header (#1385).
  - Text on a menu button opens the button's menu: Open, Edit, Options, View and Help in J.R Black on Black, and the
    equalizer presets in many others. A click on the text moved the window, or opened Finder on View (#1379).
- **AIMP skins:** labels and pages stay in their places (#1352):
  - A label too long for its box ends in "..." as it does in AIMP. It ran over what was beside it, such as the
    last frequencies of Groover's equalizer.
  - Groover's pages fill the window beside its sidebar. Now playing and the playlist were pushed to the right,
    behind a wide blank strip. In Red Bias the cover sits beside the track info, as in AIMP.
  - A window keeps the size you gave it when you turn to another page, and stays maximized. Groover's window
    jumped to a different size on each page.
  - Red House's playlist sits right under the deck. A blank strip as tall as the cover split them while a cover showed.
- **A Plexamp skin that can't be loaded says why.** Picking one that needs a newer Plexamp engine than NullPlayer
  supports, or that is damaged, showed the default skin with no reason given (#1392).
- **Player keys in Winamp Modern and Windows Media Player skins.** **B** and **Z** skip to the next and previous
  song there as in every other skin, and **Space**, **X**, **C**, **V**, **Return**, **S**, **R**, **L**, **E** and **P** work
  too. A skin's own keys, and those of a film or visualization it shows, still come first. In a Windows Media Player
  skin **Space** and **Return** no longer press the control you clicked last, only one you reached with **Tab** (#1360).
- **Next and Previous skip a film playing in NullPlayer 10 seconds in Windows Media Player skins**, as in Classic and
  Winamp Modern skins. The skin's buttons, and **B** and **Z**, started another song behind the film (#1360).
- **The keys work right after changing skins.** Changing to a Winamp Modern skin from another one, to an AIMP skin with
  the playlist, library or equalizer open, or to a Windows Media Player skin with the playlist or equalizer open, left
  the player's keys dead until you clicked the player (#1360).

## 1.2.0

### New features

- **Intel build.** `NullPlayer-Intel.dmg` is a separate download for Intel Macs, with its own versioned copy. It is **experimental**: please report problems at https://github.com/ad-repo/nullplayer/issues (related request: #463). The Apple Silicon `NullPlayer.dmg` keeps its name and stays Apple Silicon only. The update check offers each Mac its own DMG.
- **A CD for missing album art.** In the library's Flow, Tiles and album screens, an item with no art shows
  a plain CD in place of a flat square that was hard to see on light skins. **Libraries ▸ Missing Album
  Art ▸ Choose Image...** uses a picture of your own, and **Default CD** goes back (#1263).
- **Phone Remote.** **nullPlayer ▸ Phone Remote ▸ Allow Phone Remote** shows a QR code; scan it and the phone's
  browser controls the player, with no app to install: play, seek, volume, shuffle, repeat, the sleep timer, the
  queue, and search over every connected source. Off by default, and only for paired phones. The connection
  isn't encrypted, so use it on a network you trust (#1273).
- **Tooltips in Classic skins.** Rest the pointer on a button or slider of the main window, equalizer or playlist to see what
  it is, with its key where it has one, such as "Stop (V)", and a slider's value, such as "Volume: 60%". Handy in the
  skins that draw their buttons as something else (#1314).
- **Marble Mode.** **Windows ▸ Marble Mode** turns every open window into a glass marble showing that window, which
  drops to the bottom of the screen. Toss them around; double-click one and the windows come back where they
  were. **When Idle** does it by itself after NullPlayer has been left alone for a while (off by default), **Marble
  Style** picks Glass, Cat's-Eye, Steel or Galaxy, and **Marble Size** Small, Medium or Large. On Apple silicon
  MacBooks they roll as you tilt the Mac. The Dock stops them, and lifts them when it slides in (#1281).
- **Open Playlist in every skin.** Right-click a playlist window for **Open Playlist**: the playlists of the
  source your library is on. Choosing one replaces the queue and plays it (#1255).
- **Tamagotchi Mode.** **Windows ▸ Tamagotchi Mode**: the player turns into an egg with a virtual pet that eats what
  you listen to, grows up, and dies of neglect. Add your own pets in the Codex pet format (#1286).
- **Windowshade mode for Classic skins.** The roll-up button in the title bar, or a double-click on the title bar, rolls
  the main window, equalizer or playlist up into the skin's own thin strip, and the same again rolls it back down. The
  strips keep the clock, play buttons, seek bar, volume, balance and the current song. Docked windows follow, and the
  windows come back rolled up after a restart (#1310).
- **YouTube channels as cards.** The library's Flow and Tiles views now work with **Source: YouTube**: each channel
  is a card with its picture, and opening one shows its videos as cards with their whole 16:9 thumbnails, in
  Channels and in Search. A card shows a spinner, and how far it has got, while its video downloads (#1280).

### Fixes and improvements

- **Spectrum Analyzer vis_classic passes Metal validation.** Its frame is copied into the window's drawable, which the
  analyzer's layer now allows while vis_classic is the mode; the other modes keep their write-only layer. This applies
  to the embedded and windowed Spectrum Analyzer in every skin family that shows it, on Apple silicon and Intel. No
  visible fault is known on Apple silicon, where the Metal debug layer reported the copy repeatedly; the Intel build
  aborted under the debug layer (found with the Intel DMG work, #463).
- **Visualizations in a virtual machine.** With no graphics acceleration, as in VMware, the Visualizations
  window was black. ProjectM, Geiss, Tripex, AVS, Goom, Corona and Smear now draw there at a reduced
  size; NullPlayer-Fractal and NullPlayer-Fluid say they need a graphics processor (#1282).
- **Radio song titles.** The song a station is playing now shows in every kind of skin, in the compact player
  and in Control Center. Only Classic and Original showed it (#1262).
- **Classic skins:** no more thin lines in the playlist's title bar and borders, between its selected rows, or in
  the title bar of the library's small player. They showed at most UI Sizes, above all on Retina and 4K displays (#1305).
- **Plexamp skins:**
  - Backgrounds, analyzers and scopes that stayed blank or flat now draw, as in Paul's Appleish Skin, Starline
    Terminal, Lucid, Ocarina Songbook and Ice Cube (#1308, #1309).
  - The cover follows the track in skins that draw it with an effect. It could stay on an earlier track's (#1311).
  - The seek bar and volume have their round handle, as in Plexamp (#1307).
  - Blades 360 has its silver buttons and bright green rows (#1307).
  - Zooming, going full screen and resizing are smooth, and heavy skins such as Crossbar run about twice as
    fast in a large window (#1342).
  - Glows, reflections and queue covers that were missing or cut off now show, as in Synthwave, LP, Cutout and
    Shelf (#1342).
  - A playing file with no art of its own shows the cover found online, as the library's background does (#1343).
  - A skin's track-change effect, such as nu-metal's Genie, starts from the last cover, not from black, and no
    longer plays between tracks that share a cover (#1344).
- **ClassicPro (cPro) skins:**
  - The bars between the library and the playlist, and between the playlist and the view above it, can be
    dragged. Dragging one did nothing (#1264).
  - The playlist's search shows its results above the player. They opened behind it with **Always On Top**
    on, and searching a long playlist stopped the app for seconds (#1265).
  - The Browser tab opens NullPlayer's search page, not the engine's old home page, whose address now
    leads to advertising (#1261).
  - Importing the ClassicPro engine says when it is installed (#1267).
  - cPro Satin Carbon's song title and artist take the size, font and colour the skin gives them (#1266).
  - The library and playlist no longer cover the frame around them, which showed most on Plasticine (#1260).
- **Winamp Modern skins, ClassicPro included:** Shift-click selects a range of tracks in the playlist and ⌘-click adds
  or removes one. Delete removes every selected track, where it removed only one (#1290).
- **Winamp Modern skins:** text that states no size of its own draws at Winamp's size, where it was too
  small, and text at the top of its box sits at Winamp's height, where it was 1 to 3 px too high (#1266).
- **Winamp Modern skins:**
  - The settings pages of Bento, Big Bento and Winamp Modern open, and their menu lists every page. Bento's showed
    stacked-up entries and an empty page (#1345).
  - In 16 older skins the song title shows the volume as you change it, and in seven of them, such as Airtel
    Hello Tunes and MerryChristmas, the button that opens the equalizer drawer works (#1345).
- **AVS and Geiss visualizations:** AVS presets that use Color Map show their right colors, and Geiss draws the left
  and right channels as smooth, separate waves (#1345).
- **Mouse wheel volume in every kind of skin.** The wheel over the player window changes the volume, as it does in
  Classic and AIMP skins. Over a list it still scrolls the list (#1336).
- **Winamp Modern skins:** a long playlist no longer makes the skin slow to respond. Skins with a playlist or
  its total time in view went through every track several times a second (#1335).
- **Winamp Modern skins:** curly apostrophes and quotes, long dashes and letters such as ø show in titles drawn in the
  skin's own font. They were left out, so "Don’t" read "DON T" (#1333).
- **AIMP skins:**
  - CyberLink PowerPlayer keeps its title bar, keys and Mini Player. They vanished when its look was changed, and its
    Mini Player was a blank white box. Its playlist manager key, and other skins', no longer hides a playlist
    in the main window (#1299).
  - Older skins (`.acs3`) have their own Mini Player, with the strip above it where the skin has one. Text in
    fonts such as Trebuchet MS takes AIMP's size, so Desktop Player's display no longer runs off its edge (#1301).
  - GrooveM2's Mini Player shows its cover and keys, and its settings window opens tall enough for its last
    check boxes (#1303).
- **AIMP skins:** skins with large stretched pictures draw their windows in less time. CYBERWAVE, whose spectrum
  bars could move at a low frame rate, takes about half as long a frame (#1295).
- **AIMP skins:** double-click a tempo, pitch, reverb or other effect slider to put it back to normal, on every
  skin (#1299).
- **AIMP skins:** more windows can be made taller, and the edge to drag is easier to find (#1296):
  - Most AIMP 2 skins (`.acs`), about 100 of them, such as Black Lineage 3 and Breeze, now resize from the
    bottom edge. They were stuck at one height. A skin that turns resizing off still doesn't resize.
  - On a skin with a soft shadow, such as Black Glass v3.1, the shadow next to the edge resizes the window
    too, where dragging it moved the window. The resize cursor shows wherever a drag resizes;
    at times it didn't.
- **AIMP 2 skins (`.acs`):**
  - The arrows that scroll the playlist tabs are drawn, and work. Many skins had none, and Black Lineage 3 showed
    an orange box in their place (#1298).
  - The Mini Player's level meters show their unlit part. Breeze's had a solid red box there (#1297).
- **Compact Mode and Compact Window (Original skins):** the library's Flow and Tiles covers no longer draw over
  the playlist (#1285).
- **Compact Window (Original and Metal skins):** a softer, pill-shaped look, with a rounder window, tabs,
  displays and sliders. Compact Mode looks as it did (#1293).
- **Hide Title Bars (Original and Metal skins):** the library and Compact Window follow it at once. They kept
  their old layout until something else redrew them (#1293).
- **Classic skins without their own digits or letters.** The clock, bitrate and kHz are the right way up. They were
  upside down on skins such as Dirtbike (#1317).
- **Classic skins without their own equalizer, main window or buttons.** The equalizer's title bar is at the top, its
  text is the right way up, and each frequency is written under its slider. The main window's title bar strip is at
  the top too, and the Eject symbol is the right way up (#1317).
- **The library's Folders tab shows covers.** A folder shows its own, else that of the first folder inside it that
  has one, in Flow, Tiles and the list (#1259).
- **Saving playlists to a server:** two saved at almost the same time both show in the list at once. The first could
  hide the second (#1255).
- **The library's Flow screen:** the reflections are strongest next to the covers and fade away from them. They
  faded the other way round.
- **Oversized Classic skins.** A skin whose main window picture is larger than the window, such as Pioneer Wood,
  lines up with its buttons. The whole picture was squeezed into the window (#1313).
- **Classic skins with 16-bit pictures.** Skins such as Matrix_Neo and Butterfingers show their own background.
  The main window was plain dark (#1316).
- **Plexamp skins that move to the music:** the visualizer in Prism 2005 and others glides with the bass instead of
  jumping ten times a second (#1312).

## 1.1.1

### Fixes

- **NullPlayer no longer crashes at launch on Winamp Modern skins with a visualizer in the player.** 1.1.0
  crashed while loading such a skin, cPro Winamp3000 for one, and since it reopens your last skin it
  crashed again at every start (#1274).

## 1.1.0

### New features

#### Skins

- **Search Skins.** **Skins ▸ Search Skins...** opens one window over every skin family, searchable by
  name and narrowed to one family from a menu, each skin with a preview. Clicking a skin on **This Mac**
  applies it, switching family first if another is on screen. **nullplayer.fyi** lists the site's certified
  skins of every family but Classic, and **Webamp Classic** searches the Webamp Skin Museum's Classic skins
  (about 106,000): clicking one not installed downloads it, checks it is the file the museum lists, and
  applies it. A preview is a snapshot of the player, else the site's thumbnail, else, for most families, the
  skin drawn without applying it (#1198, #1207, #1256).
- **Favorite skins.** **Skins ▸ Favorites** holds the skins you star, of every family. **⌘D** adds or
  removes the skin on screen, and **⇧⌘]** and **⇧⌘[** step through the favorites, switching family where
  needed. In Search Skins, the star on an installed skin does the same, and **Favorites** lists only those (#1228).
- **NullPlayer's windows match metal skins.** Beside a metal Winamp Modern, Windows Media Player,
  Audion, Sonique or AIMP skin, the library, equalizer, Equalizer Studio, lyrics and other NullPlayer
  windows wear brushed metal like its face:
  steel, aluminum, gunmetal, black, brass or bronze, the finishes the Original-Metal skins use.
- **Plexamp 5 skins.** **Skins ▸ Plexamp 5** wears Plexamp 5's skins, a
  `.plexampskin` bundle or a bare `skin.json`, including every skin that ships with Plexamp, laid out
  as Plexamp's desktop player draws them (known per-skin differences are tracked in `tasks/PLEXAMP_TASKS.md`): 960×640 with the skin's own queue beside the player, dark
  unless **Light Theme** is on. Its queue shows the playing track and up to 30 either side (the **Playlist Editor** shows them all), and takes the playlist menu, swipes and drags; ratings, casting,
  Skin Settings, UI Size and VoiceOver work with it, a skin's down arrow opens and closes the library, its album and artist keys open the library there, and it draws its frames on a thread of its own. A skin made only
  for a tall window gets one, and the log says what a skin with missing files or broken shaders draws without (#1253).

#### Playback

- **Cast to other Plex players.** **Output ▸ Plex Players** plays the queue on another Plex player on the
  network, such as Plexamp or Caldera. The player gets the songs from the Plex server itself, and
  NullPlayer stays its remote control: play, pause, next, previous, seek and volume. Songs that aren't on
  a Plex server are passed over, and the player goes on playing when NullPlayer quits. From the CLI:
  `--cast "<player>" --cast-type plex`. (#1269, thanks @tmichelbrink)
- **Shuffle by Album.** **Shuffle ▸ Shuffle by Album**, in the right-click and Playback menus: whole albums
  play in random order, each from its first song to its last. It works with every skin's Shuffle button.
  **Shuffle** is now a submenu; **Shuffle ▸ Shuffle** switches it on and off (#1241).
- **Next Album and Previous Album.** In the same **Shuffle** submenu, with **⌥⌘B** and **⌥⌘Z** in every
  skin (#1241).
- **A cue sheet's song ends where the sheet says.** With songs moved or removed, shuffled, or under Repeat,
  a song played on through the rest of its file before the next one started. The time shown no longer falls
  a little further behind the audio with each song of a sheet played in order (#1241).
- **Volume normalization is kept after an early seek.** Seeking in the first moments of a song could leave
  it at its original loudness (#1241).

#### Classic skins and Audion faces

- **Drag the player to any size.** Drag a classic skin's bottom-right corner, or ⌥-drag an
  Audion face (or drag the resize grip at its bottom-right edge), to scale the player anywhere from
  50% to 300%, aspect kept; the docked windows follow. It snaps to a UI Size step within 2% of it,
  and a size between steps shows in **UI Size** as **Custom (N%)**. Remember State restores it (#1141).
- **Smooth Pixel Art.** **UI Size ▸ Smooth Pixel Art** (off by default) draws a classic skin's
  or Audion face's artwork through xBR pixel-art scaling, so diagonals and curves stay clean at large
  and in-between sizes instead of turning blocky. The classic marquee title is smoothed too; Audion
  text labels are unchanged (#1141).

### Fixes and improvements

- **BPM detection builds from source.** aubio's tempo code (0.4.9) is compiled into NullPlayer, so a
  source build no longer needs `brew install aubio`, and the app links for Intel Macs (#1060, M82). The
  bundle no longer carries libsndfile, FLAC, Opus, LAME or mpg123, which only aubio used. The app
  now builds for x86_64 (Intel), tested under Rosetta only.
- **Smaller app and download.** The app bundle carries only the code its own architecture runs. The
  video, MilkDrop, Ogg and Vorbis libraries no longer bring their unused Intel half to Apple Silicon.

#### Casting

- **Each song of a `.cue` sheet casts its own part of the file.** Every song played the file from its
  start, so they all sounded like the first one; and the sheet's last song was listed as long as the whole
  file (#1249).
- **A cast passes over a song it can't play** and says so: a file that is gone, a format Sonos refuses, or
  a video on a speaker. The song shown is the one you hear. Before, a missing file on Sonos ran the clock in
  silence for up to 30 seconds and could stop the queue there (#1249).
- **Opus files cast to Sonos.** Sonos can't play Opus, so a local `.opus` file is converted to FLAC as it is
  cast; before, the cast failed with "SOAP error 500". A song the server says is
  Opus is passed over, with a message (#1271).
- **The command line exits when a cast ends**: after the last song, or when it is stopped at the speaker or TV.
  It used to stay open until you pressed `q`. `--repeat-all` now repeats a cast too (#349).
- **Fixed: a failed cast after Skip 10 tracks showed the wrong track.** The queue goes back to the song you
  hear.

#### Skins

- **Fixed: Classic always stacks main window, EQ, playlist.** Switching to Classic from another family
  left the playlist under the main window with the EQ below it, and an EQ turned on while the playlist
  was open opened under the playlist, splitting skins whose art runs across all three windows. The EQ
  now opens directly under the main window and moves the playlist down (#1207).
- **Fixed: the playlist opens at each skin family's own size after a family switch.** It kept the
  size it had in the family before, so an `Aqua_x1` playlist came back from Classic or Original at
  344x145 instead of 275x116. A playlist resized in Classic or Original keeps that size within the
  family. Switching into a `.wal` skin from another family also lays out the skin's own windows as
  launch does; they had opened at the screen's left edge (#1212).

#### Playback

- **Fixed: Plex counts a song once.** Every song played from Plex added two plays on the server: one the
  server counts itself about halfway through, and one NullPlayer sent at 90%. Plays already counted
  twice stay as they are (#1235).
- **Fixed: streams no longer crash the app when Playback Speed isn't 1.0×.** At 1.25× or faster the app
  quit as soon as a server track or radio station started playing; nearer 1.0× it could quit later (#1177).

#### Library

- **Fixed: the library reopens on Plex.** Quit with the library open on Plex, it usually came back on Local Files
  and stayed there on later launches. It now stays on Plex and says it is loading while Plex connects. A server that
  can't be reached, or a Plex login that can't be read, no longer changes the saved source, and the library goes back
  to Plex once the account is linked again (#1232).
- **Fixed: a Plex server that is off shows an error in the library.** The library connected to it again and again,
  many times a second, and only ever said it was loading. **F5** now tries again, also when the server answered but could
  not list its libraries, and lists the account's servers when the launch could not (#1232).
- **Added: Refresh Plex Servers in the library's source menu,** shown when a Plex account is linked but its servers
  could not be listed, as after a launch without a network (#1232).
- **Fixed: an Emby server that is off no longer keeps the library connecting.** With the library on Emby it connected
  again after every failure, thousands of times a second when the server refused it. It now shows the error (#1232).

#### UI Size

- **Changed: UI Size below 100% shrinks only the skin.** With a Modern (`.wal`), Media Player, Audion,
  Sonique or AIMP skin, sizes below 100% shrink the player and the skin's own windows, and NullPlayer's
  playlist, library and visualization windows stay at 100%, in the skin's frame or their own. A
  playlist, library or equalizer window that comes with the skin is the skin's, and shrinks.
  Above 100% everything scales, as before. Classic, Original and the cube scale everything at every size (#1153).
- **Fixed: the library keeps a usable size when UI Size changes.** Its smallest size now follows UI Size, so
  its tabs and buttons no longer run into each other. Going to another size and back gives it the width and
  height it had, and a library closed during the change, or never opened, opens at the new size. Beside a
  `.wal`, `.wmz`, Audion, Sonique or AIMP skin it scales its own height instead of taking the player's (#1200).
- **Fixed: every NullPlayer window's smallest size follows UI Size.** The spectrum analyzer, Cava, waveform, VU
  meter and the other windows went back to the smallest size they have at 100%, so at a larger UI Size they
  could be dragged too small. The Visualizations window now follows UI Size as the library does. At 300% the
  library's smallest height is no more than the screen's, and a window saved on a taller display reopens with
  its title bar on the screen.

#### PeppyMeter

- **Fixed: the needle's base no longer shows under the meter.** In a window of another shape than the meter,
  Rainbow, Orange, Blue, Black White, White Red, Red and Tube drew the bottom of the needle in the bar
  below the picture, and Vertical Circular drew its needles in the bars beside it (#1156).
- **Fixed: Relax and Fantasy show both channels.** Relax drew its left bar on top of the right one, and
  Fantasy drew its right bar past the picture's edge (#1156).

#### Classic skins

- **Fixed: no more boxes behind text in classic skins.** A skin's title font carries the background of the
  main window's display. Where NullPlayer draws its text on another colour, that showed as a box: behind the
  library's labels, Compact Mode's bars, the Equalizer Studio's profile name and buttons, and the titles of the
  library, visualizers and other windows a skin has no artwork for. Only the letters are drawn now, in one of
  the skin's playlist colours where the font's own would be hard to read. A visibly patterned font background,
  as in Refurbished Hitachi Stereo, stays (#1199).
- **Fixed: the library's selected tab and source name were black on black in classic skins with a red font**,
  such as B&O Beocenter, and gray or in a gray box in many others. They are white now, or a playlist colour
  where white can't be read; with a patterned font they are in the font's own colour (#1199).
- **Fixed: garbled window titles in classic skins such as Winamp5 Classified, Onkyo Integra and Technics SL1200.**
  The titles of the Library, Visualizations, Waveform and other windows are cut from the skin's own letters where
  it has them, not where Winamp's default skin does, and no longer lose their top row. Where those are too faint to
  read, as in Onkyo Integra and Technics SL1200, the titles are in the skin's marquee font. The letters of both
  stay inside the title bar at large UI Sizes, and the default skin's M and W lose a stray stroke (#1226).

#### AIMP skins

- **Your playlists in the skin's playlist tabs.** A skin with playlist tabs lists the playlists of the source the
  library is on. Double-click one to play it: it replaces the queue. The skin's "Playlists list" key lists them all
  in a menu (#1240).

**Fixed: spectrum and visualization**

- Spectrums whose peak picture is one solid block (ZiX v3.6) move again under a thin peak line, and a
  spectrum set to hang from its top is drawn that way, a mirrored reflection (#1220).
- The visualization screen's arrows step through every effect, the skin's own keys stay visible over a
  running effect, and its menu says **Off** and lists the effects once (#1220).
- Right-clicking a spectrum or level meter opens NullPlayer's menu, not the visualization screen's, which
  changed nothing there (#1220).
- A tabbed equalizer window stretches on its visualization tab, as in AIMP (ZiX v3.6) (#1220).

**Changed**

- A skin with an equalizer of its own (ZEN, WebPlayer) uses it: NullPlayer's Equalizer window no longer
  opens beside it from the menu, the E key, a skin switch or a restored session (#1222).
- **Show Track Details**, in the skin playlist's right-click menu: turn it off for one-line rows without
  the track number, second line and rating. Applies to every AIMP skin and is remembered (#1175).
- **AIMP 2 skins have their Mini Player.** Minimize shows it in the deck's place, and its restore key
  brings the deck back (#1170).
- **AIMP 2 version 2 skins (Azenis 2) resize** from the deck's bottom edge; the playlist takes the room (#1170).
- A Mini Player opens where the deck stood, not in the screen's corner (#1163).
- A stopped deck shows no track, file details, cover art, waveform or seek thumb, as in AIMP (#1144).
- AIMP's own converted copies of older skins are refused, with a message to import the original (#1146).

**Fixed: playlist**

- AIMP 2: each row shows five rating stars, not a run of them (Aorn AIO) (#1169).
- AIMP 2: the detached playlist's close and menu keys no longer float over the player (Aorn AIO) (#1169).
- AIMP 2: the playlist tab is inset and its caption centred (#1169).
- AIMP 2: the list has its own background colour; the selection colour is only on the selected row (Azenis 2) (#1170).

**Fixed: windows and Mini Player**

- Mizizi Twiga V3's playlist no longer covers its player: the transport keys, volume and equalizer show above it (#1224).
- Soot's player can be made narrow again once it is wide (#1205).
- Soot's wide player: **Library Browser** is ticked while the player shows the library, and turns it on and
  off instead of opening a second library window. Office2016, Toloka and Luminescence AIO: it now shows and hides
  theirs (#1201).
- The deck no longer jumps when clicked or dragged in skins whose shadow changes with focus (Analogue) (#1161).
- A Mini Player can be resized where its skin allows it (Analogue, AimpModern) (#1161).
- AimpModern's Mini Player opens at its own size, not stretched (#1157).
- A Mini Player's restore key brings the deck back instead of minimizing everything (7themes) (#1146).
- Windows docked to the deck's right follow its edge when it changes width (Himera) (#1146).
- Euphoria Lux Compact opens at full width, with its running line and time (#1146).
- Soot's settings window opens at full height with every section, and its sliders show their values (#1146).

**Fixed: controls**

- Page tabs are drawn and switch pages (Bliss_AIO) (#1159).
- AndroEvolution's playlist and file-info panes are on the correct sides, and the open pane's key lights blue (#1168).
- Key captions use the skin's font for hovered, pressed and turned-off keys (7themes' open tab) (#1168).
- The seek bar's fill reaches the thumb with no gap (AndroEvolution) (#1168).
- Search boxes: text starts clear of the icon (A4 Negative) (#1151), the hint shows in a theme colour
  (Bliss_AIO) (#1144), and a box without a picture gets its fill colour (Equinox) (#1159).
- DEFIX Hi-End: the colour picker picks the colour under the pointer (#1144), and its swatches show
  their colours (#1159).

**Fixed: drawing**

- Golden Lady's cover art and visualization show while a track is loaded (#1144).
- AIMP 3 skins' cover art has its gloss and frame (Ayon Player Black) (#1144).
- AIMPshield's material plates are drawn (#1144).
- Running lines fade at their ends where the skin asks for it (#1144).
- Tiled pictures tile instead of stretching (Trident 4) (#1146).
- M5's top row has no empty space between the title and volume (#1168).
- Analogue's About window shows no stray black text (#1161).
- Level meters move with the music in AIMP 2 and 3 skins (Gentator v1.0), and bar meters light as far as the
  level, from the side the skin sets, instead of all or nothing, in every AIMP skin (220V AIO, CYBERWAVE). AIMP
  skins' meters no longer run hot: they read the level as AIMP does, and swing with each beat (#1238).
- AIMP 3 skins' keys and switches are clicked where the skin says, as in AIMP: Gentator v1.0's, NVIDIA's and
  GREEX v2.0's transport keys no longer mute the player (#1242).

#### Sound Effects

- **Changed: a window for each sound effect.** **Playback ▸ Effects ▸ DSP ▸ Echo…, Reverb…, Flanger…,
  Chorus…** each open a small window with an On switch and a row per setting — type a value, step it,
  or drag a slider over the whole range — in place of the menu's fixed steps. Each window has
  built-in presets and your own: Save… keeps the values shown under a name, Delete removes one.
  With Save State on Quit enabled, the windows open at quit reopen in place, in every skin family;
  with it disabled, they are neither saved nor restored (#1167).
- **Changed: the MCP `eq` tool is now `effects`** and also sets echo, reverb, flanger and chorus
  (`effects {effect:"reverb", mix:40}`); clients calling `eq` still reach it (#1167).

#### Local Library

- **Playlists from Windows players load.** A relative entry written with backslashes
  (`sub\track.m4a`) resolves, and a playlist saved as Windows-1252 loads its entries instead of being
  refused; one that cannot be read at all says so. A missing entry's notice names the entry, not the
  playlist file (#1147).
- **An album whose album artist contains "|" lists its tracks and shows its art** (#1147).
- **Manage Watch Folders counts a folder under `/private/tmp` or `/private/var`**, which showed
  "0 items", and Remove Orphaned Entries no longer counts its rows as orphans (#1147).
- **A watch folder removed during a scan gets nothing back:** a video already being read is not
  stored, and a cue album in it is not split on disk (#1147).
- **Starting a local radio station during a library scan no longer stalls the window**; its queue is
  built off the main thread (#1147).
- **A movie poster lookup keeps a title with "&" whole** (#1147).
- A file reached through a symbolic link inside a watch folder is not imported, by decision (#1147).

#### Playlist

- **A large Plex queue is ready sooner after launch.** The restored tracks are looked up 100 at a
  time instead of one by one (7,641 tracks: about 9 seconds, was 34), and the playlist no longer
  loses its selection or jumps back to the top when the lookup finishes, for every server. A server
  that does not answer no longer holds up the others' tracks (#1158).
- **Playing a restored track from a Plex server other than the selected one** works when that
  server's preferred address does not answer but another, such as its remote one, does (#1158).

#### Audion faces

- **A face's text in the font its author shipped sits where Audion put it.** Display's two text
  lines were 2–3 pixels too high and drawn solid; they now line up with the readout above them as
  separate dots, as in Audion. Lines in the other 22 faces that ship a font move a few pixels to
  match too (#1155).

## 1.0.0

### AIMP skins

- **New: AIMP skins.** NullPlayer opens AIMP 3, 4 and 5 skins (`.acs5`, `.acs4`, `.acs3`) and AIMP
  2's (`.acs`), drawn from the skin with its own scripts running: the deck, playlist, equalizer and
  library windows play, seek, set the volume and the EQ through NullPlayer, and dock and resize as
  AIMP 5.40 does. Their Record key records whatever NullPlayer plays, with the EQ and effects, to
  MP3, AAC, FLAC or Apple Lossless, with an optional cassette effect (**Recording** in the player menu;
  needs macOS 14.2 and ffmpeg). Right-click ▸ **About This Skin…** shows the skin author's credits and
  preview (#1110). Install and pick them from **Skins ▸ AIMP** (#1026).

### Sound Effects

- **New: Echo, Reverb, Flanger and Chorus, in one Effects menu.** **Playback ▸ Effects ▸ DSP** turns each
  on and sets its Mix and its own settings; **Playback ▸ Effects** gathers what shapes the sound beside them: EQ
  Profiles, SRS, Reference Tuning, Playback Speed and Volume Normalization (Reference Tuning used to
  be in Playback ▸ Options). The player's right-click menu has the same Effects item in every skin
  family. The effects play on local files and streams, are off until turned on, and are remembered (#1001, #1108).

### Lyrics

- **New: a Lyrics window.** **Windows ▸ Lyrics** shows the playing track's lyrics in every skin
  family, docked with the other windows. It finds them on the track's server (Jellyfin,
  Navidrome/Subsonic, Emby, and Plex's LyricFind lyrics with Plex Pass), in a `.lrc` beside the
  file, or in the file's tags. Timed lyrics follow the music, the sung line bright and centred, word
  by word where the file has word timings. Right-click for **Search Online (LRCLIB)**, off until
  turned on, and **Save Lyrics to File**, which never replaces an existing `.lrc`. Big Bento
  Modern's lyrics buttons and an AIMP skin's lyrics key open it, and an AIMP skin's own lyrics
  displays show the lyrics too (#1084, #1088).

### Visualizations

- **New: NullPlayer-Fluid, an acrylic-pour visualizer.** Every few seconds, on the beat, a pour of
  paint spreads into rings of colour; the canvas slowly tilts and draws them into ribbons, and cells
  open with lacy rims. Pick a glossy plastic, mercury or aluminum finish, one of seven palettes
  (change any of their colours) and an Intensity from Subtle to Wild, all in the Fluid Settings
  panel. It plays in the Visualizations window, a `.wal` skin's visualization box, a `.wmz` or
  Sonique effects area, and on the Viz Cube.

- **Both cubes follow UI Size.** cPro-Cube and the Viz Cube no longer have a Size menu of their own:
  UI Size sizes them (400 points at 100%, cut to fit the screen) (#1029).

- **The cPro-Cube menu reads like every other skin family's.** **Skins ▸ cPro-Cube** now has Get
  More Skins, Open Skins Folder and Group Skins Alphabetically, with each face's skins grouped A–Z.
  The check marks each face's skin instead of the face in front (#1036).

- **AVS plays FyrewurX, so "justin - fireworks kaliadascope mk 2" draws its fireworks.** The preset
  used to show only black, and "justin - steve likes it" now has its FyrewurX too. The effect is
  oops (Jimmy Cassis)'s port from foo_vis_avs (#974).

### Internet Radio

- **New: HLS (`.m3u8`) stations.** A station whose address is an HLS playlist now plays, with the EQ,
  visualizations and output device of any other stream: NullPlayer picks the best-quality variant,
  follows the live playlist and reads song titles from the stream. MPEG-TS, packed AAC/MP3 and
  fMP4 (CMAF) AAC segments play, AES-128 encrypted streams included; FairPlay-protected (SAMPLE-AES)
  streams cannot. A `.m3u` station address that starts with
  `#EXTM3U` now plays its first stream instead of failing (#1126).
- **New: the playing song's cover for radio.** When a station names its song ("Artist - Title"),
  the Art window, the Original skins' marquee, a skin's album art and macOS Now Playing show that song's cover, looked up on the
  iTunes Store, and the station's logo between songs (#1126).

### MCP Server/Library Query Optimizations

- **New: control NullPlayer from Claude or any other MCP client.** Turn on **nullPlayer ▸ MCP
  Server** and an AI client can play, search, queue, route the audio, set the EQ,
  change skins and arrange windows, with every source. It can also recommend music from your play
  history and from a Model Analysis Index of everything you own. It is off by default and accepts
  only local connections.

### Library Browser

- **Rate albums and tracks from the album screen.** An album opened in Flow or Tiles shows stars for
  the album and each track: click one to rate, the current one to clear. **‹ Artists** beside ‹ Back
  goes straight back to the artist list, and right-clicking a cover gives **Open in Art Window**.
- **New: Write tags to file.** Edit Tags, Edit Album Tags and a movie's or episode's Edit Tags have
  a **Write tags to file** checkbox: ticked, your changes are saved into the file itself, where other
  apps read them, as well as in the library. The file ends up matching the panel; a tag NullPlayer
  does not read, such as an MP3's comment or a track total, is kept. A full date is kept only while
  its year is unchanged. Two saves of one file made close together both land, in the file and the
  library, and a save the library could not store says so (#361, #1123).
- **New: watch folders are watched.** A file added, changed or removed in a watch folder in Finder
  or another app reaches the library within seconds, with no rescan. A watch folder that comes back
  empty is not cleaned by a rescan, since an unmounted volume looks the same (#361).
- **One tag writer everywhere.** The tag dialog after a Stream Ripper rip or an AIMP recording, the
  cue album splitter, and AIMP's tag editor now write tags with TagLib, as Edit Tags does: no ffmpeg
  needed to tag a file, and an Ogg file's cover survives a tag edit. AIMP's tag editor on a playing
  file the library does not have opens that file's own tags, instead of a read-only info sheet (#361).
  A cue album backed by a raw `.aac` file now splits to FLAC: raw AAC holds no tags, so its split
  tracks came out untagged.

### Fixes

- **AIMP skins: UI Size goes down to 25%.** Below 100% an AIMP skin now steps 25%, 30%, then every
  10% to 90%, so a deck drawn larger than the screen fits. Other skin families keep their sizes (#1133).

- **A closed Stream Ripper no longer checks its files at each skin change.** Left on History, it
  looked for every rip on disk whenever a `.wmz`, `.wal` or AIMP skin changed its colours, though
  nothing showed it; it now checks them when it opens (#1113).
- **A Sonique skin's shuttle seeks.** The dial in the middle of mid mode (stek3000 labels it
  Shuttle) did nothing. Turn it as you turn the volume knob to move through the track; it seeks
  when you let go (#1059).
- **A TV episode's show, season and episode number are read from the file.** They used to come only from the filename, so an episode whose tags were edited with Write tags to file on went back to the filename's show and season the next time the library re-read it (#361).
- **An MP3's year is read correctly from a full ID3v2.3 date.** A date such as 2018-03-04 is
  stored as a year and a day-month pair, and the library took the day-month ("0403") as the year,
  showing 403. A file changed in another app also now gets its new year, album artist and track
  numbers on the next scan, instead of keeping the old ones (#361).
- **Saving tags no longer collapses the Library Browser.** The folders, artists, albums and shows
  you had open stay open after Edit Tags or Edit Album Tags.
- **Edit Tags, See Tags, Rate and Start Track Radio work on a file the library has not scanned yet.**
  A file copied into a watch folder in Finder shows in the Folders tab before a rescan; Edit Tags on
  it used to refuse to save ("Track No Longer in Library"), See Tags showed only its file name, and
  Rate did nothing. The file is now added to the library, with its tags, when you use one of these (#361).
- **Rescan removes deleted files under a folder reached through a symlink.** A watch folder whose
  path runs through a symlink (as `/tmp` does to `/private/tmp`) kept the rows of files deleted from
  it, because the paths were compared in two different forms (#361).
- **The library reads an M4A's year, track and disc number.** They were missed in every M4A, from
  any tagger: AVFoundation gives the year no common key and the numbers as binary data (#361).
- **Cmd+Z, Cmd+C and Cmd+V no longer skip, pause and stop.** A key pressed with Command, Option or
  Control held is no longer read as a player key in the main window, in Classic, Modern, Audion and
  Sonique (#1006).
- **The library reads the year from ID3v2.4 and ID3v2.3 tags.** A file whose year is only in its
  `TDRC` or `TYER` frame used to show no year (#999).
- **The Equalizer opens at its own size beside an Audion face or a Sonique skin.** It used to take
  the face's width, so beside a 650-wide face it opened 650 wide (#967).
- **Switching Audion faces or Sonique skins puts NullPlayer's windows back in place, as `.wal` and
  `.wmz` switches do.** Windows a switch would leave off screen are brought back, and Match Main
  Window Width, which these families do not offer, no longer stretches windows to the face (#959, #961).
- **Windows open beside the new skin after a `.wmz` switch.** A window opened while the skin was
  still loading kept the outgoing skin's place, and Sonos Rooms and Stream Ripper reopened where they
  were detached instead of beside the player in `.wal`, `.wmz` and the cube (#963).
- **Ultra uses the whole Spectrum Analyzer window.** Its bars used to stand above an empty band at
  the bottom of the window, in every skin family (#980).
- **A Modern skin's analyzer draws every bar the same width.** Bars of two widths used to sit side by
  side; on skins that paint a bar grid behind the analyzer, such as Quinto, the bars now line up
  with it (#981).
- **Modern skins keep their rounded window corners.** XENERGY1 drew small dark triangles in its top
  corners and, with the EQ drawer open, a teal strip under the player; S3, S7Reflex, Big Bento and
  other skins whose corners were a pixel or two square now round off as drawn (#982).
- **A Modern skin's pixel-font song title shows accented letters.** An `é` in a title such as
  "Pokémon" used to draw as a blank in skins like XENERGY1; it now draws as `E`, the way the Classic
  skins do. The sheet's own `å` now draws its Å cell, and `â` folds to `a` instead of drawing that Å
  cell (#983).
- **Clicks pass through an Audion face's empty space.** The whole rectangle around a face such as
  Edge used to take clicks, so the windows behind it could not be clicked there. A click now goes
  through wherever the face draws nothing, except inside the face's own window shape, so Smart's
  see-through display still belongs to the player (#997).
- **Removing a watched folder also removes its playlists.** Its `.m3u` and `.m3u8` files used to
  stay in the Plists list, and the confirmation now counts them too (#437).
- **The command line's `--eq` works with every EQ layout,** not just ten-band ones.
- **The command line names a mistyped flag as unknown** and refuses a stray word instead of
  ignoring it.
- **Editing the playlist near the end of a track no longer highlights the wrong one.** With gapless
  playback or Sweet Fades on, a Sort, Reverse, Randomize, Remove or Play Next just before the next
  track started could leave the highlight, and what Plex, Jellyfin, Emby or Subsonic were told was
  playing, on the wrong row.
- **A restored server playlist keeps your edits while it loads.** Sorting, reversing or dragging a
  saved Plex, Jellyfin, Emby or Subsonic playlist right after launch could undo the edit or overwrite
  tracks you had added.
- **Gapless playback from a media server no longer pauses after the first track.**
- **AVS's waveform moves with the music, and more presets draw.** Waveform presets such as "justin -
  bouncing colorfade" showed a flat comb; they now move as in Winamp. "justin - pretty dots" and
  "lone - Wind in mind" draw instead of black or a still picture.
- **Goom's 2k4 effect no longer draws the "GooM" logo.**

## 0.36.0

### Visualizations

- **New: the Viz Cube.** Windows ▸ Viz Cube, in every skin mode, puts six visualizations on the
  faces of a cube you can turn: ProjectM, Tripex, AVS, Goom, Corona and NullPlayer-Fractal to start
  with. Drag or flick to turn it, or press ⌘-arrow for a quarter turn; the faces keep playing as it
  turns. The face in front plays live: ↑/↓ change its engine, ←/→ its preset, and right-clicking it
  gives that face's own visualization menu. Visuals ▸ Visualizations ▸ Viz Cube picks each face's
  engine (hovering a face turns the cube to it), the size, Idle Rotation and Center on Screen. It
  takes the Visualizations window's place, so opening either closes the other, and it reopens at
  launch if it was open at quit.
- **New: the Dancer.** A 3D figure that dances to the beat of whatever is playing, over any
  visualization in the Visualizations window and on every face of the Viz Cube, all in step. Turn it
  on from the right-click **Dancer** menu, which also picks the character (a woman, a man or a
  cartoon skeleton built in, more free Rocketbox avatars to download, or your own rigged model via
  **Add Character…**), the dance **Style** (House, Hip-Hop, Trance, Chillout, recorded Krump, Waacking,
  LA and Middle Hip-Hop, Pop and House dances from real dancers, and more, or Auto), the
  **Dance Mode** (Flow, smooth dances recorded from real dancers, or Classic, short moves on the
  beat) and its **Color** (White, Black or the model's own). Press **D** or **⇧D** on the
  visualization to step through the dance styles; the style's name shows for a moment. By default
  the figure is white and lit by the visualization behind it; turn off **Blend into
  Visualization** to draw it solid. A port of
  MilkDrop 3.0.S's dancing figure, with its author's permission.

### cPro-Cube

- **New: six skins on one turnable cube.** Skins ▸ cPro-Cube puts six ClassicPro (cPro) Winamp Modern
  skins on the faces of a 3D cube, like a Linux desktop cube. The face in front is a full player;
  drag or flick to turn it, or press ⌘-arrow for a quarter turn. Every face keeps playing while it
  turns — meters, spectrum, scrolling titles and the visualizer included — and the faces share one
  Media Library and one visualizer, while each face remembers its own library view (Artists, Albums,
  Data…) and its own skin settings. Pick each face's skin and the cube's size (Extra Small to Extra
  Large) from the same menu; one skin can go on several faces, and with fewer than six cPro skins
  installed they repeat to fill the cube. The face in front is checked, and hovering a face turns the
  cube to it. With no cPro skins installed, the cube says so and offers where to get some. Faces
  never shade, and the cube settles gently onto a face after a turn. ⌘-drag moves the cube; it opens in the
  middle of the screen, and **Center on Screen** puts it back there. **Zen Mode** fills the screen
  with a visualizer of its own, separate from the cube's, and floats the cube over it; right-click it
  for the visualizer menu, Escape to leave. **Idle Rotation** (Very Slow, Slow or Medium) turns the
  cube on its own, on a different random path each time, after 30 seconds without input.

### Library Browser

- **Resizing the Library Browser in Tiles mode keeps your place.** Changing the width changes how
  many tiles fit on a row, and the grid used to jump to a different part of the library; the tiles
  at the top now stay at the top.
- **Choose your own artist, channel and station pictures.** Right-click any artist — in your local
  library or on Plex, Jellyfin, Emby or Subsonic — a YouTube channel or a radio station for **Set …
  Image...** to use any picture you have. For an artist or channel, **Find … Image Online** looks up
  their photo. Up to six artists online with that name are shown with their album and fan counts,
  so you can pick the right one, or cancel. Each server keeps its own
  pictures, and the server itself is never changed. **Remove … Image Override** goes back to the
  original picture.

### License

- **NullPlayer's own code may now be distributed through app stores** whose terms add restrictions
  the GPL would otherwise forbid (a permission under GPLv3 section 7, in `LICENSE`). Third-party
  components keep their own licenses.

### Fixes

- **The 5 key gives 5 stars in the Art window's and the Original Visualizations window's rating
  overlay.** It used to do nothing there, and the 6 key gave 5 stars instead.
- **Adding several selected rows from the library adds all of them, in every skin.** With
  several albums or tracks selected, right-click ▸ Play, Play and Replace Queue, Play Next and Add to
  Queue, and Shift+Enter / Option+Enter, used to act on one row only. Enter with several rows
  selected now plays them all, and with no playable row among them (radio stations) it tunes the top
  one as before. Assign EQ Profile, Remove Album, Delete Album from Disk, and Remove
  Show, Season or Episode act on the whole selection too. A row's menu opened outside the selection
  still acts on that row alone.
- **Shift+Up and Shift+Down keep extending a selection in the Classic and Original playlists.** They
  stopped after one row. Enter, Play and File Info with several rows selected use the top one, not
  an arbitrary one.
- **A `.m3u` / `.m3u8` / `.pls` of local tracks can be added to the library on its own.** Dropping
  one on the Library Browser, or picking it with **+ADD ▸ Add Files…**, lists it in the Plists tab
  and keeps it there across launches. Before, the file had to sit in a watch folder: a dropped
  playlist was only read for radio streams, and one with none was ignored without a word. A
  playlist of streams still becomes radio stations, and a local playlist picked with the Radio
  tab's Import Playlist File… now joins Plists instead of reporting no streams.
- **Folders and Plists are separate Library Browser tabs.** On the Local source they shared one tab,
  which showed Folders and needed a double-click to reach Plists. Folders is Local-only; other
  sources show Plists as before.
- **Search finds local playlists by name.** The Local source's Search tab lists matching playlists
  under their own heading; double-click one to play it.
- **The PionNer Winamp Modern skins' animated visualizations move while internet radio plays.** In
  PionNer_AMP2, Pioneer_Stereo_V1 and PioNner3, Cube, Tunnel and the skins' other animations sat on
  a still picture during a radio stream, because the skin only animates a track with a length. A
  radio station now reports a length (the next whole hour) to skin scripts only, so they animate;
  the player's own time readouts still show no length.
- **D-Reliction's Beat Visualizer modes draw again.** In the D-Reliction Winamp Modern skin, the
  D-Reliction, Solid, Classical, Rounded, Headphones and other Beat Visualizer modes showed an empty
  display. Plain-colour images a skin declares now draw, which also gives D-Reliction's notifier its
  background, CopperdeckII's notifier its header strip and the Nitrous Audio CTI skins their red
  progress bar.
- **The dancer stays on the Viz Cube's ProjectM face while it turns.** It vanished as soon as the cube
  moved and came back when it settled; other engines kept it. Hovering either cube (Viz Cube or
  cPro-Cube) now shows a tooltip: ⌘-drag to move the cube.
- **You can add your own ProjectM presets again.** Drop `.milk` files (subfolders too) in
  `~/Library/Application Support/NullPlayer/Presets/`, the way you add skins. ProjectM's right-click
  menu has Open Presets Folder..., which opens it in Finder, and Rescan Presets. A rescan keeps the
  preset that is playing, and every ProjectM view (the Visualizations window, skin windows, the Viz
  Cube) picks up the new list. Scanning presets and reading ratings and favorites no longer stall the
  app.

## 0.35.4

### Visualizations

- **Goom has an eighteenth effect, 2k4**: the original 2004 Goom, as it ran in XMMS, with its
  classic 3D tentacles, its fireworks, rain and fountains of stars, its fractals and its own
  zooms and colours, all changing with the music on their own. Pick it like any other Goom
  effect; the rest of Goom stays Goom2k26.
- **Goom has a seventeenth effect, Inkblot**: a psychedelic Rorschach test in black and white
  only. Ink blots spread across the page on every beat, the waveform roams over it as a stroke
  and tendrils wander across it; a flowing current stirs it all into eddies, faster with the
  music. Everything is mirrored across a line that slowly turns and lurches on the beat, and
  fading ink becomes contour lines, like marbled paper, that ripple outward. It comes in seven
  colour schemes from real inks and papers (black and white, Sepia, Rorschach Red, Cyanotype,
  Indigo, Oxblood and Iron Gall), picked from the right-click **Inkblot Colors** menu while Inkblot shows.

### Winamp Modern (`.wal`) skins

- **ClassicPro (cPro) `.wal` skins no longer hold the CPU near 150% while music plays** (125% → 24%
  on cPro Winamp Classic, release build). Their beat meter resizes two bars about 87 times a second,
  and each resize used to lay out every window of the skin and repaint the whole player. Now a
  script's change lays out only what it touched and repaints only the pixels that moved, and a
  `.wal` window draws at most 60 frames a second however many of its clocks ask. Song titles that
  fit, time readouts and seek bars repaint only when what they show changes, and a closed window's
  animated effects stop running. Menus and Accessibility answer in about 4–5 seconds again instead
  of 20–40.

## 0.35.3

### Stream Ripper

- **The Stream Ripper is now a window** (#799; Windows → Stream Ripper, or Libraries → YouTube →
  Rip URL…) instead of a one-off dialog. Several rips run at once with progress, time left and Cancel;
  video encodes take turns; the Windows menu shows how many are running; closing the window never
  stops a rip, and reopening it picks them back up. **History** keeps every finished rip across
  launches with Retry. A failed rip always shows an alert; the top-right notification rows are
  now optional and off by default.
- **Stream Ripper audio choices** (#799): **Original (Opus)** and **Original (AAC)** save YouTube's own
  audio without a re-encode, beside FLAC and MP3. MP3 has a bitrate (320/256/192/128 kbps) and is
  never encoded above the source's bitrate. Video offers Original, HEVC or H.264 at a resolution
  cap, and an encode never exceeds the source's bitrate either.
- **Stream Ripper: Edit tags when done and Add to Library** (#799). Tick them for an audio rip to edit
  its tags in a window that saves them into the file, and to add it to the local library — split
  into tracks first when the video has chapters.
- **The progress bar no longer jumps to 95 %** (#799) the moment a download starts.
- **Ripping one chaptered video twice into the same folder keeps both `.cue` sheets.** A second
  rip in another format (FLAC, then AAC) replaced the first rip's cue, so the first file no longer
  split into tracks. The second rip is now saved under a numbered name with its own cue.

### Winamp Modern (`.wal`) skins

- **163 more skins checked** (corpus intakes fifteen and sixteen, which finish the original test
  set): 1933 Philco Cathedral, 1936 Zenith Stratosphere, _SD777_, ABPlayer, Airtel, Allsurf.fr,
  Almin Agic Skin, Amber, Anaheim Player 01, analogaudio, Ancient Powers, AntiqueRadio, AS Fx21 EVO,
  Azenis_mimi, Barracuda, Batman, Batman_Arkham_Inspiration, Beer Fest, BIG PROOF skin, BlockedWIRE
  1.0, BumbleBee, capsule, CCPC, CELL, Charmed, Chevy - Red, CindY v 1.0, Classic_Grafiti,
  Classic_Sara_Aspen, Classix 10k, CLIENT V3 Winamp5 audio player skin., CLIENT Winamp5 audio player
  skin., Coca Cola, Coldplay - A Rush of Blood to the Head, cPro - Anunaki, cPro - Bento, cPro -
  Erbium, cPro - FR-19, cPro - MMD, cPro - MPxi remix, cPro - Steam, cPro - Super Black, cPro -
  Venus Port v1.3, cPro - Winamp Classic, cPro - WMP12, cPro Zen, ::cPro_Ayon Port ::,
  cPro_Cyanian2010, cPro_Fluke, cPro_GUNS N' ROSES, cPro_Munchen, cPro_smpldrk, cPro_Winamp Modern,
  cPro_ZunAmp, Cruz Azul, CTI 2, Customize.RU AMP, dark peace skin, DewyTears (two versions),
  DewyTears V4, Diablo 4 Skills V2, Dragon Skin v2.0, Electric Guitar Skin, EPS (Egor Petrov
  Systems), Eve, FIFA World Cup Germany 2006, Final-Fantasy X-2 (two versions), Firefox, Flo,
  Funktion, Ghost Slate, Gintama__Gintoki_&_Katsura, Gonchi Skin, Grafika, Grind, Hardware,
  Harmoniagh, Harmonized Water, Hatsune Miku 5 Winamp Skin, Hatsune Miku x Megurine Luka, HP, Ichigo
  And Rukia Modern 1.0, Intensity 3, iTunes Mini LabelOS, Jeep, Jelly Fingers (two versions), JVC
  Tape, K-jr, KMS, Laboratory Clinical Art, Love Is War Miku V2, Ludwig_Bemelmans_Madeline, Manutd,
  Massive Attack, Matrix Online Winamp5 Skin, Megan_Fox, Megurine Luka, micro,
  Miley_Cyrus_Gray_line_1, MMD3, Mortal Kombat Deadly Alliance Amp, ..::Motorhead::.., Musica,
  Musique Macabre, My Skin Name, Neon, NIKE TOTAL 90 AEROW, Noir's Kirika, Nokia, Nokia X6 Winamp
  Skin, Nokia_5220, ocrana skin, PaddPreview, PDU Fridge, PiOnNeR_AMP2, PlastAmp, Pokemon DS, Pure
  Inspired for Winamp, Qwest, reflexion.mini, Reliance, REVIVAL, S, Samurai Champloo Modern, sh\*t
  the fuu, Shara Aryo, Sing it, Kitty, Six Feet Under (two versions), Six Flags, Smallville, Sony S2
  Sports Audio MZ-S2, SpecialClock, Sreet Fighter v2, Study Skinning, Te iubesc (two versions),
  Technicalium, Tekken Lili, Tom, TOX Milla, Troy, Tutorial Simple Skin, Urban Terror 2.6, VANDREAD
  WINAMP5 SKIN, Vision, Vista_Player, Vocaloid Miku Hatsune 2.0 Append, White Noise, Wiimote,
  Winamp3 Base Skin, Winamp5 Base Skin, WMP_Aero, World Cup 2010, Wurlitzer One More Time, X-Slant,
  XENERGY1, Xploit, YANNI, English Ver. by ramin mousavi (raminmousavi.com), Zelda.

#### Framed windows

- **Windows wearing the skin's frame show all of their content.** In Trance_Critic, Cava, Flow,
  Spectrum Analyzer, Audio Analyzer and Waveform were mostly hidden under a solid blue band, and
  Official_Coldplay_skin's Thinger icons were cut off by its status bar. Lists and panels in about
  60 other skins now fill the space their frame leaves for them, instead of stopping short of it.
- **Playlists in skin frames show their whole Add/Rem/Sel/Misc/List bar.** In Blogz, HARMONIA,
  X_Sphere, Probe_V5, the iTunes Mini skins and about 20 others, the list covered the bar or cut it
  off. Framed windows now end above the frame's status bar.
- **Center_Fresh's frame shows on every window.** Art, Cava, EQ Studio, Flow, PeppyMeter, the
  analyzers, Waveform, Sonos Rooms and Stream Ripper opened with no frame, while the Library and
  Playlist wore it.
- **Wurlitzer_v2's frame draws its right-hand corner the right way round.** The Library,
  Visualizations, EQ Studio and other framed windows showed the left corner piece at the top right,
  with a gap in the rail beneath it.
- **The EQ Studio keeps its panels apart at every size.** In skins with a thick frame, such as
  Simple_Amp_, dragging the Studio smaller or switching to a smaller UI Size squeezed its panels
  over each other. It now stops at the size its panels need, and grows to make room for them when
  you change UI Size.

#### Playlist

- **Playlist rows are readable when a skin's list text matches its list background** (Manutd,
  Gintama Gintoki & Katsura).
- **A Playlist window that is really a web page to the author's site opens a real playlist** in the
  skin's frame (Red_Pearl, Laboratory Clinical Art and eight others built from the same template).

#### Video

- **Winamp Single GUI's separate Video window behaves.** Windows → Video Player and Escape now hide
  a film playing there, its close button no longer reopens it, and a new film or leaving fullscreen
  keeps the film in that window. In skins with no video window of their own (Nokia 7210, Dawson's
  Creek, jvc.tape and others), the skin's video button now shows and hides NullPlayer's video
  window.
- **Switching skins with a film playing draws the new skin's Video window.** Going from cPro-Bento
  or a Classic skin to Holiday left an empty grey box around the film that clicks went through.

#### Toasts and notifiers

- **The stock skin's track-change toast opens in the bottom-right corner** instead of the
  bottom-left. Skins that build their own toast the stock way now get the cover art signal they
  wait for, and NullPlayer no longer shows that toast on top of theirs.
- **GlassAMPfinal's track-change toast keeps its cover and text inside the frame**; after the first
  few tracks they sat up and to the left of the box. Skins also no longer see a brief stop between
  tracks, so GlassAMP stops flashing "Stopped" on every track change.
- **Pixelated's playlist opens directly under the player.** Its toast took that slot at startup and
  pushed the playlist down.
- **Jpod's Notifier Settings work** (#805). Do Not Show hides the song-change toast, Display On Left
  moves it, and Slide slides it up from the bottom of the screen and back down. Before, it always
  appeared in the lower right with no animation. CNYforWinamp, WTM, YST and Symplicipod, whose
  notifiers come from the same author's scripts, behave the same way. Rectangular no longer pops
  its Notifier Preferences window up in the corner on every song change.

#### Buttons and drawing

- **Buttons that did nothing now work** (#814). EPS High-End System's Open Directory opens the
  folder picker and its playlist File button opens the New / Load / Save menu. A skin's button for
  a window it keeps closed at start opens it: Wiimote's home button opens its SpaceCatSamba window,
  and the same fix reaches M3's downloads window, Opulent Records Player's website window and
  hm_Touch's album art window. GonchiSkin's Images button opens its window.
- **An animated layer wider or taller than its artwork strip draws its frames** instead of nothing:
  SUPER_BLACK's beat-meter styles other than VU Meter now animate, and Live Times Square's volume
  bar, YoYoBoy's seek arc, Lobe's face and Kyoko Fukada's visor text now show.

### Classic skins

- **The Winamp Classic playlist editor** (#816). Classic's playlist now draws as the standard Winamp 2
  playlist editor by default — ADD / REM / SEL / MISC / LIST OPTS, the mini transport, scrollbar,
  running and track time — with rows in the skin's own playlist font and Winamp's playlist hotkeys.
  Right-click → **Playlist Style ▸ NullPlayer** brings back the previous borderless look.
- **Classic skins keep their own font for accented song titles** (#798): one `é`, `Ⅱ` or curly
  apostrophe used to switch the whole main-window title to a small system font. Accents are now
  dropped onto the skin's capitals (`Seán` → `SEAN`, `Ⅱ` → `II`), `Å Ö Ä` draw from the skin's own
  letters, and Greek, Cyrillic and `♥` draw in a matching pixel font (Tiny5) in the skin's text
  colour. Only Japanese, Chinese and Korean titles still use the system font. The bundled Silver
  skin now has `Å Ö Ä` letters, and its `?` and `*` no longer draw blank.
- **A skin that keeps its bitmaps several folders deep loads** (#819). MERYXMS1 (Merry Christmas
  Amp) fell back to the unskinned look because only the first folder level was searched.

### Skin menus

- **A–Z skin lists in every family** (#820). A skin list past 40 skins is grouped into A–Z
  submenus, as Audion and Sonique already were; Original and Metal each count on their own. **Group
  Skins Alphabetically**, in every family's submenu, turns it off for all of them.

### Playlist and library

- **The selection dims when its window is not focused**, in the Playlist and the Library Browser of
  every skin family, as a Mac list does, and comes back when you click into the window. A Winamp
  Modern (`.wal`) skin uses its own inactive selection colours where it has them, in its library and
  playlist panels; its fallback Playlist keeps the same look in both focus states.

### Fixes

- **Copy, paste, cut, select all and undo work from the keyboard** (#801) in every text field (an Edit
  menu was missing, so ⌘C / ⌘V did nothing). ⌘A also selects every row in a Windows Media Player
  skin's playlist.
- **Library row icons no longer flicker** (#800) many times a second, at high CPU, when the Mac is short
  of memory.
- **Opus files can be added to the playlist and the library** (#799; `.opus` was refused).
- **Splitting a cue album keeps its format** (#799): an Opus, MP3 or M4A album splits into Opus, MP3 or
  M4A tracks without a re-encode, instead of always FLAC. An Opus album's cover is saved as the
  folder's `cover.jpg`.
- **The Audio Analyzer's Scope is smooth** (#797): it redraws for every slice of audio, about 75 times a
  second, instead of about 20, and goes flat when playback is paused.
- **Oscilloscopes stay smooth after a pause** (#797): a Winamp Modern (`.wal`) skin's scope and the
  vis_classic visualizer dropped to about 10 updates a second after pausing and resuming, until the
  next track.
- **Videos and playlists open from Finder** (#812). Double-clicking or choosing Open With on a video
  (mp4, mov, mkv…) plays it in the video window, and an `.m3u`, `.m3u8` or `.pls` queues its tracks.
  Both used to be refused, and a video opened together with music files was dropped. NullPlayer can
  now also be made the default app for `.cue` and `.alac` files. Opening a file while the player
  window is closed brings the player back, as clicking the Dock icon does.
- **The Equalizer opens at each skin family's own size after a family switch.** It kept the
  previous family's size: for example 320 wide in Classic and Audion after a Sonique skin, or
  Classic's width in Audion.

## 0.35.2

### Winamp Modern (`.wal`) skins

- **450 more skins checked** (corpus intakes twelve to fourteen): (M)XP Blue Flavour, (M)XP Green
  Flavour, (M)XP Rainbow Flavour, (M)XP Silver Flavour, ..::crysis wars::.. (two versions),
  ..::modern_warfare_2::.., 1 Giant Leap, 10-10-220, 15 June, :... Xplod ...:, _Hand ComputerV2,
  _SD_, A Man Apart, A NEW SKIN (two versions), Act 3 Scene 1, Aircel Skin, Airtel, Airtel
  SongCatcher (two versions), Alfa Romeo History, All Seeing Eye, Alpine amp V2.0 (two versions),
  Alyson Hannigan Hottie AMP, Amp3LCD, ANDROMEDA WINAMP5 SKIN, Angel Beats!, Angelic Blessings,
  Angelic Light, Anging Mammiri Winamp Skin, Anime Shogo, AQUA V1, AR-7, arachnid, asnw player,
  Assmosis, Atomic, Auburn University, AudioRack, AxessTeknoPuan, Aya Kiguchi, Ayumi Hamasaki,
  Azenis_2, AZUMANGA WINAMP5 SKIN, B*L*E*A*C*H, Bad Syntax by Norbika, Baroque, Ben Tjibe - SM,
  Bingo Red Chilli Bijli Skin, Biohazard, BLACK SONG (two versions), Bleuthing, blue tech, Boarding
  House, Bon Jovi, Boneless Knight, boxOr!, Braun CC 4, Brown Sherina, buffy the vampire slayer,
  BUSTER, BWA, candybar, capsule (two versions), Carma Clearing, CCZ, Center Fresh Winamp Skin,
  Channel 1, Chasing Liberty, Chevy - Gold, Chicken Little, Classic_KilJaeden_The_Deciever, Classix
  Player, CLIENT V2 Winamp5 audio player skin., ClipUp, Club Dread, CNY, Coca-Cola Musica,
  COD-BLACK-OPS, Compact-SE, Copter, Cosmic Ray (Golden Healer, Lazer Magick), cPro - ACDC - Black
  Ice, cPro - Aperture, cPro - Bento (two versions), cPro - Braun atelier, cPro - Canus, cPro -
  Classix, cPro - cMP11B, cPro - cMP12, cPro - Contemporary Vision, cPro - FlaT (two versions), cPro
  - Fryamp, cPro - FutureUncertain, cPro - Gothic_metal, cPro - Gothic_metal-v2.0, cPro - HI-FI 73,
  cPro - insekticid, cPro - ME, cPro - Metallica - Death Magnetic, cPro - minimal, cPro - Opera.v.J,
  cPro - POP!?, cPro - Satin Carbon v1.1, cPro - Satin v1.1, cPro - Steam, cPro - U2 \| NO LOTH,
  cPro - Winamp Azenis, cPro - Winamp3000, cPro - XPS, cPro Pure Winamp, cPro Relax, cPro Stress,
  Cpro Tokio, cPro2 - Aluminum, cPro: Ashen Tundra, cPro: NV7382, cPro: Royale XP, cPro_Azior,
  cPro_Celluloid (two versions), cPro_Chinese_Democracy, cPro_Colors, cPro_Ebonite, cPro_Fluke (two
  versions), cPro_Orca, cPro_RadioPlay, CROSSNET, Crystal Power, CSA Skin (Cricket South Africa),
  CTI, D-K9, Daniel Martin Diaz Skin (two versions), Dark Knight, David Beckham, Deals And You,
  DEMO, Desktop Energy, Devay, Deviantart Tattoo, DewyTears V4, Dill Mill Gaye, Dna Repair-Vibe
  Machine, Domino Movie, donaumarkt.com, Dr Who - Tenth Doctor Adventures, Dr Who - The Ten Doctors,
  DreddfulAmp, Drone, Echerry, Eeyore-toy, EGG, ELECTRA WINAMP SKIN, Electric Guitar Skin,
  Electronica Industriala, EndlesS, Energy_Hands_by_ROBODRON, Epsilux, EVo, evolver, FedererAmp,
  Fenerbahce_Old_Flag_1907, FierY_GEAr, Fifi, Flightplan, flipclock, Ford GT40 V1.0, Friends,
  FRIENDS, Gateway VR 46, Godsend_Winamp5_Skin, Godsmack, GOKS, Graviton, Green Dream, GREEN
  MACHINE, Gs, Gunslinger Girl Winamp 5 Skin, HALO-REACH-ELITE-PLAYER, Harmonizer, Haruhi WINAMP5
  SKIN, Heart of Steel, Helios, Hong Kong Phoo3y!, Hoop Life!, Hot Action Cop, House of Evil EP
  (Evil Player), House of Evil Portable, How to Deal, hpcalc HP49G, I N D U C E R Version 1.0,
  I-M-S, iAmp, Ice Bear the Third, Ichigo Mashimaro, Impulse, informatika6, Insomniac V1.2,
  iNTELLIdesign, Intruder, iPhone, iRobot, IronCross, iSkin, iTunes Mini LabelOS, iTunes Silvier,
  iTunes XiAlbook, J5, James Kellison, January 29, Jelly Fingers, Jesse McCartney, Jessica Alba
  Modern Skin, JetBlue Card, Jukebox (two versions), Justin_Bieber_Skin_Winamp, K-Jofol_V5, K-ON! -
  Hirasawa Ui Winamp Skin, Kaolla2, Kaskus KRKT, Kaskus Winamp Skin, Kaskus Winamp Skin 2010, Kids
  WB, Kite-Liberator, KTENSION, LayerONE (two versions), Leviathan, lexicon, LichtenStein, Linkin
  Park, Loonatics, Looney Tunes, Lord of the Rings: The Two Towers, Lounge, mac os x, MalteseXpSkin,
  Manhunt, Matrix_beta1, Max Payne 2, Media Whore, Mein Teil, MERV_skin_v2, Metal Gear Solid 2,
  Metal Vista, MetalEdge, MINCH YODA, Mini iPod, Minim3 2003, Minime IV - Resurrection, Minime3 -
  Revolutions, MIZUHO WINAMP SKIN, Mogyoro, MoodLogic 2.1, Morlock, Morning - 27, Motorcycle,
  MusicPad Classic, Nascar 3D, Nathalie Hayashi, National Treasure, nematic, Neo iPod, Neo Kaskus
  Winamp Skin, Neptune, NewAMP, Nikki Nova V3, NINJA STAR, Nintendo, Noinc, Noir's Merielle, Nokia,
  Nokia 3200, Nokia 3300, Nokia 3650 Amp, Nokia 5800 XpressMusic, Nokia Mobile,
  Obscene.Helicopter.Extension.Part.3-SiNK, Official Digizaar.com Skin, Official Rolling Stones skin
  in support of their new Greatest Hits album "40 Licks" in stores now!, Official Tom Petty and the
  Heartbreakers skin in support of their new album "The Last DJ" in stores now!,
  Official_FreeAmp_Skin, Official_Merv4_Skin, One piece winamp, OnePieceLover Winamp Skin 2012, Opal
  Redemption, Optimus Prime Transformer, OPulent Records Player, Orbis, Orbital, Orion, Oven Winamp,
  OXAmp, P!nk, Padd Musical Interface Mk7, Palillo, PDU, Peanut ALPHA, Pebble, Pebble_England, phaze
  one small, Pimeer (two versions), PiOnNeR_AMP2, Point Blank, POWERPAK, Pro Stak II, Probe for
  Winamp 5, Project D.U., Project DU, Proper Records, ProStak 1, ProtoType, Punisher, QuadCore,
  Queensryche, Radiance Corrected version, Radiate, RadioHead, Rapid Bucuresti, Red Button, Red Hot
  Chili Peppers - By The Way, reflexion dark w, Reliance Skin, Remote, Resin, Resurgence,
  REVIVAL-XMAS, RNZ X666X, Roy Keane, rpg-club Winamp skin, Rumbling Amp, S3, SA, Samsung Corby
  Skin, Saphire_Glass_m, Scattershot, SCCT DigitalWinamp, SCCT-it, Sencillo, Sero.Overdose, Seta,
  Side Amp, SimpleSkin, Sirius skin, Six Miller FTF (Forget The Face), Skinit.net, Smallville,
  Smallville Metropolis, Smokin' Aces, Sonara, Sonic Skin, Sony Media Tower, Sony Mobile, Sony
  MPFX3-WA5, Sony XPlod Skin, Soundwave, Space Invaders, Special Forces, Spiderman Skin, Sreet
  Fighter, Starsky and Hutch, Steamed, SteauaFC, Stylize - The Upgrade, Suicide Commando Winamp 5
  Skin, Sungmin Ping2, sx, Sync, t-shirts fc Vaslui, t.a.l. 96, T_624, TANKCSApDA by Jo Imre, Te
  iubesc (five versions), team mclaren mercedes 06 (two versions), team mclaren mercedes 08,
  technolize, Terminus 3000, Tewnz, The Ben Tjibe Skin, The Cap, The Chronicles of Riddick, The
  Dukes of Hazzard, The Flames of Hell, The Metallica Skin, The Official Private Law Unlam Winamp5
  Skin, The Unauthorized Matrix SKin, The Wb, The WolfPack Clan, The_Amityville_Horror_Winamp_Skin,
  Times Square Live, TiMoKi.NET, TMNT, Tomb Raider: Angel of Darkness, Torque, Trance Critic v2.0,
  Tutorial Simple Skin by Jo Imre, Type-A, Underworld Evolution, Van Helsing, Venom (two versions),
  Vice City, Vindow, Virginia Tech Skin, Vista Green, WalkHard, Watchmen, Wax-Skin, west mclaren
  mercedes 04, west mclaren mercedes 05, west mclaren mercedes skin, What A Girl Wants, Wilfrid
  Laurier University, Winamp Holiday Skin, 2005, Winamp Media Tower, Winamp Notif, Winamp Zune,
  WinaMP3, Winamp5 Simple Demo Skin, Windpws Media Player 11 (two versions), WinPlain All Res,
  Witchblade, WM_Player, WTM, XMP, Y.S.T, yaXay 3, ZDL-ANALOG HOME STUDIO for WINAMP-5 (two
  versions), ZDL-AUDIOPHILE Stereo System for WINAMP-5, ZDL-GOLD-STACK STEREO SYSTEM for Winamp-5
  (two versions), Zelda.

- **A single-window skin's Library opens in the skin's own frame** (Classix Player).
- **Playlist rows on a dark plate stay readable** instead of drawing black on black (Client V2,
  nematic).
- **An invisible window the skin declares open no longer opens over the player** (LayerONE), and
  **a player that declares no size shows its whole body**.
- **Controls a skin has faded out stop taking clicks**, and a Thinger strip under a button gives the
  click to the button (Palillo, capsule).
- **A skin's opening animation plays when its window first shows** instead of before (JetBlue Card).
- **Pixel-font clocks and readouts taller than their box draw whole** (Lord of the Rings: The Two
  Towers, Mizuho), and **a text squeezed shut by its padding no longer draws over its neighbour**
  (666HIM666).
- **A player whose outline animates no longer stutters** (Ninja Star).
- **A Library in its own window keeps its background over the skin's later art**, so its rows
  read clearly (KTENSION).
- **A Library in a frame NullPlayer builds for the skin has no see-through strip** (M3).
- **The Visualizations window's MilkDrop picture fills the skin's frame square** instead of with
  rounded corners ((M)XP).
- **A skin's built-in Library offers Library Background**: Cava, Art or both from its
  right-click menu or Visuals > Library Window, as the library window does (#780).
- **A frame's own decoration no longer sizes the window**: SOS_Brigade's Library, Playlist Editor,
  Visualizations and Play History open at the skin's width instead of 2600 px.
- **Text draws in the skin's font when a colour shares the font's id** (Tattoo_Amp's title,
  LayerONE's title bars and notifier), and **text sizes up to 512 px are honoured** (previously
  capped at 256).
- **Script-driven tickers scroll smoothly**: a move shorter than one frame lands at once, so
  Steamed up's marquee no longer jumps back a character as it scrolls.
- **A `relat*` value other than 1 or 2 places an object absolutely**: Steamed up's preamp dial
  draws over its placeholder instead of leaving a pink disc, uDesignIT's Playlist Editor lists its
  tracks, and the Dr Who skins' and
  Samurai_Champloo's frame edges reach the top of their windows.
- **A bitmap font no longer hides the image of the same name it is cut from**: Steamed up's clock,
  bitrate and sample rate draw.
- **A script's lookup inside a group finds the child, not the group with the same id**: Steamed
  up's bitrate shows the track's instead of 1024.
- **A script calling `play()` on an animation already playing leaves it running**: pumaSKIN's
  puma emblem moves with the music.

### Windows Media Player skins

- **46 more skins checked**, found by crawling archived skin galleries: Advanced Sound Settings,
  Azenis Mini, Chameleon, ChromeDome, El Diablo, Eddie T. Head, Evil Headspace, Faith Hill, gnome
  (2001 release), Gradiente Music Controller, Half-Life 2, Han-d-1, iRiver, iTunes9series, izdata,
  JayAss, Lord of the Rings: The Battle for Middle Earth, MediaCenter 2005, mk2 Frosty, MyPod,
  NASCAR PC, Orange Army, palm, PinStriped, PixOS, Play-Ahhh, Ratings skin, Shape, Smart Display
  (Blue and Silver), SPAWN, Steel and Glass, Superman, Surviver, The Girl Next Door, The Movies,
  TheThing, Tiny iTunes, Titania, To End All Wars, Trinity, Windows Media Player 8 and 9 Redux,
  wmpTunes, wt00 and Zippo.
- **A skin missing one of its script files still loads.** Orange Army and Titania were refused
  whole because their archives leave out a `.js` that the skin names. They now load without the
  functions that file would have defined.

### Visualizations

- **Goom has a sixteenth effect, Ooh/Ugh**: a heavy-metal hellscape in red, black and white only.
  Rivers of fire and smoke burn up from the waveform, from a line that roams round the screen,
  through five scenes (a throat, a maelstrom, a pyre, a rift and a vortex tunnel) that morph into
  each other every 20 to 40 seconds or on a big hit. Kicks flare the fire, a big hit flashes it
  white, a heavy low end heaves it up, skulls and goat heads half-form in the flames, and now and
  then an inverted pentagram, a goat's head, a sword or an inverted cross flickers out of the dark.

### Fixes

- **Goom is an effect in a Windows Media Player or Sonique skin's visualization area**, beside
  projectM, Geiss and the rest (#773).
- **vis_classic in a Windows Media Player or Sonique skin's visualization area matches its own
  window**: the same number of bars rather than fewer, wider ones, and redrawn 60 times a second
  instead of only as often as the audio arrived (#772).
- **The resize cursor no longer follows the mouse away from a window** after hovering its edge, in
  Classic, `.wal`, Windows Media Player, Audion and Sonique skins (#779).
- **A `.wal` skin's script hears every frame of an animation it plays**, even when the app is busy;
  a fast animation could skip a frame's event before (#791).
- **Info and website buttons in Windows Media Player skins open their link**, after asking first,
  the way `.wal` skins already do — NASCAR's Info button, myPod's "Go visit iPod.com" and about 130
  more.
- **The WMP 8 Redux skin draws its whole player** instead of just a visualizer, without the grey
  pieces around its frame, and both Redux skins draw their text at the right size.
- **`CleanRatingsSkin` is visible** instead of an empty window.
- **More Windows Media Player skin buttons work:** EQ preset and quick-access menu buttons
  (`Half-Life 2`, `izdataarayuz`, `PixOS`, `wmpTunes`), the remove button on the `Smart Display`
  skins, the WMP 9 Redux maximize button, and the window buttons on `Azenis`' shade bar.
- **The WMP 9 Redux shows its pause button and visualizer** when it is chosen while a track plays.
- **Album art shows in Windows Media Player skins on Retina displays** (PixOS and others), including
  when a track starts while the skin is still loading.
- **`izdataarayuz`'s spectrum stays inside its round screen.**
- **Windows opened from `MCE2005_MP` no longer show a slice of its media center sidebar** in their
  border, and neither do those from a few other skins with a side panel.
- **`myPod` shows the track name.**
- **`skin_gradiente`'s time readout stays on elapsed or remaining** instead of switching every half
  second.
- **The Goom visualizer no longer crashes** when its pane shrinks to a few pixels.
- **Fast forward and rewind work in Windows Media Player skins**: they scan at a steady 5x, stop at
  the ends of the track or when you press another control, and the skin shows that it is scanning.
  Before, rewind could hold a track at 0:00 for good (`TheGirlNextDoor`).
- **`TheThing`'s buttons light up in the right place** when hovered or pressed.
- **The `trinity` skin opens** instead of quitting the app, and draws its body instead of a black
  panel.
- **The WMP 9 Redux no longer grows wider forever** (#795) after its Library task button is clicked, or
  7 points wider each time you go back to Now Playing.
- **Video windows in about a dozen Windows Media Player skins open at their own size** (the US
  military skins, `The Unit`, `WWN`, `Official_Xbox`, `trinity`, `The_Sentinel`) instead of with
  broken pieces of their top and bottom bars sticking out past the right edge.
- **The `Compact` skin no longer crashes a debug build** when a track starts playing.
- **The WMP 9 Redux's playlist picker stays on the playing track** (#795). A playlist with the same track
  name twice put the picker one row off for every repeat, and choosing from it played the wrong
  track.
- **ClassicPro skins draw the Now Playing tab's song rating whole** (cPro Bento and the rest); its
  stars had their top halves cut off.
- **ClassicPro skins' tab labels are no longer cut off** (`Media Librar`, `Visualizatior`) in a
  window too narrow for the full names: the row switches to `LIB PLE VID…` instead, and the full
  names come back once they fit.
- **Streams play on the device picked in Output** (#788): Plex, Jellyfin, Emby, Subsonic and radio
  tracks played on the macOS default output whatever the Output menu said, and moved whenever the
  macOS default changed.

## 0.35.1

### Winamp Modern (`.wal`) skins

- **149 more skins checked** (corpus intakes eight to eleven): absurd, Act 3 Scene 2, Aircel, Alien
  Skin, AmpTunes III, Angel, AOL Broadband, AR-7, Artzar, ATL, Auriga V5, Austin Powers in
  Goldmember, Axess, Batman Begins, Batman on the Move, Big Bertha Sanctuary, blackwhite, Blink
  182 - Feel This, Buffy the Vampire Slayer: The Codex, Calm Mind, Candeo, Cannes, Casio G Shocked,
  Catwoman, CleanAMP, Control Panel, cPro Blue Green Whale Amp, cPro CirQ, cPro cMP10, cPro cMP11,
  cPro Expensive HiFi, cPro SC, cPro smplwhite, cPro WinampVista, cPro Windows XP, cPro: Wii,
  Crystal, CSL, CyclopVX-1, Danielle Fishel: Double Diamond, Dawn of the Dead, Dawson's Creek,
  Doublehelix, Dr Who, Dynamic, E_I, EIV2, Energy3, Enter the Matrix, Falcon, Fast And The Furious,
  Fast And The Furious 4, fnk 32, FreddyvsJason, Fuzzy Muffins, G-tutorials, GC-Skin, GlassAMP, Go
  Army, Guilty Gear XX, Hal's Eye, Halloween 2003, HardHouseCafeAmp, Helloween, Heroes, HOLO like,
  HUD, Inima, iPAMP, iPhone Theme, iPod Skin, iTunes PowerMetal2, Jpod, JSB, Just Buttons, K-Tech
  SFX 201, Kaskus, Keep on Truckin', Lapis Lazuli, Lara Flynn Boyle - The Devil Inside, LCD hm1,
  Lelouch, LiquidStar, Lithium, Liverpool F.C., Lou Reed - The Raven, MacOSesque, Mercury, mGen,
  Minima, Minime2 - Reloaded, miniPlayer, Miyabi, Multiplastic, Narnia, NaturallZ, New York Minute,
  No-Vita, Nokia 5800 XpressMusic, Nokia 6600, Nokia 7210, Non Step, Oddworld Stranger's Wrath,
  Olimpiadas, Overdrive, Pax, PDU Blog, PiOnNeR AMP3, Pixelated, PokerGods, Psonidelic, Puma,
  Quinto, Qwest, Ray Skin, REM, Remote, Remote Sensing, Resurgence, Sailor Moon Modern, Scooby
  Doo 2, Scythe, Side Amp, Simple Amp, Simplistic Vision 2, Skimple, Sleeky Xtra, Slim, Slither,
  Smallville Digital Album, Snow Globe X-Mas, Sony STR VA 555, Studiosus, sucks.com, sx.pink,
  T3-Amp, Te iubesc, Tessa, Tewnz, Thanog, The Hobbit, Turner Classic Movies, Venus, Vision, Washed,
  WGlass, Wrigley's Chewing Amp, X Sphere, Xbox Amp.

#### Windows and layouts

- **A shaped player window shows its whole body**, when its artwork and controls run past the size
  the skin declares.
- **Windows whose layouts are linked keep one size** when the skin switches between them, however
  the links are chained.
- **A layout switch that keeps the window's size shows the new layout's library and video panes**
  instead of black.
- **Sliding drawers and panels stay on screen and close fully**, without a one-pixel edge of the art
  left behind, and a skin's own control in the window's corner is no longer taken for the close button.
- **A window a skin places itself, such as a now-playing notifier, opens where the skin puts it** the
  first time, not in the middle of the screen.
- **Skins whose own frame has no frame script open the Playlist and Library in that frame**, not in
  NullPlayer's plain chrome. Tuneup_v1's Playlist opens inline in the skin's window, from its toggle
  and from the Windows menu.
- **Video opens in the skin's own video tab** when another layout of the window holds it, instead of
  a separate window first.
- **A skin's Equalizer Studio opens tall enough for its panels**, so they no longer overlap or lose
  their labels.
- **The Windows menu brings back a library the skin's own button hid** (Tewnz).
- **A skin frame's title bar reaches the window's right edge** (Slim).
- **A skin's Color Themes window lists its themes** (Qwest).
- **Only the playlist window shows the playlist's running time** (WGlass).
- **A skin with an unclosed include loads** (Wrigley's Chewing Amp).
- **A playlist the skin places outside its own window opens tall enough to show its tracks**
  (mGen).
- **A drawer's background the skin cuts out of the window stays cut out**, so Inima's heart no longer
  sits on a teal slab, and RODE 3 Lite's style panel and Freddy vs Jason's status bar show their art.

#### Drawing

- **A skin's stock display panel is drawn** (`wasabi.window.embedded`), so text on it is readable.
- **A band that paints a background tile and states only a width is as tall as its content**, so
  Winamp-2006's transport, volume and tone controls under the seek bar draw in full.
- **Clocks fit their displays.** A font the skin ships without declaring it is used, a remaining time
  sits flush in its slot, and a clock too wide for its box shrinks to fit instead of losing digits.
- **Small pixel-font labels have room**, so they no longer sit against the control above them.
- **An early-format skin that defines one image twice uses the version its window was written
  against.**
- **Animations a skin plays over a frame range keep looping** until the skin stops them, unless the
  layer says `autoreplay="0"` (Hitchhikers_Guide's robot, jvc.tape, Shield_Amp, MBOS and more).
- **Bitmap-font text draws spaces as spaces**, not boxes (Washed).
- **A window whose declared background is blank shows the art painted beside it** (Danielle Fishel's
  Photo Extension).
- **A slider thumb declared with no size draws its whole image**, so Big Bertha Sanctuary's seek bar
  shows.
- **A clock in a font taller than its box shows its whole digits** (E_I, Psonidelic and more).

#### Clicks and controls

- **Buttons under a hidden or finished animation take clicks** (Project_DU_Television's TV face).
- **Clicks in a see-through hole inside a player's outline stay with the player** instead of going
  to the app behind it.
- **Equalizer sliders a skin's script drives work**: the script reads 0...255, as it assumes
  (CC_Red_Aler_2).
- **A stream a skin starts from a button is listed by its address** in the playlist, not as a blank
  entry.
- **A skin hears the user's layout switches** (`onSwitchToLayout`), and `getObject` answers the nearest
  object with an id first, so Kepler_1.1's volume bars follow the volume.
- **An invisible slider no longer takes clicks meant for what is under it**, so G-tutorials' time
  display switches to remaining time and drags the window.
- **Hovering and clicking stay quick on skins with large artwork**: the app no longer re-reads a
  whole image to test each press (Austin Powers in Goldmember stalled).

#### Visualizations

- **A click on a `<vis>` with no action of its own cycles analyzer, oscilloscope and off**
  (Kyoko_Fukada's eye), and dragging the window by it no longer also changes the mode.
- **A skin's visualization can be switched back from Cava or vis_classic** to its own Spectrum
  Analyzer or Oscilloscope from the right-click menu.
- **Narrow analyzers draw their bars edge to edge.**
- **Wurlitzer's visualization stays under the jukebox grille**, showing through its holes with the
  ironwork over it: it opens there, moves and docks with the player, survives a restore and a shade,
  and the shade button closes it. Its cover window's title ticker sits beside the transport buttons.
- **A spectrum inside a shaped panel stays inside its shape** (Axess, New York Minute).
- **The arrow keys work in a skin's visualization window**, as in NullPlayer's: ← and → step the
  preset and ↑ and ↓ switch the engine; ← and → seeked the track instead. A film playing in that
  window takes them first. They still seek in the player window.
- **Fullscreen works in the Visualizations, Spectrum and Art windows a skin hosts**, from
  F or the right-click menu; it did nothing. The picture keeps moving there, and Esc, F or a
  double-click comes back.
- **The arrow keys reach the Spectrum window a skin hosts**; they seeked the track instead.

### Sonique skins

- **Sonique's closed EQ drawer no longer shows through the player.** On padd, sonyque, DE_StarTrek-LCARS and other skins, the drawer's sliders and icons showed through the black parts of the player while it was closed; they are black now, as Sonique draws them.
- **A lit Sonique button draws whole.** zSonique's play/stop and pause buttons no longer show the unlit play or pause symbol through their lit picture while pressed, playing or paused.
- **Each of the Sonique drawer's 20 EQ sliders moves on its own.** Sonique skins use the 21-band equalizer, so a slider no longer drags its neighbour with it.
- **Sonique's mid mode plays its visualization in the top circle** while a track is loaded, on black under the window balls, as Sonique did (#729).
- **Sonique's mid-mode progress rings light the skin's own dots**, clockwise from 12 o'clock, in the skin's progress colours with the rest grey, instead of filling a solid arc; the playlist ring spans 270°, stopping beside the logo (#731).
- **A long title wraps in Sonique's mid-mode song window**, centred over as many lines as the circle holds, and scrolls only when it still does not fit (#732).
- **Sonique's progress dots run along the skin's colour gradient**: the playlist row from its first to its second playlist colour, the track row through its three progress colours (#734).
- **vis_classic's Shadow, Double Shadow, Fade Shadow and Smoke effects show in Sonique's visual mode and in Windows Media Player skins' effects slots.** They were cleared on every frame there, so profiles such as Aurora Borealis lost the smoke they show in the Spectrum Analyzer window (#735).

### App

- **A stream address that never answers fails instead of buffering forever.** A dead station or URL
  — such as the one behind the Helloween skin's nose — used to sit at 0:00 with no error. After 15
  seconds without audio it now fails like a file that won't play: the readout says so, the playlist
  moves on, and the "can't be played" alert appears when nothing is left. A radio station that never
  answers stops retrying after five attempts and shows as failed. A stream whose format can't be
  played ends the same way when nothing is left after it.
- **Window corners show a diagonal resize cursor in every skin family** on macOS 15 and later —
  Classic, Original, Windows Media Player skins and the video window, as Modern skins already did —
  instead of a crosshair (#741). The library browser's corners and edges now show their resize
  cursor at all, and a Windows Media Player skin's own cursors (such as Compact's size grip) appear.
- **Plex search no longer fails with "The data couldn't be read because it isn't in the correct
  format."** A search whose results included a track with a non-UTF-8 tag (such as a Latin-1
  "Mötley Crüe") failed outright; the bad characters now show as `?` and the search works. Subsonic,
  Jellyfin and Emby browse and search responses get the same protection.
- **The Skins menu has one Original entry.** Original and Original-Metal skins now share a single
  **Original** submenu: the Original skins, then the Metal ones, with **Load Metal Skin...** and
  **Open Metal Skins Folder...** beside the Original ones. **Next Skin** and **Previous Skin** step
  through both lists.

### Visualizations

- **NullPlayer-Fractal is a visualization engine** (Visualization Engine ▸ NullPlayer-Fractal),
  NullPlayer's own: slow flights through 3D fractals and zooms into 2D ones, locked to the beat and
  tempo of the music. Its eleven scenes are its presets, among them Mandelbulb, an endless dive
  into the Menger sponge, an Apollonian tunnel and Fractal Planet, a drone flyover of an alien
  world (Auto-Random every 30 seconds by default; right-click to pick one, → / ← / R step through
  them). **Render Scale** in the same menu trades sharpness for frame rate; Auto keeps the frame
  rate up. It also plays in a Winamp Modern skin's visualization box, a Windows Media Player
  skin's effects area and Sonique's visual mode.
- **Corona is a visualization engine** (Visualization Engine ▸ Corona), the Sonique-era visualizer:
  flames of particles that swirl and leap on the beat over a rippling reflection. Its presets are 31
  palettes, fire, ice, night sky and more, which it fades between (Auto-Random every 30 seconds by
  default); right-click to pick one, and → / ← / R step through them. **Blaze**, in the same menu,
  draws brighter, streakier flames. It also plays in a Windows Media Player skin's effects area
  and in Sonique's visual mode and mid-mode circle.
- **Smear is a visualization engine** (Visualization Engine ▸ Smear), the Sonique visualizer in the
  style of G-Force: the picture flows through a scripted move map while waveforms and particles are
  drawn into it and a scripted colour scheme tints it. Its presets are its 60 move scripts
  (Auto-Random every 30 seconds by default; right-click to pick one, → / ← / R step through them);
  the colour schemes, waveforms and particles change by themselves. It also plays in a Windows
  Media Player skin's effects area and in Sonique's visual mode and mid-mode circle.
- **AVS plays three more effects:** Texer II and Convolution Filter, which drew nothing on Apple
  silicon, and Text, which draws a preset's words, on the beat or cycling, with its font, outline
  and shadow.
- **AVS has advanced beat detection** (right-click ▸ Beat Detection ▸ Advanced): a real beat
  tracker, the one behind the app's BPM readout, so presets pulse with the music's beat instead of
  every loud snare or hi-hat.
- **Geiss and AVS show their whole picture in a skin's small effects area**, as in the
  Visualizations window, instead of a coarse close-up: in Sonique's top circle Geiss's waveform
  ran off both sides and AVS's lines and glows came out twice as thick. Corona and Smear do the same.
- **A Windows Media Player or Sonique skin's effects area has one effect picker.** Its right-click
  menu offered both **Effect** and **Visualization Engine** for the same choice (and the second
  listed Goom, which did nothing there); only **Effect** is left.
- **AVS presets keep their "clear every frame" setting.** Loading a preset kept the previous
  preset's instead, so some drew over their own trails and others smeared.
- **The AVS presets "Spacefolding inside a Black Hole" and "Arkanoid Legent" draw their starfield
  and mosaic**; Spacefolding was black.
- **AVS presets react to every beat.** AVS heard only a 13 ms slice of each tenth of a second of
  music, so most beats were missed and the rest landed late.
- **The BPM readout hears all of the music.** It heard less than half of it, pieced together as
  if it were continuous.
- **R picks a random Tripex effect.** It did nothing (Tripex is held on its effect so the
  auto-cycle can change it, and the held engine ignored R), so it never changed what came back
  next launch either.
- **Tripex's ConcentricRings plays smoothly.** It froze for moments at a time and juddered,
  including just after switching to it.
- **A Winamp Modern skin's next / previous visualization buttons step every engine's presets** in
  the Visualizations window; they only stepped ProjectM's, and did nothing on Geiss, Tripex, AVS,
  Goom, Corona or Smear.
- **Geiss's Slide Shift setting stays as you set it.** Geiss turns slide shift on or off by itself
  each time it changes mode, and that overwrote the setting, so the menu tick flipped on its own
  and changing any other Geiss setting saved whatever it happened to be.
- **Geiss's Gamma menu lists its default, 1.10×,** so the current value is ticked from the start;
  nothing was ticked until you picked one.
- **Geiss's Waveform Mode draws what you pick.** Wave drew the spectrum and Spectrum drew the
  wave, with the tick on the opposite item, and Geiss started in spectrum instead of its usual wave.
- **Tripex reacts to the music as it plays.** Frames Tripex skipped drawing also skipped reading
  the audio, so its effects could fall behind the music.
- **A chosen AVS or projectM preset folder survives a relaunch in the App Store build.** The
  sandbox only granted the folder until quit, so both lists came back without your presets.
- **Plain arrows work in every visualization window**: ↑ and ↓ switch the engine (the Spectrum
  window's mode, Art's effect group) and ← and → step the preset, without ⌘, in the Visualizations,
  Spectrum and Art windows of every skin family. ⌘ still works too, and is still needed on a main
  window, whose plain arrows seek and change the volume. Art's intensity moved to its right-click menu.

### Classic skins

- **`?` and `*` in the scrolling title use the skin's own glyphs**, instead of its `Å` and `Ö`
  (Militarized showed "FREE?" as "FREE8") (#755).

## 0.35.0

### App

- **Check for Updates…** (nullPlayer menu, under About nullPlayer) compares this version with the
  latest GitHub release and, when a newer one is out, offers a **Download** button that saves its
  DMG to Downloads and opens it. Not shown in the Mac App Store build, which the App Store updates itself.

### Visualizations

- **AVS, Winamp's Advanced Visualization Studio, is a visualization engine** (Visualization Engine ▸
  AVS), beside ProjectM, Geiss and Tripex, and in a `.wal` skin's AVS slot and a `.wmz` skin's
  effects menu. It plays `.avs` presets, scripted effects included: 35 come bundled, and **Choose
  AVS Preset Folder…** adds your own. Right-click for the preset list and auto-cycle; → / ← / R step
  through presets.
- **AVS presets can be edited** (right-click ▸ Edit Preset…): the effect tree, with add, duplicate,
  delete, drag to reorder and an on/off box per effect, and every setting of the selected effect,
  scripted code included. Changes show as you make them; save as a Winamp `.avs` or export JSON.
- **Goom is a visualization engine** (Visualization Engine ▸ Goom), beside ProjectM, Geiss, Tripex
  and AVS: the classic XMMS-era visualizer, from the Goom2k26 revival. It picks its own effects as
  the music changes; right-click to jump to one of its fifteen zoom effects, and → / ← / R step
  through them. Five are new to NullPlayer: **Spiral**, **Vortex**, **Flower**, **Heart**, where the
  waveform becomes a pair of pink hearts that echo outward in heart-shaped ripples, and
  **Pentagram**, where it becomes a crimson star inside a circle with star-shaped ripples.
- **Cast Visualization** (right-click the Visualizations window ▸ Cast Visualization): plays the
  running engine and preset live on a Chromecast or a DLNA TV, with the music, at 720p, 1080p or 4K
  and 30 or 60 fps (4K at 30). The Mac's speakers go quiet and the window goes black under a note;
  its right-click menu still changes the engine, preset and cast. Changes take 15–30 seconds to show
  on the TV. Needs macOS 14.2 or later, and asks once for System Audio Recording permission.
- **Every visualization engine has the same right-click menu.** ProjectM, Geiss, Tripex, AVS and
  Goom each named, ordered and cycled their presets differently. Now every one shows the current
  preset, Next / Previous / Random Preset, a Presets list, and Manual Only / Auto-Cycle /
  Auto-Random with a Cycle Interval, then its own options — in the Visualizations window, a `.wal`
  skin's visualization box and a `.wmz` / Sonique effects area (every engine but Goom) alike. Each
  engine remembers its own cycle setting, and **C** steps it in any engine. Geiss and Goom no longer
  switch effects on their own outside Auto-Cycle / Auto-Random, so their Mode Lock, Auto-Switch and
  Hold Effect items, and Tripex's Hold Current Effect, are gone: Manual Only does that now. In a
  `.wal` skin, **R** picks a random preset for every engine, not only ProjectM.
- **The Classic, Enhanced and Ultra analyzers are redrawn, and move smoothly.** They used to step
  between fixed rows and LED cells; now heights glide and peak caps hold, then fall. Classic draws
  soft bars in a smooth gradient of the skin's colours; Enhanced is a flowing filled curve with a
  glowing crest; Ultra is dense rounded bars with a glow, floating peaks and a reflection in the
  Spectrum Analyzer window.
- **vis_classic's highs reach the right edge** (#682). On a wide analyzer the last bars were always
  empty and the rest mapped frequency in a straight line, so treble looked dead. The analyzer now
  sizes its FFT to the bar count and spreads bars logarithmically, as the original plugin does, and
  in stereo each half covers the whole spectrum instead of only the lower part.
- **vis_classic draws its profiles' effects, peaks and backgrounds as the original plugin did.**
  Mirror, Reflection, Shadow, Double Shadow, Smoke, Reflection Waves and Fade Shadow; peaks that
  snap back, fall, rise, rise-then-fall or spark, with their colour fading as they age; the Flash,
  Solid, Grid and Flash Grid backgrounds in each profile's own colours; and Y-Spacing's gaps between
  rows. Before, every profile drew plain bars with peaks that slid down, a dark-grey background, and
  Fade Shadow as a one-pixel edge.
- **vis_classic's bars follow the music instead of spiking at random.** The Spectrum window and the
  main window's analyzer saw only the newest 13 ms of every 100 ms of audio, so bars jumped on
  whatever that slice caught and missed the beats in between, in every profile. They now see all of
  it, as a `.wal` skin's scope already did; that scope, and a `.wmz` skin's vis_classic effects, no
  longer drop part of every buffer either, and those effects place their bars by the track's real
  sample rate instead of assuming 44.1 kHz.
- **vis_classic is louder, with a Sensitivity setting.** The bars sat near the floor in the Spectrum
  window, the main window and `.wmz` / Sonique effects; every vis_classic analyzer now takes the
  boost a `.wal` skin's vis box already had, about 1.7× as tall, and right-click ▸ Sensitivity
  (Lowest to Highest) sets it for all of them at once. The Spectrum window's right-click, the menu
  bar's Spectrum Window submenu and the main window's visualization menu are grouped the same way in
  vis_classic mode, into profiles, display and profile files, and none offers Responsiveness or
  Normalization there, which vis_classic never used.
- **Fire's wisps rise higher, and Fire has 16 color styles.** Thin flame tips used to burn out a few
  rows above their tongue; now they keep rising as wisps. Aurora, Electric and Ocean looked short
  because their low heat was nearly black, and now show the whole flame as Inferno does. New styles:
  Emerald, Toxic, Plasma, Sunset, Ice, Gold, Blood, Ghost, Spectrum, Cobalt, Candle and Synthwave.
- **EKG has 18 color styles.** Beside Clinical, Cyan, Amber, Neon, Crimson and Ice: Inferno, Aurora,
  Ocean, Toxic, Plasma, Sunset, Gold, Ghost, Cobalt, Violet, Synthwave and Emerald.

### Winamp Modern (`.wal`) skins

- **25 more skins checked** (corpus intake six): Canister 01, Corpse Bride, Enya, Fanta,
  GrayZ, Hellemium, Herbie, Java Duke, LexAmp, MFD by Tikvach Alexander aka unl0K, MiniModern, Minus,
  Offical Honda Element Skin, Psonidelic Skin, Rammstein, Rectangular, SpoonoAmp Modern, The Sims,
  Triton, uDesignIT, Vex, Warp, WeeAmp, WinPlain All Res, Zectichoplayer.
- **Text shadows are drawn.** A skin's outlined or shadowed titles (LexAmp's purple frame titles)
  were plain, and light titles could vanish on light bars.
- **5-second rewind and forward buttons seek** (Vex, Rammstein), and a skin's Preferences button
  opens the main menu.
- **A skin that hides its own player window can** (GrayZ's shade shows its stick bar and hides the
  player; the stick brings it back).
- **Volume arcs and knobs set the volume where you click** (Honda Element), instead of jumping to full.
- **A slider can be grabbed anywhere on its knob** (Enya's EQ faders).
- **The Media Library shows its content** in skins that use Winamp's stock library frame without
  defining it (WinPlain).
- **A window whose background art is missing from the skin is sized to its content** (Psonidelic's
  EQ shade is a thin strip, not a black box), and **a mini layout returns to normal** (WinPlain).

### Playback

- **A faded pause no longer ends in a burst of sound** (#699). With Fade on Pause/Resume on, the
  volume came back to full a moment before the music actually stopped, so a short blip played after
  the fade.

### Audion faces

- **A short song title stays put** (#698). The title line scrolled round its box even when the
  whole title fit; now it scrolls only when it is too long, as the artist line does.

### Keyboard

- **The arrows seek and set the volume on every skin's main window** (#707). ←/→ seek 5 seconds and
  ↑/↓ step the volume in Winamp Modern (`.wal`) and Windows Media Player (`.wmz`) skins too, as in
  Classic, Original, Audion and Sonique. A skin's own arrow handler still wins where it has one.
- **⌘-arrows step the visualization in every window that shows one** (#707). ⌘↓/⌘↑ pick the next or
  previous visualization — the main window's mode, the engine (ProjectM, Geiss, Tripex, AVS, Goom),
  the Spectrum window's mode, a `.wmz` or Sonique skin's effect, the Art window's effect group — and
  ⌘→/⌘← step the preset inside it: an engine's presets, Fire, Lightning, Matrix and EKG styles,
  Cava's colours, vis_classic's profiles, the Art window's effects. In a `.wal` or `.wmz` skin's
  embedded visualization the presets moved from the plain arrows to ⌘-arrows.
- **⌘→ / ⌘← no longer jump to the Visualizations window** (#707). While it was open, ⌘→ in any other
  window stepped its preset instead, and kept doing so after it closed.


### Playlist

- **With shuffle on, the playlist centres the playing track** in every skin family, instead of
  leaving it on the top or bottom row — on each track change and after a skin change.
- **A server track starting no longer snaps the playlist back to the playing track.** Plex,
  Jellyfin, Emby and Subsonic tracks used to reload the playlist a moment after they started,
  throwing away your scroll position and selection.
- **Switching `.wal` skins opens the playlist on the playing track**, not at the top of the list.
- **A `.wmz` playlist opens on the playing track**, rather than with it pinned to the top row, after
  a skin change or when its pane is opened.


## 0.34.2

### Playback

- **Sweet Fades has Fade Out Only** (Playback ▸ Sweet Fades ▸ Fade Out Only): instead of a
  crossfade, the track fades out over its last Fade Duration seconds and the next one starts at full
  volume from 0:00, so a song that opens on a big kick keeps it.
- **Sweet Fades' options are one submenu, always shown**: Enabled, Fade Duration and Fade Out Only,
  greyed out while Sweet Fades is off. Fade Duration used to appear only once it was on.
- **Fade on Pause/Resume** (Playback menu, on by default): pause and resume fade over a moment
  instead of cutting the sound off.
- **Seeking after a crossfade no longer goes silent.** With Sweet Fades on, a seek after every second
  crossfade left the sound off while the clock kept running, until another track was picked.
- **Pausing during a crossfade pauses both tracks.** The incoming track kept playing and finished
  its fade while the player showed paused.
- **Seeking a paused stream near its end moves the sound, not just the clock.** On a Plex, Jellyfin,
  Emby or Subsonic stream paused in its last seconds, a seek back showed the new position but the
  track played on from where it was paused and ended a few seconds after resume.

### Playlist

- **The Classic and Original playlists' right-click has Add ▸ and Playlist ▸.** Add URL, Add
  Directory, Add Files, and New, Save and Load Playlist lived on the playlist's ADD / LIST bar,
  which neither playlist draws any more.
- **The playlist's Add URL, Add Files and Add Directory add to the end of the queue** and leave
  the playing track playing, in Classic, Original and a `.wal` skin's playlist. They replaced the
  whole queue and started the new file. Adding to an empty playlist still starts playback.
- **Save Playlist keeps a stream's full URL** in the `.m3u`. It wrote the URL's path, which did not
  play when loaded back.
- **Drag tracks to reorder the playlist** in Classic, Original and a `.wal` skin's playlist. Dragging
  a row moves the selection with it, several rows at once keeping their order, and the playing track
  keeps playing wherever it lands. In a docked Original playlist, which has no title bar, drag a row
  that is already selected; dragging any other row still moves the window.
- **Moving a track keeps the shuffle order.** With shuffle on, a drag, or a `.wal` or Windows Media
  Player skin's own move button, used to draw a new random order for everything still to play.

### Library Browser

- **The empty space in the Library Browser's Source bar drags the window**, in every skin family,
  such as the gap between the library name and the List / Flow / Tiles buttons. Only the title bar
  dragged before, and a click on the bar's empty space did nothing. Before Plex sign-in, or with no
  server set up, only the prompt text opens the sign-in sheet or Source menu, not the whole bar.

### Casting and the CLI

- **A local video cast to a Chromecast shows its subtitles** (#648), from the CLI and the player
  window: a `.vtt`, `.ttml` or `.srt` beside the video, named like it (`film.srt`, or language-tagged
  `film.en.srt`). Subtitles inside the video file are not sent yet.
- **`--cli --source radio --station <name>` plays the station** instead of crashing at once with no
  output.
- **Chromecast discovery no longer floods the log** with a browse, resolve and retry line per
  device on every refresh; found devices and final failures still log. Set
  `NULLPLAYER_CAST_DISCOVERY_LOG` to see the rest.

### Winamp Modern skins

- **cPro-Bento's playlist search shows its results under the search box**, listed as Artist - Title.
  They opened in the corner of the screen.
- **cPro-Bento's side view stays closed after you open the Playlist tab**, across relaunches; with
  Video and the side view open, a relaunch no longer switches you back to Playlist.
- **cPro-Bento's file-info line shows the playing file's size** instead of 0 bytes.
- **The playlist time readout ends in `+`** when the queue holds a track of unknown length, such as a
  radio stream.
- **Skins that measure the mouse against the screen work as written**: Xenon's slide-out trays stay
  open under the pointer, and Symplicipod's volume knob, seek bar and ticker follow it.

### Windows Media Player skins

- **A skin with no ring frame lends NullPlayer's windows nothing**, and they wear the fallback
  glass. A drawer nine-sliced into a frame carried the drawer's own close box and edges into our
  windows; on `anemone` it left a square outline and shadow behind the skin and an Equalizer Studio
  that could not be closed.
- **A skin's drawers open while a track is playing.** On `anemone` the playlist and EQ trays did
  nothing when pressed during playback.
- **Hosted windows no longer grow on every relaunch** under a skin that lends a frame.

### Audion faces

- **A face's top line shows the artist and its second line the track title** (#662), as Panic's face
  previews and RackView's ARTIST/TRACK labels show. They were the other way round, with album and
  format appended.

### Visualization

- **MilkDrop uses libprojectM 4.1.8** (was 4.1.7): an out-of-bounds read in custom waveforms and a
  shader-parser hang are fixed, presets that failed to compile on operator precedence or
  parenthesised declarations may now load, and shader transpiling is much faster. The crash-preset
  blacklist stays.

## 0.34.1

### Casting and the CLI

- **A video the Chromecast rejects is reported, and the CLI exits 1** instead of sitting at 0:00 (#645).
  A cast that hasn't started playing after 30 s fails the same way, and the player window shows a
  casting error.
- **The CLI casts `.mpg` and `.mpeg` files as video** instead of handing them to the audio engine and
  never exiting (#646).
- **`--cast` accepts the device name other cast pickers show**, as well as its id with or without the
  `chromecast:` prefix (#647). `--list-devices` shows each device's id; `--json` adds its video
  support, address and port.
- **Chromecasts are listed by their friendly name**, not the service name ending in a long hex suffix.
- **A DLNA TV plays a local MP4 whose index is at the end of the file** instead of showing *format not
  supported*.
- **The CLI plays a local album through** instead of quitting after its first track, and
  `--repeat-all` no longer restarts at each track change. A queue in which nothing loads exits 1.
- **A cast error no longer blocks the CLI** behind an alert window nobody can see.

### Playlist and Library Browser

- **Show Artist / Show Album in every playlist's right-click menu**, in Classic, Original, Winamp
  Modern and Windows Media Player skins. Rows read `Artist - Title` by default; the toggles add the
  album or drop the artist.
  - Winamp Modern playlists now show the artist too.
  - Windows Media Player playlists number their rows and show each track's length.
  - In both, a playing row too long for the window scrolls, as in Classic and Original, instead of
    being cut short.
- **Dropped, added and restored files show their bitrate, sample rate and channels**, not only their
  length, and a restored playlist no longer reads its files again at every launch to fill them in.
- **A stream's sample rate filling in no longer counts as a new track**: the playlist stays where it
  is, and the artwork and Now Playing are not reloaded. The playlist row shows the sample rate too.
- **The Library Browser's corners are transparent on non-Retina displays** beside an Audion face or a
  `.wmz`, Sonique or `.wal` skin, where they drew black.
- **Remove Dead Files keeps streams and server tracks**: it removes only local files that are gone
  from disk, in every playlist. It used to clear every radio, Plex, Jellyfin, Emby and Subsonic row.
- **File Info shows a stream's URL** instead of an empty path, and `--:--` for an unknown length
  instead of `0:00`.

### Classic skins

- **A long playing title scrolls again after a skin switch or pressing Play** in the playlist and main
  window, instead of standing still until the next track.

### Winamp Modern (`.wal`) skins

- **27 more skins checked and fixed** (corpus intake five): American Rag, AS-FxS, Braun CC 50, Bubble
  Tea - Updated, D-Shock, Dracula's Helmet, Electrolium, GoldenBeauty, Graviton, HALOAMP, i-Skin,
  iPlay, Kepler 1.1, MD Iwakura Lain the Fourth, Mercury, Official Foo Fighter, Official Midnight
  Club 2, Official The Hives, QL2, Sony Walkman, SpongeBob Squarepants, Stargate Winamp - SG1
  Edition, The XP Style WinaMP3 Player, Winamp Media Tower v11, X-Theme, Xenon, XP Blue ver2.
- **A click on a skin's time readout flips it between elapsed and remaining**, as in Winamp; remaining
  time draws with a leading minus. It is the same setting as Playback → Timer, and a drag that starts
  on the readout still moves the window.
- **ClassicPro skins' tabs open and close from the Windows menu** (cPro Bento, reported on
  r/nullPlayer, and the cPro2 skins).
  - Each tab has a menu item, ticked while the tab is in the strip (Media Library and Playlist are the
    Library Browser and Playlist Editor items). Choosing it closes or reopens the tab, and closed tabs
    stay closed after a relaunch.
  - The skin's own Windows-menu items (Web Browser, widget tabs) are listed too.
  - **Skins → Restore Default Tabs** puts back every tab in its original order. *Auto Close Tab* is
    gone from the tab's right-click menu, since it hid tabs nothing could bring back.
- **Playlist rows keep their descenders** (g, j, p, q, y) at every Text Size instead of having them
  cut off, and **Text Size** gains a **90%** step.
- **Skins that ask for Winamp's `Enable desktop alpha` get their translucent art**: no white fringe
  round Graviton's and OrbFace's circles.
- **A right-click on the playlist opens the same menu every other skin's playlist has**: Play,
  Remove, Selection, Sort (by artist and album too), File Info, EQ profile and Show Artist / Show
  Album. A row outside the selection is selected first. A skin that handles the right button itself
  keeps it.

#### Fixes in individual skins

- **American Rag**: the shaded player has a way back. A switch that names its own container
  (`param="main"`) returns to the container's default layout.
- **Auburn**: the component-bucket label is no longer hidden when the layout's own artwork is missing
  from the skin.
- **Braun CC 50**: the About window draws its artwork and credits. `@DEFAULTSKINPATH@/../about/` paths
  resolve inside the skin instead of naming a skin that is not installed.
- **Bubble Tea - Updated**:
  - The Playlist Editor lists the queue. A frame whose scripts only draw chrome no longer counts as one
    that builds its content (QL2's playlist window is built the same way).
  - The Playlist Editor has its Add / Rem / Sel / Misc / List buttons. A playlist window that names no
    component and hosts only the playlist now gets the command bar (LCDx's embedded playlist too).
  - The spectrum stays inside the cup instead of drawing bars over the desktop beside it.
- **Dracula's Helmet**: the Glass and Display Opacity sliders start at their stored value and change
  the window's alpha. An `embed_xui` that names no object in its group now speaks for the group's
  only slider.
- **GoldenBeauty**: the in-skin equalizer draws its bands and follows a drag. Showing a group now tells
  the objects inside it, and dragging an `EQ_BAND` slider tells the skin's `onSetPosition`. (Its
  library button reading EQ is the author's art.)
- **HALOAMP**: the artist and album strings no longer float below the player over the desktop.
- **iPlay**: the song title moves one cell at a time, as its script steps it, instead of also sliding
  (#643).
- **Kepler**: the main window drags by its title logo. A button with no action or script is a drag
  surface, not a dead control.
- **Mercury**: the Playlist Editor opens whole. It was laid out 335px tall inside a 116px window, so
  only a black pane and the command bar showed (PAD's playlist had the same cut).
- **Midnight Club 2**: the shaded player draws its display, ticker, timer, volume knob and transport
  glyphs instead of an empty box.
- **QL2**: window title bars read their window's name, not `:COMPONENTNAME`, and the thinger shows an
  icon between the arrows.
- **Stargate**: the turning dial no longer draws outside its circle. A layer rotated about its centre
  with wrapping on is no longer tiled into its corners.
- **Xenon**:
  - The round Equalizer is the round art instead of a black rectangle beside the ball.
  - The transport, volume, seek and window trays open on hover. `onMouseMove` now reaches the object
    under the pointer, not only a pressed one.
- **Xenon and Hoop Life** draw their time (and Hoop Life its title): a font whose size table was
  stored with a sign bit no longer throws its line out of its box.
- **XP Blue ver2**: the playlist stays opaque when the window loses focus, so the author's e-mail no
  longer shows through it.

### Audion faces

- **Faces draw their text the way their authors set it** (#642):
  - Centred and right-aligned lines are aligned again.
  - Geneva and Monaco draw as the crisp Mac screen fonts instead of blurred outlines, and sit on the
    right line (Car Stereo and most other Geneva 9 faces drew two pixels too high).
  - 29 freeware fonts face authors shipped with their faces (Mini, Orchis, the 04b family, BitBit,
    IceDogg and others) now ship with NullPlayer and draw in place of lookalikes; Kidprint draws in
    Comic Neue.
  - A face that set no font draws in Audion's own Geneva 10.
  - Text settings lost when the faces were converted in 2021 (Mint, Display, FX and others) are
    restored from Panic's original downloads.
- **Stand-in fonts look like the originals.** Chicago, Charcoal and Gadget draw at their real size
  instead of three-quarters of it; Techno draws condensed, Sand as a felt-tip hand and Capitals in
  engraved capitals. New York, Facet, Arial Black and a dozen other names find the matching Mac font,
  and Institution, Machine, Junior Pro, Stencil, Eurostile and Square721 draw in bundled open-licence
  lookalikes instead of Helvetica.
- **Long titles scroll in full** instead of being cut with "…" (Reduce Motion still cuts them).
- **Text a face draws outside its window shape shows**, as it did in Audion (X-factor, Jack&Sally,
  Smart, Ugly and others drew their titles over the desktop).
- **A click on a clear part of a face hits the face** instead of the window behind it, so Smart's
  see-through display drags the player as Audion's did.
- **aPop's lines draw in inverse video**, white text on a black box, as Audion drew them.
- **Plasmat's colon no longer flickers on internet radio** (#640): a face's streaming animation now
  replaces the readouts under it instead of showing through their gaps.
- **iPod 1.2's "<<< STREAMING" draws at its own size** instead of stretched over the display (#641).

## 0.34.0

### New features

- **Sonique skins** — support for Sonique 1.x `.sgf` skins in the new **Skins ▸ Sonique** menu.
  **Get More Skins...** opens the Internet Archive's Sonique collection; **Load Skin...** installs
  an `.sgf` and switches to it. All three of Sonique's modes are drawn from the skin — the
  navigator, mid and small — and its balls switch between them, as does **Skins ▸ Sonique ▸
  Mode**. The navigator's menu screen opens NullPlayer's playlist, library and windows; its visual
  mode screen shows Spikes, Bars, Ambience, Cava or vis_classic, stepped with the up/down rocker;
  the drawer is the equalizer (the Equalizer menu item opens it). Mid mode's rings show song and
  playlist progress; small mode's drawer slides out on hover. A skin missing any part borrows it
  from NullPlayer's own built-in Sonique skin, which is also what shows until you install one.
- **Track Radio for the local library** — right-click a local track and choose **Start Track Radio**
  to queue tracks like it, scored from the tags (artist, genre, year, tempo, key, grouping) with
  no audio analysis. The CLI gains `--source local --radio track|library|genre|decade|artist` and
  `--list-queue`, which prints the queue a `--radio` mode would play without playing it.
- **Scroll-wheel volume in the Classic main window** — scroll anywhere on the main window to step
  the volume 5% (the same step as ↑/↓), or over the balance slider to step the balance 10%. A
  trackpad swipe stops when your fingers lift instead of flinging the value.
- **Browse NullPlayer Certified Skins** — at the bottom of the Skins menu, it opens the
  [nullplayer.fyi skin gallery](https://nullplayer.fyi/skins/), the record of every skin tested
  working on NullPlayer.
- **Report a Skin Bug** — below Browse NullPlayer Certified Skins in the Skins menu, it opens the
  [nullplayer.fyi bug report page](https://nullplayer.fyi/report-a-bug/).
- **Go to Artist and Go to Album in the library browser** — right-click a track (local, Plex,
  Subsonic, Jellyfin or Emby, including search results and playlist entries) to jump to its artist
  on the Artists tab, or to its album under the expanded artist. An album offers Go to Artist.
  Flow and Tiles open on the selected row's level.
- **Opus audio in M4A files plays.** Local `.m4a` files holding Opus audio loaded but played
  silence on macOS versions whose own reader can't decode them; NullPlayer now decodes them in the
  background before playback, keeping the original file untouched. Seeking, cue tracks, gapless
  playback, Sweet Fades and volume normalization all work on them. Decoding needs temporary disk
  space, about 23 MB per minute of audio (#615, thanks @infinity-dump).

### Fixes

- **Audion faces draw their text in fonts close to the ones they name** — Chicago, Charcoal and
  the Mac OS 8.5 theme fonts, the pixel fonts (Mini, 04b, Silkscreen and others), Textile and SF
  Digital Readout now use bundled lookalikes instead of Helvetica, and Techno Jammo's artist line
  matches its album line. A font you have installed is still used first.
- **The classic main window's song title is sharp at every window size.** At UI sizes above 100%, most
  visibly on non-Retina displays, the title was stretched and smoothed into grey halos around each
  letter (#611, thanks @tmichelbrink).
- **Classic skins no longer draw lines from neighbouring sprites at scaled window sizes.** At UI sizes
  such as 125% or 200%, a sliver of the next sprite on the skin's sheet could show at a sprite's edge,
  such as Militarized's pink divider line above the volume and pan sliders, or beside the pan
  thumb (#612, thanks @tmichelbrink).
- **NullPlayer no longer crashes with the Sonos Rooms window open.** On some Macs the release build
  quit while refreshing the rooms' volumes; volumes are now read one room at a time.
- **Classic EQ slider bars no longer show a stray coloured stripe.** Skins that paint the 1-px gap
  between bar images (Militarized's pink) had that column drawn beside every slider, and the bar sat
  2 px left of its knob.
- **Waveforms for Opus M4A files and cue tracks.** Local `.m4a` files holding Opus audio now show
  a waveform instead of none. A track from a cue sheet shows only its own part of the file's
  waveform, with its cue markers, instead of the whole file squeezed into one track's length
  (#631, thanks @infinity-dump).

### Winamp Modern (`.wal`) skins

- **75 more Winamp Modern (`.wal`) skins checked and fixed in the app** (corpus intakes two, three
  and four): Abducted, Angrenthoron, Apill, Aria of the Soul, ArmorAMP, Ashen Player, Avalon Winamp
  Modern, Ayanami Rei the Fifth, BeatSugar, CardiumII, Celica Amp, Circlo T roniC, Clock V2.76,
  cPro - Creed Full Circle, cPro - iPhone3g, cPro - KAO, cPro - Mecha, DDTank Glass, Ebonite,
  EMP - Evolved Media Player, Freeform Simpsons, G2, GlassAMP, H2O Liquid, hm_Touch, Hybrid v10,
  intellidesign, Invicta, iSkin, Jenna loves Mambo, JIP, LCDx, LG Cookie, Mad Magazine, Manchester
  United Football Club: The Red Devils, MBOS, MD Ganbare Rakkatan the Sixth, METASKINS WooHoo FER,
  MetAlchemy III, MfS3, MIDISUI, MiPod, Moon Groove, Moonkore, MSkin RyokoAsakura, MultiButtons,
  Music Show, Nebular, NEO, Official 28 Days Later, Official The Music Skin, Official Trapt,
  OrbFace, PAD, Puma Skin, Quadelic, RazorEdge, RODE 3 Lite, Sencillo, Sepultura, Silverskin 3,
  Slimline XP, Star Trek LCARS AMP PADD II, TAL 96, The Crow, The Duk Side, Vision, wasabi.player,
  Winamp Portrait, Winamp Single GUI, Winampple, WINyaMP3, WoopieAMP3, YoYoBoy and ZWAN.
- **Modern skin windows draw their background** — DDtank Glass's equalizer and about window showed
  their controls on the bare desktop; Fuzzy Muffins no longer shows a grey mask through its
  see-through areas.
- **hm_Touch shows its big timer** beside the spectrum, which had been blank.
- **Winamp Single GUI plays films in its player** — the film shows in the player's own video pane,
  and Windows → Video Player detaches it into the skin's Video window and back. The player's lower
  half and its library pane are drawn again.
- **RODE 3 Lite's controls answer clicks** — a see-through panel laid over the player was taking
  clicks meant for 24 controls beneath it.
- **MetAlchemy III's playlist window shows the playlist** instead of an empty frame.
- **A film shown inside a Modern skin no longer flickers**, and starting one no longer freezes the
  app.
- **ArmorAmp's spectrum stays inside its screen**, where the bars had spilled over the bezel, and
  its EQ button opens the equalizer drawer again.
- **MIDISUI**
  - The vis drawer slides into its own frame instead of over the COMPONENT buttons and the
    playlist, so the playlist, vis studio and video buttons can be clicked.
  - The panel labels show; rows of red dots no longer cover them or run past the window's edge.
  - The library shows your library instead of a blank frame, and its corner button goes back to
    the player instead of quitting the app.
- **Ganbare Rakkatan and M3 open at the size of their artwork** — Ganbare's player had an empty
  strip as wide as itself down its right side, and M3's was cut off through its transport buttons.
- **Moon Groove**
  - The player's display shows at startup, where the EQ page had covered it with the config menu
    closed.
  - The song title comes back on the ticker after a volume or shuffle readout, and after the
    PLAY/PAUSE/STOP status.
  - The playlist's Add/Rem/Sel/Misc/List buttons no longer run under the playlist info text; the
    same fix applies to Core-X5, corneramp, motorhead and wasabi_player.
- **Mad Magazine's playlist no longer sits under its title bar**, and EMP2's Media Library opens at
  its own 400px width instead of 450px.
- **Vision's playlist and library windows are solid**, where the desktop showed through between
  the frame and the list.
- **A Modern skin's paragraph that is taller than its box starts at its first line** instead of
  being cut at the top (H2O Liquid's Configuration window).
- **ClassicPro tabs light only the one you chose**, where every tab you had clicked stayed lit
  (CPro iPhone 3G and every ClassicPro skin with the LIB/PLE/VID tab strip). Defix and Big Bento
  show their current tab at startup, Big Bento Windows 10 with its icon, and Azenis² shows its
  selected EQ mode.
- **NullPlayer's own playlist opens at normal size beside a wide Modern skin**, where Slimline XP's
  full-width taskbar drew it screen-wide with oversized rows.
- **A Modern skin's spectrum analyzer draws without gaps**: Big Bento's bars no longer show dark
  lines between their colour bands, and thin-band analyzers (cPro KAO) fill their box instead of
  leaving an uneven comb of gaps.
- **Modern skins draw text at the whole-pixel size Winamp used**: Winamp Portrait's tab labels sit
  in their tabs instead of "Collapse" running off the window.
- **Big Bento Modern draws its background again**: the base and Light editions showed only the
  titlebar and the library pane over an empty window.
- **ClassicPro's track notifier no longer draws a dark bar across its top edge** (CPro iPhone 3G):
  notifiers now open in the glass style Winamp shows on a desktop with alpha blending.
- **Windows → Equalizer shows whether a Modern skin's built-in equalizer is open**: on skins that
  draw the EQ inside the player (Love is War Miku, Moonkore) the item is ticked only while the EQ is
  showing, and is greyed out because the skin's own buttons switch it.
- **Modern skin windows open big enough for the content their frame holds**: H2O Liquid's
  Configuration window shows its whole CPU-usage table, with its columns lined up, and the settings
  windows of PaddPreview and motorhead open at the size their content asks for.
- **Windows → Video Player shows and hides a Modern skin's film where the skin puts it** (Winamp
  Single GUI): it no longer pops the film out into the skin's Video window, uses that window only
  while the player is shaded, takes the film back when the player is restored, and a hidden film comes
  back in the player instead of in NullPlayer's own video window.
- **A Modern skin with absurd sprite geometry loads instead of crashing**: a bitmap `x`/`y`/`w`/`h`
  of `nan`, `inf` or `1e30` is ignored, and a huge negative offset no longer tries to allocate an
  image larger than any the skin could ship.
- **A Modern skin's film no longer lands at a nonsense position when its holder is clipped away
  entirely**; the picture is hidden until the holder is visible again.
- **The bundled iTunes Miniplayer skin is updated to 1.139.**
- **A Modern skin's window corners show a diagonal resize cursor** on macOS 15 and later, instead of
  a crosshair (#601).
- **A Modern skin's selected rows dim when their window loses focus**, in the colours the skin
  declares for that (iTunes Miniplayer's playlist), unless you set the selection colours yourself
  (#603).
- **Winampple no longer opens an empty Media Library frame at launch**, and its Windows menu no
  longer lists empty Media Library, Visualizations and video frames beside the real windows.
- **Winampple's Media Library can be clicked again.** Its video window's frame no longer sits over
  the library, and Itemskin, K-jr and MoonLight keep the library frame their authors drew.
- **The Official Zwan skin has a player window again.** A skin that declares its main window
  inside another declaration of the same window now keeps the player, shade and thin-shade layouts.
- **A skin's opening animations play when its window opens.** Animations a skin starts on its own,
  such as Official Zwan's rainbow intro, used to be over before the window appeared.
- **The Ryoko Asakura skin's player is no longer a white rectangle.** A see-through window whose
  backing image is missing from the skin now stays see-through instead of filling with a solid colour.
- **The Ryoko Asakura skin's volume readout follows the volume.** It used to stay at the volume the
  app started with.
- **The NEO skins' Repeat and Shuffle buttons say which mode they are in.** Their tooltips used to
  read "Off" whatever the setting was, and Big Bento's ticker announced the mode the click had just left.
- **Texted buttons in Winamp Modern skins draw the skin's own button art.** Buttons such as Switch,
  Add/Rem or a config window's prev/next used to be a plain outlined box; they now use the button
  artwork the skin ships, pressed art while held, with the skin's button text colour.
- **The Ryoko Asakura skin's track notifier shows the song.** It used to show its frame and cover art
  with no artist, title or album, and never went away.
- **The Ryoko Asakura skin's playlist reads whole.** Track titles used to be cut off under the
  character art beside the list; the list now draws in front of it, as in the skin's screenshot.
- **Shield Amp's display, krazyPlayer's playlist and other Winamp Modern panels end where the skin
  says.** A panel sized to fill its window minus a margin used to ignore the margin, so krazyPlayer's
  playlist ran over its ADD/REM buttons and Shield Amp's compact display ran into the window edge.
- **A Winamp Modern skin's playlist status reads selected time / total time, as Winamp's does.** It
  used to read the number of items and the total, e.g. "12 items/43:40" where Winamp shows "3:25/43:40".
- **iCandy-2's remote closes its display drawer cleanly.** With the drawer closed, a strip of the
  display used to show to the left of the remote and round its edges.
- **A Winamp Modern skin's script binds only its own window's controls.** A skin that runs one
  script in several of its layouts used to have every copy act on one window: one Rew5s click on
  StarTrek LCARS AMP PADD II skipped five tracks, and Ashen Player's Lite and Mini volume bars did
  not move with the volume.
- **The `vol +` / `vol -` buttons of Winamp Modern skins change the volume.** Quadelic's and several
  other skins' volume buttons used to do nothing; each click now steps the volume by 5%.
- **OrbFace's close button is drawn.** The skin hides the window frame's close and then adds its own;
  NullPlayer used to hide the skin's as well, leaving a blank gap beside minimise.
- **LG_Free's Equalizer Studio and Media Library no longer carry the playlist's Add / Rem / Sel / Misc /
  List buttons** along their bottom edge.
- **A Winamp Modern skin's second window keeps time and draws its analyzer.** Manchester United's
  mini player (its own `visual` window) used to freeze its timer and animate its analyzer only now
  and then; every window of a skin now follows the playback clock and the spectrum.
- **The component-bucket caption is blank until you hover an icon or scroll.** The Duk Side V3 used to
  print `Playlist Editor` over its duck where the track name is read.
- **G2's lights glow with the music.** Opening the lights plate from the config page used to show the
  base only; the glow layer's fade now no longer restarts its slide, so it lights with the level.
- **A screen-filling Winamp Modern skin that was hidden during a UI Size change fits the screen when
  shown again.** Nitrous Audio's monitor mode, hidden across a change to 135%, used to come back
  larger than the display.
- **NullPlayer's playlist stays on the screen when UI Size changes beside a screen-filling Winamp
  Modern skin.** Beside Nitrous Audio's monitor mode it used to grow past the right edge of the
  display; it now keeps the player's width.
- **Labels on Winamp Modern skins' text buttons are readable.** Where the skin's button colour would
  vanish into its button art (MMD3's Switch, Nebular's About, meridian's OK and a dozen others), the
  label is drawn in black or white instead.
- **Winamp Modern skins dim the Media Library's selection when the player loses focus**, the same
  way the playlist panel beside it already did, on skins that declare an unfocused selection colour.
- **Winamp Modern windows open wide enough to show their whole title.** Silverskin_3's playlist and
  help windows read `AYLIST EDITO` and `VERSKIN HE`; they now open at the width their titles need.

## 0.33.1

### New features

- **Classic skins' clutterbar works** — the O A I D V buttons on the main window's left edge now
  open the options menu, toggle Always on Top, show Now Playing info, toggle double size and open
  the Visuals menu, drawn with the skin's own pressed and lit art.
- **25 more Winamp Modern (`.wal`) skins checked and fixed in the app** (the first corpus intake):
  --Vortex--, 1010 - Fullscreen, Alpha Media Player X5, Anunaki, BOOM, Copperdeck II,
  cPro2 - Winamp for Mac Sync, cPro2 - minimal, Drone, JRS, KrazyPlayer, Logicallity,
  Mac OS X - Panther, machina, NEO CLASSIC, New Night, Nitrous Audio CTI 2 Glass,
  Official Tristania, Prakrit, Shark5, Simple, Symplicipod, Winamp Azenis 2, wTunes and Zygote.

### Fixes

- **Quitting no longer hangs with a Windows Media Player skin** — the skin's settings watcher could
  wait on the app while the app waited on its final save, freezing quit.
- **Geiss no longer goes black after Tripex** — switching the Visualizations window's engine away
  from Tripex left OpenGL state behind that could make Geiss draw nothing; each new engine now
  starts from a clean context.
- **Geiss in a Windows Media Player skin and the Visualizations window no longer crashes** — the
  two shared Geiss's single engine core from two threads at different sizes, corrupting memory
  (crashes when switching skins or effects). Geiss now runs in one place at a time: whichever
  started it first keeps it, the other shows black, and it moves over as soon as the first one
  switches away, is hidden or closes.
- **Library Browser Tiles mode keeps tiles small in a narrow window** — narrowing the window made
  the tiles bigger, down to a single column of two large tiles. Tiles are now never wider than
  120 pt: a narrower window fits more, smaller tiles.
- **Plex no longer floods the log at startup** — connecting and preloading the library logged every
  step and, in debug builds, a dump of every server response. Startup now logs two lines; failures
  are still logged. Debug builds also stop dumping every Subsonic, Jellyfin and Emby response.
- **Next and Previous work straight after a restart with a server playlist** — while a restored
  Plex, Jellyfin, Emby or Subsonic playlist was still loading in the background, Next, Previous and
  the end of a song moved the highlight but kept playing the same song, for as long as 17 minutes
  on a large playlist. The chosen track now loads and plays at once. A song that fails to stream
  also moves on to the next one and plays it, instead of stopping there.
- **The About window always closes** — opening About while it was already open left a stuck copy on
  screen that neither OK nor its close button could dismiss. Opening it again now brings the open
  one to the front.
- **Modern skins: loading**
  - 54 skins that failed to load now open.
  - Ten more skins' scripts no longer fail at load.
  - Accented text in older skins shows correctly.
  - Dozens more Winamp script functions are supported.
- **Modern skins: layout and artwork**
  - ONYX V2's mini player shows its volume fill; its visualization opens over the player's art
    box, follows the player, and stays hidden in the mini player.
  - Prakrit's player is no longer see-through; its equalizer is no longer empty.
  - wTunes is no longer cut off on the right.
  - Anunaki's display and NEO_CLASSIC's album-art pane appear; NEO_CLASSIC's titles are centred.
  - WinampAzenis2's text buttons have labels.
  - Vortex's Party! layout shows its panes.
  - Enkera's and Nullsoft 2000's shade modes lay out correctly.
  - BOOM and 96 other skins show uppercase window titles.
  - 1010 Fullscreen's ten EQ sliders span the equalizer instead of bunching at the left.
  - corneramp redux and Shield Amp's theme buttons are full width ("Previous", not "Pr…").
  - Ebonite's and iNTELLI_design's window-mode buttons are no longer squashed.
  - No divider strip across Prakrit's Stop and Next buttons, or similar overhangs on Copperdeck
    II's equalizer and cPro Venus's seek bar.
  - MoonLight's equalizer labels are in place; Pure Inspired's seek line appears.
- **Modern skins: Preferences, settings and About pages**
  - 1010 Fullscreen's Preferences shows its tree, About sheet and Cover Search page.
  - Mac OS X Panther's and Official Tristania's Preferences show their About sheets; Panther's tabs
    are visible.
  - Anunaki's Config Panel shows its five tabs.
  - machina's help and configuration screens and JRS's configuration draw on the skin's background;
    machina's help screen has its switch button.
  - Link buttons on krazyPlayer's About page and Vortex's and 1010 Fullscreen's config pages show
    their text.
  - The Search button on five ClassicPro skins is no longer smeared.
- **Modern skins: playlists**
  - JRS, Mac OS X Panther and about 220 other skins show Add, Rem, Sel, Misc and List buttons.
  - Nitrous Audio's playlist shows its rows.
- **Modern skins: buttons, sliders and switches**
  - Window buttons with missing artwork draw as glyphs, so Motorhead's compact bar can leave
    shade mode.
  - ONYX V2's seek control and time readouts work (large numbers in skin scripts were
    truncated); its file-type readout shows the real extension and never a server login.
  - Skin buttons for eject, minimize, quit and the Windows menu work.
  - cPro2 minimal's system button quits on double-click; cPro2's clock shows the correct time.
  - Clicking the stock track notifier brings the player forward.
  - mmd3's bass knob turns the equalizer on.
  - Clickable skin text and album art respond to clicks.
  - Official Tristania: equalizer sliders no longer fill their whole track (multipass's EQ bars
    also line up); Play shows pause while playing and pauses on click; the repeat, shuffle and
    crossfade indicators work; the Fade slider keeps its value instead of resetting to 1 second.
  - Prakrit's Rep, Shu and Xfd buttons toggle repeat, shuffle and crossfade.
  - Alpha Media Player X5: bass, treble and volume sliders follow the pointer; the EQ and Mute
    levers move and stay visible; Mute no longer turns itself off.
- **Modern skins: cover art**
  - Skins that look for `cover.jpg` or `folder.jpg` beside the song (Mac OS X Panther, Ebonite and
    others) show the track's cover, for local files and Plex, Jellyfin, Emby and Subsonic.
- **Modern skins: window placement**
  - Vortex, Alpha Media Player X5 and 1010 Fullscreen stay on screen.
  - Nitrous Audio's monitor mode, 1010 Fullscreen's party mode and ClassicPro's maximize fit the
    screen at UI Sizes above 100%.
  - A window with no room beside the player opens in a screen corner instead of over it.
  - Dronev11's compact player and Prakrit's main window can be dragged.
  - A skin's resize corner, such as Itemskin's playlist corner, resizes both edges.
  - A skin's video window no longer opens empty at launch.
  - krazyPlayer's Visualizations window keeps its full visualization when short and wide.
- **Modern skins: text**
  - Fonts with tall line spacing, such as Impact and Tahoma, are no longer oversized; TOX Milla's
    timer keeps the tops of its digits.
  - Copperdeck II's track title, MoonLight's title and clock, and cPro2 minimal's artist and title
    lines appear.
  - With scrolling off, a title too long for its box is clipped to the box: JRS's remote, and
    Enkera's, NEO_CLASSIC's and Symplicipod's shade titles, no longer overlap other controls.
  - Text in a skin's own font is positioned as in Winamp: CPro Winamp for Mac's time display is no
    longer cut off; Winamp 2000 and about twenty other skins shift a pixel or two.
  - Segoe UI text draws at Winamp's size, so cPro2 minimal's elapsed time no longer overlaps the
    track length.
  - 1010 Fullscreen's clock shows its colons; impulse's clock reads `1:13`, not `1 13`.
  - wTunes' About text and Vortex's `POSITION` label are centred and no longer clipped.
  - The Windows menu no longer shows names like `About%09Alt+A` (wTunes, CopperdeckII and others).
- **Modern skins: VU meters**
  - wTunes' needle meters move with the music.
  - VU levels decay like a real meter instead of jumping on every peak.
- **Modern skins: rendering and performance**
  - No flickering line below the XENERGY player: its visualization's drawer space is outside
    the window while the drawer is closed.
  - Windows render at full Retina resolution; text is sharper at UI Sizes like 125% and 135%.
  - Lower CPU use during playback (about 40% less on cPro Bento).
  - Soft-edged skins such as meridian no longer have darkened edges.
  - No dark line beside CopperdeckII's rounded corners.
  - The drop shadow follows the window; Anunaki's sliding equalizer leaves no shadow behind.
- **A Modern skin's UI Size stays with that skin** — Alpha Media Player X5 raises UI Size to fit
  the screen, and every skin loaded after it, in any mode and after a restart, opened at that size.
  Switching skins now returns to the UI Size you chose, and a size you pick yourself is kept.
- **Full-screen Modern skins refit when UI Size changes** — Nitrous Audio's monitor mode stayed
  sized for the old UI Size and ran off the screen; it now fills the screen again.

## 0.33.0

### New features

- **NullPlayer is signed and notarized** — the app is signed with an Apple Developer ID and
  notarized by Apple, so macOS opens the downloaded DMG without a Gatekeeper warning. The
  `xattr -cr` step is no longer needed.
- **EQ profiles and the Equalizer Studio** — named 31-band equalizer curves with separate left and
  right channels, made in the new **Windows ▸ Equalizer Studio** and assigned from **Assign EQ
  Profile ▸** on tracks, albums, artists, playlists, folders, queue rows, radio stations and
  downloaded YouTube audio. A track's own setting wins over its album's, which wins over its
  artist's; **Off** turns a profile off for that item and **Playback ▸ EQ Profiles** turns them all
  off. Profiles run before the Equalizer window, which never changes them. **GRAPHIC /
  PARAMETRIC** switches between the 31 faders and a console-style 4-band parametric strip — a
  high-pass filter and LF, LMF, HMF and HF bands with frequency, gain and Q dials, LF and HF
  switchable to shelves — both editing one curve saved in one profile. The Studio has a Console and
  a Nixie-orange Boutique faceplate, a spectrum analyser per channel, LINK to move both channels
  together, a BYPASS per channel to hear one side without its curve, and you hear edits as you make
  them. It is a normal NullPlayer window: it wears each skin family's frame and colours, snaps and
  docks with the other windows, resizes, and stays open across a skin-family switch. Assign EQ
  Profile ticks what a queue or Library row sets and shows what it inherits, queue and
  Library rows with a profile show **∿**, and File Info names it. A local file's assignment is
  dropped at launch once the file is gone; a drive that is not plugged in keeps its files'
  assignments.
- **EQ Cast: cast with your EQ profiles** — **Output ▸ EQ Cast** renders a track with its EQ
  profile into a file in a folder you choose and casts that to Sonos or Chromecast, so the
  profile is no longer lost when casting. Covers local files and Plex, Jellyfin, Navidrome/Subsonic
  and Emby tracks. The first track waits for its render under a progress row in the NullPlayer
  notification panel; the next three tracks are rendered in the background while you cast. A render is reused
  until its profile's curve changes. The menu shows the cache's size, opens the folder and deletes
  the cache (keeping the track being cast). Only the profile is rendered, not the Equalizer
  window's EQ.
- **Local files without embedded art borrow their album's** — a local track with no art of its own
  now shows the first embedded art among its album's tracks, else a `cover`, `folder`, `front` or
  `album` image in its folder, everywhere art is drawn: the Library, the playlist, the Original
  main window, the Art window, Now Playing, Windows Media Player skins and the CLI. An album whose
  first track has no art shows another track's, an artist's art comes from their own albums rather
  than any track whose title contains their name, and a selected album falls back to a web cover
  as tracks and artists do. Art added through Edit Tags shows without a relaunch.
- **Support on Ko-fi** — the About window has a Ko-fi button.

### Changes

- **iTunes Miniplayer is the default `.wal` skin** — Winamp Modern mode now ships with it and
  loads it until you import a skin of your own, replacing the plain NullPlayer-Black placeholder.
  It stays in the skin menu beside imported skins, so you can switch back to it.
  Skin by [spacecowgoesmoo](https://github.com/spacecowgoesmoo/Old-iTunes-Miniplayer) (#540).
- **Library Browser refresh icon in WMP, Winamp Modern and Audion skins** — the source bar's "F5"
  label is now a refresh arrow, and the List / Cover Flow / Tiles buttons get a little more room.
  Classic skins are unchanged.
- **Context menus use macOS naming** — "Exit" is now "Quit", and both state menu items read
  "Save State on Quit" ([#554](https://github.com/ad-repo/nullplayer/issues/554)).
- **Windows menu reordered and grouped** — Main Window, Library Browser and Playlist Editor come
  first, then the equalizers, the visualizers, and the remaining windows, each group separated.

### Fixes

**Windows and shadows**
- **Drop shadows stay with their windows** — in every skin family a window's shadow no longer
  lags, stretches or lingers as an empty outline: when docking or undocking, resizing, dragging
  after the app was hidden and shown, closing a `.wal` drawer such as PionNer_AMP2's EQ, restoring
  a Windows Media Player window at launch, or moving a seamless Original stack.
- **A quick drag of the player keeps its docked windows with it** — in a seamless Original skin,
  quickly dragging the player around left the windows docked to it drifting a little further
  behind on every move.
- **PeppyMeter keeps its rounded corners in Original skins** — its square content covered the
  window border's rounded corners.
- **Original Art and Audio Analysis windows drag with Hide Title Bars on** — their top edge drags
  the window again instead of opening the star rating or clicking into a pane.
- **Sonos Rooms has its close button again in `.wmz` and `.wal` skins** — the corner close of a
  window with no title bar did nothing.
- **Every window closes from its top-right corner** — with Hide Title Bars on, or docked without
  its title bar, an Original skin window could only be closed from the Windows menu; clicking its
  top-right corner now closes it (the main window quits). A `.wal` window with no close button of
  its own closes the same way, and closing a docked window no longer leaves its outline on the
  windows around it (#546).

**Skins and modes**
- **Winamp Modern skins frame NullPlayer's windows without a gap at the bottom** — on skins with a
  tall title bar, such as PionNer_AMP2 and XENERGY1, the Spectrum Analyzer and other NullPlayer
  windows left a see-through or solid-colour band below their contents. They now fill the skin's
  frame ([#556](https://github.com/ad-repo/nullplayer/issues/556)).
- **Text in NullPlayer's own windows is no longer oversized in Modern, Windows Media Player and
  Audion skins** — the Library's source bar and tabs and other labels drew in a large monospaced
  font, about twice the size of the skin's own text; they now use the regular system font at the
  size the Classic look uses.
- **An active tab in Original-Metal lights up as the green display** — in the Library a selected
  tab was hard to tell from the rest.
- **Switching UI modes keeps your windows open or closed** — a playlist, equalizer or library drawn
  by a Winamp Modern or Windows Media Player skin was not carried across a mode switch, so it came
  back closed. Entering a Winamp Modern skin also no longer reopens panels you had closed.
- **Windows Media Player skins reopen their own panels** — a playlist or equalizer in a separate
  view of the skin now comes back at launch and after a mode switch, as the skin's own button
  opens it, instead of staying closed.
- **Classic keeps your visualization choices** — a Spectrum window mode or vis_classic profile
  picked in Classic now survives a relaunch and a Classic skin pick instead of going back to
  vis_classic / "Purple Neon". A reset and a switch into Classic still restore Classic's defaults.
- **Closing a visualizer mid-frame no longer crashes** — a spectrum or main-window analyzer torn
  down while the GPU was still drawing a frame could crash the app.
- **Classic and Original remember their own main-window visualizer** — the mode you pick in a
  Classic skin and the one you pick in an Original skin are now kept apart. Before, they shared one
  setting, so switching to Original changed Classic's mode, and entering Classic reset it to
  Spectrum. Reset Skin to Default still applies the skin's own mode, or Spectrum when it has none.

**Library**
- **An album opened from Tiles or Flow no longer scrolls over the Library's tabs** — scrolling a
  long album's tracks slid its cover and title up over the source bar and tabs.
- **Expanding an artist no longer pushes the whole Library list to the right** — once tracks were
  showing, every artist and album name moved over past the empty `#` column; they now stay put,
  and tracks no longer sit far to the right of their album or folder (#542).
- **Folders inside a watch folder reached through a symlink show up in the Folders tab** — a
  watch folder under a symlinked path such as `/tmp` listed none of its subfolders.
- **The Library behaves the same in every skin** — Classic's search field now says to press Enter,
  star ratings colour their empty stars alike in every skin, the scan spinner keeps turning while a
  row is loading, and picking a Subsonic folder or a Jellyfin or Emby library loads it once instead
  of two or three times. A Jellyfin show or season that reports no count no longer reads "0
  seasons", as in Emby.
- **The Library's Folders tab shows track titles without the artist** — in Classic, Modern and
  Windows Media Player skins each track read "Artist - Title", repeating the Artist column (#542).
- **Local search results show track titles without the artist** — the Tracks section of a Library
  search read "Artist - Title" beside the Artist column, in every skin.
- **Folders and files in the Folders tab sort numbers by value** — as Finder does, so `2` comes
  before `10` instead of `1, 10, 100, 11, 2` (#543).

**Playback and queue**
- **Reference Tuning and the Equalizer shape streamed audio as they do local files** — on a
  server or radio stream the pitch shift now comes before the Equalizer, as it already did for
  local files, so the same EQ curve lands on the same notes whichever source is playing.
- **A queue change no longer keeps an old selection** — in Windows Media Player and Winamp Modern
  skins, adding to, sorting or replacing the queue now moves the selection to the playing track, as
  Classic and Original skins already did. Before, rows selected in the old queue stayed selected.
- **Sorting a cue sheet's tracks keeps the playing track** — Reverse, Sort and Randomize on a queue
  holding several tracks of one cue sheet marked the first of them as playing, though the track you
  were hearing played on.
- **Rip and EQ Cast progress shows in a NullPlayer notification panel** — it moved off the main
  window, where it was drawn over skin art or onto empty space in Winamp Modern, Windows Media
  Player and Audion skins, into a small panel at the top-right of the screen. A rip and an EQ Cast
  render running together each get their own row instead of overwriting one another, and the
  panel's chevron collapses it to one line.
- **Clicking empty source-bar space in the Library no longer picks a library** — the `Lib:` name's
  click target ran on past the name to the buttons at the right; it now ends where the name does.
- **Relaunching keeps the skin family and skin you were in** — a launch could switch back to the
  family or skin the saved session was last written in, so quitting in Original-Metal could reopen
  in Original when the session had not been saved since the switch (a force quit or crash inside
  the autosave interval, or a run with Save State on Quit off).
- **A queue right-click acts on the row you clicked** — in Classic and Original skins, right-clicking
  a row outside the selection now selects it first, as Windows Media Player skins already did.
  Before, the menu acted on whatever was selected.
- **Alienware-family WMP skins frame NullPlayer's own windows cleanly** — under `ALXMorph` and
  `AlienMorph`, windows such as Sonos Rooms no longer show a stray line and bar in the middle or
  lighter bands down both sides, and `Alienware Invader`'s left border no longer breaks partway down.

### Build and internals

- **`build_dmg.sh` signs and notarizes** — it signs with a Developer ID and the hardened runtime
  when `DEVELOPER_ID` is set, and notarizes and staples the DMG when `NOTARY_PROFILE` names a
  `notarytool` keychain profile. Without them it still builds the ad-hoc signed DMG.

## 0.32.2

- **Classic skins default the main window to the Classic analyzer** — the main window's
  visualizer now starts on Classic instead of vis_classic, and launching or picking a Classic
  skin no longer resets a mode you chose. A visualization reset still restores Classic.
- **Classic skins with 32-bit bitmaps no longer click through to the desktop** — skins such as
  Donkey Kong Handheld, whose images are saved as 32-bit BMPs, drew normally but let every click
  on the main window fall through to whatever was behind it. NullPlayer read the bitmap's unused
  fourth byte as transparency; it now ignores it, as Winamp does.
- **Classic skins no longer show placeholder paint beside the display** — skins such as Large
  Image showed bright green bars at the clutterbar and behind the cast indicator; the main
  window now draws the skin's clutterbar strip and the mono slot's background, as Winamp does.
- **Next Skin and Previous Skin shortcuts** — Cmd+] and Cmd+[ step through the current skin
  family's installed skins, wrapping at either end. Both are also in the Skins menu.

## 0.32.1

- **Audion faces no longer draw a hard outline around their shadow** — faces that paint their
  own soft drop shadow, such as BBX • MERCURY™ m2 and Audion XP 1, showed a thin dark line
  around the outer edge of that shadow, because macOS traced it as the window's outline. Faces
  now cast NullPlayer's own shadow, taken from the face's pixels, with no outline.
- **One drop shadow for every skin, under one switch** — Classic, Original, Audion faces and
  every NullPlayer window beside them (playlist, equalizer, Library Browser, the visualizers,
  video) now cast the same soft shadow `.wal` and `.wmz` skins already had, and **Window
  Shadows** in the right-click menu turns it on or off in every skin family.
- **A seamless Original stack casts one shadow** — windows docked together in a seamless skin
  such as NeonWave floated with no shadow at all. The stack now casts one shadow around its
  combined outline, with nothing along the seams, and a window pulled off gets its own back.
- **About window links to nullplayer.fyi** — a new website button sits above GitHub, LinkedIn
  and Reddit, which now carry their logos; the button text and the GitHub star line are no
  longer dark-on-dark.

## 0.32.0

### New features

**Audion faces**
- Support for **Panic Audion** faces. Skins › Audion Faces › Get More Faces... downloads Panic's
  archive; **Load Face...** installs a face folder or `.zip`. Rendered by a port of Panic's
  FaceKit viewer, at any UI Size.
- All face buttons are wired, including ones Panic's viewer left inert: menu → playlist, mode →
  Library Browser, eject → open files, info → track/face credits, volume and clock → sliders.
- Playlist, EQ, Library Browser and visualizer windows take the face's colours and dock to it.
  See `skills/audion-face-guide/reference/user-guide.md`.

**Art window**
- The Library Browser's ART view is now a standalone **Art** window (Windows → Art, or **AR** on
  Original). Follows the playing track, docks under the player, sizes to the cover.
- Click to rate, double-click to cycle embedded pictures, **V** for the 30 audio-reactive effects
  (formerly VIS), **F** for fullscreen. Persists across launches; framed by Winamp Modern skins.
- Radio station logos show as station art, including in Control Center.

**Library Browser**
- View switcher in the source bar: **List**, **Flow** (Cover Flow) and **Tiles**. Tiles is an art
  grid with keyboard navigation, the row context menu, and a **‹ Back** tile. Movies, shows and
  seasons use poster-shaped tiles. Selection is kept when switching; the choice persists.
- A–Z index works in Flow and Tiles.
- Album screen from Flow/Tiles: cover, metadata, review (Plex/Jellyfin/Emby), **▶ Play** and the
  track list over the artist image.
- Round art thumbnails on every row for every source and skin, with a hover preview. Thumbnails
  prefetch ahead of scrolling and are cached on disk.
- Movies, episodes, seasons and shows get **Play / Play and Replace Queue / Play Next / Add to
  Queue** (Plex, Jellyfin, Emby, local). Seasons and shows queue episodes in order.

**YouTube**
- The **Search** tab searches YouTube channels by name (@handle, subscriber count, upload preview,
  subscribe on double-click). Already-followed channels are marked ✓.
- **Art** column with video thumbnails, channel avatars, and art behind the list. Downloads embed a
  square-cropped thumbnail as cover art (video downloads had none before).
- Per-video **Audio** and **Video** submenus. The chosen form downloads on demand, then plays or
  queues. Both forms can coexist; **Show in Finder** / **Remove Audio File** / **Remove Video
  File** manage them. Replaces "Download & Play".
- Format setting split in two. Audio: FLAC, ALAC, MP3 320/256/192/128, AAC 256/192/128, or the
  original AAC/Opus stream with no re-encode. Video: 360p through 2160p, or Best Available (VP9/AV1
  above 1080p). Old settings migrate (MP3 High → 320, MP3 Low → 128).
- Local search includes a **YouTube** section (matching subscribed channels and downloaded videos),
  without querying YouTube. Downloads already listed under Tracks or an expanded channel are not
  duplicated.

**Branding**
- New app icon by Allan Nyholm Nielsen ([#488](https://github.com/ad-repo/nullplayer/issues/488)).

### Changes

- **Unified play menu.** Tracks, albums, artists, playlists, playlist entries and local folders
  offer **Play**, **Play and Replace Queue**, **Play Next** and **Add to Queue** on every source.
  **Add to Playlist** is removed (including from YouTube and Plex video menus); **Add to Queue**
  starts playback on an empty queue. **Shift+Enter** / **Option+Enter** match Play Next / Add to
  Queue. Artists play album by album, oldest first; a newer Play supersedes a pending server fetch.
- **Remember State on Quit** is on by default. Session state is also autosaved every few seconds
  and before sleep, so it survives crashes, kills and power loss.
- Classic (10-band) and Original/Metal (21-band) EQs persist separately. Switching between them no
  longer degrades the curve.
- Double-clicking a movie or episode inserts it into the playlist after the current track instead
  of playing standalone. Casts keep show name and artwork. About Playing on Plex films lists IMDB
  and TMDB ids.
- Playlist videos use the ▶ glyph instead of "[V]" (Classic, Original, Metal).
- YouTube rows mark downloaded forms as ♫ (audio) and/or ▶ (video) instead of ⬇. Sorting, A–Z and
  type-to-find ignore the marks.
- YouTube channel upload lists are cached (memory and disk) and refetched after an hour, on a larger
  **Videos per Channel**, or on **Refresh**.
- Double-clicking a YouTube video plays it when exactly one form is downloaded; otherwise it opens
  the Audio/Video menu.
- Item count moved into the source bar label ("Lib: Music (1110 items)"). Original/Metal browsers
  get an F5 refresh button styled like the view icons.
- Library Browser column headings follow expansion (artist → album → track columns), values align
  under the right headings, and the column menu lists only visible columns. Emby/Jellyfin artists
  show real album counts and genres; Emby/Jellyfin albums show genres.
- Plex smart playlists over a deleted library report that the library is gone instead of
  *Server error: 404*.

### Fixes

**Video playback**
- Videos on Retina screens could render in the bottom-left quarter or show only a cropped corner.
- With Sweet Fades or Gapless on, a video following a song played audio-only.
- The playlist stalled after a video ended (except in WMP skins). It now advances, and stops at the
  end with Repeat off.
- Double-clicking a song while a video played closed the video and played nothing.
- Playlist videos opened twice, sending Plex a spurious stop at 0:00.
- Unopenable films left a black window at 0:00. They are now skipped with a marquee message; a
  missing folder stops playback.
- A film after a song or station inherited that track's elapsed time.
- Pausing a film and pressing ←/→ twice moved only 10 s instead of 20 s.
- Video keys (Space, ←/→, F, Esc) didn't reach the video window in Classic, Original and Metal,
  or films embedded in WMP and Winamp Modern skins. Esc no longer stops a film in WMP skins.
- WMP skins: Return replayed a film from the start because focus stayed on the Library Browser.
- WMP and Winamp Modern skins lost keyboard focus after leaving film fullscreen.
- Winamp Modern **Add Files** / **Add Directory** / **Load Playlist** rejected video files.

**Playback and streaming**
- A server or radio stream started after a Sweet Fades crossfade played over the previous local
  song; Play Now during a stream crossfade was overridden when the fade finished.
- Starting a local file over a stream left the player showing stopped at 0:00.
- Double-clicking a video while music played also started the next song in the background.
- CLI: `--source radio --station … --cast …` played locally instead of casting. Quitting a CLI cast
  (`q`, Ctrl-C, kill) now stops the device.

**Media servers**
- Emby rejected all now-playing and progress reports.
- Emby/Jellyfin films opened a second, audio now-playing session.
- Plex stop reports carried the wrong (or no) duration when switching films or tracks.
- Plex songs cast to TV/DLNA now send artwork.
- Queued episodes repeated the show name, and queued Plex movies were prefixed with the studio.

**Library Browser**
- The last row was hidden below the list when a column header was shown (and behind the offline
  banner in Original skins). Clicking that banner no longer selects the row under it.
- Return/Esc on the album screen needed an extra click before keys worked.
- Local search titles for YouTube videos varied when audio and video were saved under different
  titles.
- In the classic browser, **Play Movie** / **Play Episode** on local videos did nothing.
- Library Browser F5 sat 50pt in from the edge in Audion, WMP and Winamp Modern frames.

**Skins**
- Art window ratings were lost on Esc, close, or a track change within 0.5 s, and offered stars
  for files outside the library. With **Hide Title Bars** or in WMP skins it opened with a black
  band.
- Selected playlist row drew white-on-white in light Winamp Modern and WMP skins.

### Build and internals

- Build scripts support Swift 6.4: they use SwiftPM's native build system when available and query
  SwiftPM for the product path instead of assuming it.
- Shader lookup is unified, fixing the missing Original skin glow under Swift 6.4's default build
  system (release builds were unaffected).
- All Library Browsers read per-tab sort from one shared, persisted store.
- Plex artists (browser) and movies/TV (CLI) use the same pager as albums.

**Media servers**
- Emby and Jellyfin songs showed no cover art when the art was on the album rather than the track,
  including after a restored session. They now show the album's cover in Control Center, skins,
  playlists, casts and the CLI.
- An Emby album with no cover of its own showed none in the Library Browser. It now shows the
  track picture Emby uses for it, and both Library Browsers resolve every server thumbnail the same
  way as the rest of the app.

**Skins**
- Beside an Audion face or a WMP skin, the playlist could not be resized to the player's width: it
  stepped in 25-pixel increments and stopped at the Classic minimum. It now resizes freely.

## 0.31.4

- **Each library tab keeps its own sort** — choosing a sort in the Library Browser, from the Sort
  menu or by clicking a column header, used to re-sort every tab: "Recently Added" on Albums also
  re-ordered Artists and Playlists. Each tab now remembers its own sort, across launches too, in
  every skin family. Tabs start from the sort you had before.
- **Plex Albums tab sorts the whole library** — opening the Library Browser straight onto Albums
  loaded only the first 500 Plex albums, so "Recently Added" showed the newest of an alphabetical
  slice until you visited Artists and came back. Albums, Movies and TV now load every item, however
  large the library.
- **Search lists every album by the artist you searched for** — searching a Plex, Subsonic,
  Jellyfin or Emby library for an artist showed only some of their albums: 34 of 53 on Plex, 19 of
  74 on Subsonic, 5 of 54 on Emby. Search now lists the same albums as the artist's own row for
  the first ten artists it matches. On Plex, music results stay in the library you are browsing
  instead of filling up with copies from your other libraries, and separate releases that share a
  title are no longer merged. Local search also finds albums whose tracks have no album-artist tag.
- **Jellyfin connects again on newer servers** — the Jellyfin source showed a connection error even
  though **Test** in the server manager succeeded, because newer Jellyfin servers reject the older
  way NullPlayer sent its sign-in token. The token now goes the way Jellyfin expects, so libraries
  load and play again.

## 0.31.3

- **Classic main window no longer smears when resized** — dragging the Classic main window by its
  edge left the old picture in place: the time, visualizer and position bar repainted at the new
  size over it, so the window trailed copies of itself and the position bar stretched across them.
  It now redraws in full at every size.

## 0.31.2

- **Drop shadows for Windows Media Player and Modern skins** — `.wmz` and `.wal` skin windows had no
  shadow at all, so they looked cut out and flat next to the rest of the app. Every skin window now
  casts a soft macOS-style shadow that follows the skin's own shape, including drawers, panes and
  layout switches, and stays put while you drag. Animated parts such as Anaheim's flapping ears do
  not leave a ghost behind. **Windows > Window Shadows** turns it off. Classic and Original windows
  are unchanged.
- **Picking a skin always switches to its family** — choosing a skin from any family's list in the
  Skins menu, or loading one with that family's **Load Skin...**, now switches to that family
  straight away, whatever is on screen. Before, a Classic skin picked while a Media Player or
  Modern skin was showing, or any Modern skin picked from another family, was only remembered
  until **Switch to …** was used. **Switch to …** stays as the one-click way back to a family's
  last skin.
- **Smoother edges on shaped Windows Media Player skins** — a skin cut out by a colour key no
  longer has a stair-stepped outline. Its edge is now traced and smoothed along its length, so
  curves and slopes are antialiased on Retina and non-Retina screens alike. Thin lines, small gaps
  and square corners keep their shape exactly, and the skin's own artwork is left as drawn.
- **The library no longer opens in a tiny window on some Modern skins** — skins such as Anaheim
  Player 01 and Itemskin opened the Library Browser 260–330 wide, too narrow for its tabs and
  columns. A Modern skin's library window now has a minimum width that fits the browser, whether
  the skin declares a smaller size or its own script shrinks the window. Other windows, and
  Classic and Original skins, are unchanged.
- **Docked windows drag smoothly** — in every skin family, a quick drag of the player with a
  window docked to it moved in jerky 16 pt jumps, because the player kept snapping to the docked
  window riding along with it. It now follows the pointer. On Modern skins that draw a window's
  border as a separate window, such as Pure Inspired and Itemskin, the border no longer pulls away
  from the window's contents while you drag, and dragging such a window on its own is smooth too.
  Skin window shadows also cost less on every drag step.
- **Switching Modern skins no longer shows the spinning cursor** — changing from one `.wal` skin to
  another froze the app for two to three seconds, long enough for macOS to show the beachball
  under the loading animation. The switch now takes about half the time or less: switching to
  cPro Bento went from 2 seconds to half a second, and to Big Bento Modern from 3 seconds to
  1.5. Classic, Original and Media Player skins are unchanged.

## 0.31.1

- **Sonos group volume keeps each room's level** — after changing one room's volume in a multi-room
  cast, the main window's volume control put the rooms back to their old balance. It now keeps the
  new balance and moves every room from there.
- **Classic windows close again on macOS 27** — the close button in the top-right corner of a
  Classic window (and of the Classic-style windows a `.wal` or `.wmz` skin opens beside it) showed
  a resize cursor and ignored the click, because macOS 27 took the press for its own window resize.
  These windows now do all edge resizing themselves, on the same edges and margins as before, and
  library-browser fullscreen still fills the screen.

## 0.31.0

- **Windows Media Player `.wmz` skins** — a new Windows Media Player mode that runs real WMP 9-12 era
  skins natively on macOS. Skins look and behave like themselves: their own artwork, shaped windows,
  animations, hover and pressed states, tooltips, fonts, drawers and multiple views, with the skin's
  own JScript running in a sandboxed session so its buttons, sliders, timers, keyboard shortcuts and
  readouts work the way they do in Windows.
- **SRS audio enhancements for every skin** — the WOW Effect, TruBass and Headphones settings that
  came with Windows Media Player skins are now global playback options under **Playback Options ▸
  SRS**, work in every skin, and are remembered across launches. A `.wmz` skin's own SRS controls
  drive the same settings.
  - **WOW Effect** widens the stereo image, pushing sound out beyond the speakers while leaving
    centred vocals and deep bass where they are.
  - **TruBass** adds a fuller, deeper low end by enhancing the bass already in the music, without
    simply turning up the lowest frequencies.
  - **Headphones** tunes TruBass for headphones instead of speakers.
- **Sonos Rooms window with per-room volume** — a new dockable **Sonos Rooms** window lists every
  Sonos room NullPlayer has discovered, with a checkbox to include it in the cast and its own volume
  slider, so each room can be set independently instead of only through the group volume. The list
  scrolls for any number of rooms, with **Refresh** and **Start/Stop Casting** always visible at the
  bottom. Open it from **Windows → Sonos Rooms** or **Output → Sonos → Sonos Rooms…**; the existing
  Sonos submenu still works as before and shares the same room selection. The window docks, resizes
  and restores like the other windows, follows Compact Mode, and is skinned in Classic, Original,
  Original-Metal and Winamp Modern (`.wal`) skins. The player's main volume slider still controls
  the whole group.
- **Server credentials no longer appear in logs** — playback, artwork, radio and casting diagnostics
  could record access tokens in full URLs and error messages (for example a Plex `X-Plex-Token`, or
  a Jellyfin or Emby `api_key` when playing video). Credentials are now redacted from logs across
  Plex, Subsonic/Navidrome, Jellyfin, Emby, radio and casting, and casting failure alerts no longer
  show raw error details.
- **Local playback recovers after a long idle** — after the Mac sat idle for a long time, local
  playback could get stuck, silently retrying a broken audio engine every quarter-second. NullPlayer
  now rebuilds the audio engine instead, restoring your output device (falling back to the system
  default if it is gone), EQ and pitch settings, and resuming the loaded track where it was. Retries
  back off and stop after six attempts; pressing Play or changing the output device tries again.
  Pausing or stopping during recovery is respected, and streaming playback is unaffected.
- **One unreadable file no longer stops the playlist** — playback skips past it to the next track,
  and the error now appears in the Modern and Winamp Modern main windows, not only Classic. A track
  on a disconnected NAS still stops playback, as before, instead of starting some other track.
- **Sonos no longer receives audio above its 48 kHz limit** — the compatibility gate now rejects
  any track with a known or resolved sample rate above 48 kHz, even when its URL extension or MIME
  type is unrecognized. Local files with unusual extensions are probed before casting, and Plex
  tracks with missing rate metadata are resolved from the server (GH #422).
- **Local library copes with moved folders and missing files** — **Library → Find Missing Files…**
  finds a watch folder that has moved (for example when iCloud Drive is turned off and its files
  land in `~/iCloud Drive (Archive)`), shows where it went, and re-points it on your say-so, keeping
  play counts and ratings. It then offers to forget tracks whose files are genuinely deleted;
  anything on a disconnected drive or unmounted share is always left alone.
- **Playlists with relative paths play again** — `.m3u` and `.pls` entries written as bare file
  names or paths next to the playlist were being read as web addresses and could not play.
- **Waveforms appear much sooner** — the waveform window builds a track's waveform about 20 times
  faster the first time it is opened, so a long local track or a Plex track that used to take up to
  half a minute now shows almost at once (a server track still has to download first). Switching
  skins or reopening the window while a waveform is still being built no longer starts it again.
- **Download your complete Play History as a CSV** — the Library Data and Play History views now
  include a download button that exports every recorded event, including older and skipped plays,
  rather than only the 200 recent entries visible in the table. Available in every UI mode.
- **Minimize All minimizes every window** — **Windows → Minimize All Windows** and Classic's
  minimize button left any window not docked to the player on screen, and Sonos Rooms (and every
  Original-skin side window) never minimized even when docked. Every open window now goes to the
  Dock, in every skin mode, and restoring the player brings them all back.
- **Windows reopen where you left them** — the library browser and the visualizer window once again
  come back where you moved them when closed and reopened, instead of snapping back beside the player.
  In Windows Media Player and Winamp Modern skins, the spectrum and audio analyzers, PeppyMeter, Flow,
  Cava, waveform, Sonos Rooms and the fallback playlist and equalizer do the same, and closing one no
  longer moves the others. Classic and Original keep their stacked layout.
- **Visualizations take their colours from Winamp Modern and Windows Media Player skins** — with a
  `.wal` or `.wmz` skin, the Cava, Spectrum Analyzer and Waveform windows now take their default
  colours from the skin, as they already do in Classic and Original. So does Cava in a Windows Media
  Player skin's visualization area. A colour preset you pick still wins, and **Match Skin** goes back
  to the skin's colours. In the Waveform window the playhead now always stands out from the played
  part.
- **vis_classic profiles show their real colours** — every bundled vis_classic profile was being
  drawn with red and blue swapped, so "Flames" came out blue and "Default Red & Yellow" blue and
  cyan. They now look as their authors intended, in every skin; the Metal profiles look the same as
  before. This changes the look of Classic's default, "Purple Neon".
- **vis_classic picks a profile to suit the skin** — in Winamp Modern and Windows Media Player skins,
  vis_classic in the Spectrum Analyzer, in a `.wal` skin's own visualizer and in a `.wmz` skin's
  visualization area now starts on the bundled profile whose colours are closest to the skin's,
  instead of Classic's "Purple Neon". A profile you choose yourself is kept until you switch skins,
  and resetting visualizations goes back to the skin's match. The first launch after updating
  replaces your current vis_classic profile in these skins once.
- **The listening heatmap matches your skin** — the heatmap in the library's Data tab now takes its
  colours from the current skin in every skin mode instead of always using GitHub green, and follows
  a Winamp Modern or Windows Media Player skin's colour theme when you switch it. Switching colour
  theme now recolours the rest of the Data tab too.
- **One layout for every skin menu** — every skin family's menu now puts its options first and its
  skins after a single divider. The options open with **Load Skin...**, **Get More Skins...** and
  **Open Skins Folder...** in the same wording everywhere, followed by **Remove “name”...**, which
  every family now has: it moves the current skin to the Trash (Windows Media Player deletes its
  installed copy, never your download) and falls back to the built-in skin. Windows Media Player
  gains a **Get More Skins...** link to the Internet Archive's WMP skins collection, and Classic gains
  **Open Skins Folder...**. The separate **Default Skin** entries and Windows Media Player's **Save
  Compatibility Report...** are gone.
- **Winamp Modern skins with hidden windows use far less CPU** — a skin's closed windows no longer redraw in the background. The WMP11-BlueVU skin's VU meters had been animating unseen, costing about a third of the app's main thread while music played.
- **Winamp Modern VU needles use less CPU and look sharper** — skins that rotate artwork, such as the swinging needles in WMP11-BlueVU's VU Meters, now draw it in a single step instead of recalculating every pixel, which roughly halves the app's main-thread load while the meters are open.
- **Winamp Modern skins with an animated level meter use less CPU** — a skin that steps an animated meter many times a second (WMP11-BlueVU's beat display) now redraws just that meter instead of the whole player window.
- **Glossy frames for Winamp Modern fallback windows** — when a Winamp Modern (`.wal`) skin has no
  window frame of its own for NullPlayer's windows (the analyzers, Cava, Flow, PeppyMeter, waveform,
  library, playlist, equalizer and Sonos Rooms), they now wear the same glossy, title-bar-free frame
  in the skin's colours that Windows Media Player skins use, with the close button in the top-right
  corner. Skins that supply their own frames are unchanged. ClassicPro skins whose frame is only
  borrowed tooltip artwork (the cream box with `~` and `x`) now count as having no frame, so their
  windows match the player too.
- **Clicking any Winamp Modern window brings them all forward** — clicking one `.wal` window now
  raises every one of the skin's windows and NullPlayer's own, even when you click in from another
  app, the way Windows Media Player skins already did.
- **Winamp Modern windows no longer pile up when you change UI Size** — changing the UI size with a `.wal` skin left its windows on top of each other: the equalizer slid up into the player, and the playlist sat over the equalizer. The windows are now laid out again around the player after every UI Size change, the same way Snap To Default arranges them.
- **Winamp Modern windows no longer reopen on top of each other** — in a `.wal` skin, closing a window such as the equalizer and then opening another could put the new one in the closed window's place. Reopening the first window then covered it completely. A reopened window now keeps its old position only if nothing has been put there since, and otherwise finds a free spot. A window you moved yourself still reopens where you left it.
- **Winamp Modern windows no longer open on top of the player when the screen runs out** — with a large UI Size and the player in the middle of the screen, a wide window such as the library had no room on the player's right, so it was pulled back over the player. It now goes into the empty space to the player's left. If it fits on neither side, it is placed where it covers the least.
- **Closing a Winamp Modern window no longer moves the one below it** — in a `.wal` skin, closing a window such as the Spectrum Analyzer from the Windows menu slid the window under it up into its place. Reopening the first window then put it right on top. The other windows now stay where they are.
- **Winamp Modern windows open right under the one above** — in a `.wal` skin, opening a window from the Windows menu while another was open under the player could leave a large empty gap between them. On Sony_Walkman, the playlist opened well below the equalizer. It now opens directly beneath it. Windows Media Player skins get the same fix.
- **The library stays docked to a Winamp Modern player** — in the `.wal` skins that use NullPlayer's own library window, such as Sony_Walkman and Winamp 3.0 Default, opening a window such as Cava could push the library a few pixels away from the player, leaving a gap. The library now stays where it is. Classic and Original skins are unchanged: there, the library still grows and shrinks with the windows stacked under the player.
- **No more unreadable library text in Winamp Modern skins** — NullPlayer's own library and windows
  inside a Winamp Modern skin now always draw their text in a colour that can be read on the
  background. cPro-Bento's Bafana theme drew the source name, item count and selected tab black on
  black; 19 skins in all get more readable text, using the skin's own colours wherever one works.
  Colours you set yourself in Skin Colors are still drawn as chosen.
- **Winamp Modern skins without a transparency setting now draw as Winamp does** — a skin window that doesn't ask for see-through edges now gets a solid shape: its outline is cut from the artwork and the translucent parts inside are drawn over black. Before, those parts let the desktop show through. You'll see this mostly in notification pop-ups and a few shaped players such as Wiimote and PokemonDS. Skins that ask for soft edges, including every one with a drop shadow, look the same as before.
- **No more hairline seams in Winamp Modern skins at in-between UI sizes** — at UI sizes such as 105% or 125% on a Retina display, thin light lines could show where the pieces of a skin's frame and panels meet. The pieces now meet exactly, so the lines are gone. Sliders, knobs and progress bars placed between whole pixels now also sit on a whole pixel.
- **No more see-through gaps inside Winamp Modern skin windows** — in the WMP11-BlueVU skin, a thin band of desktop showed between the VU Meters' artwork and the window frame. The About and library windows had the same problem across larger areas. Empty space inside a skin's standard window frame is now filled black, as it is in Winamp.
- **Drag a Winamp Modern player by its library or video** — in skins that show the media library or
  a video inside the player, dragging the empty space below the library's list, or the video
  picture itself, now moves the window.
- **Cover Flow stays inside the library window** — the stacked covers at either side of the
  carousel no longer spill over the library browser's border, in every skin mode.
- **New "Red" vis_classic profile** — a single-colour red to go with "Green".
- **Big Bento Modern's small visualizer plays** — with the Multi Content View's mini visualization
  pane turned on, the pane now shows the visualization as soon as the player opens, instead of
  staying black.
- **Song titles show in more Winamp Modern skins** — Shield Amp and Ebonite now show the playing
  track's title in their song display, which was blank. A skin script that divides by zero now
  carries on instead of stopping, as it would in Winamp.
- **Song tickers scroll in Shield Amp and Ebonite** — a long title now scrolls across the song
  display at Winamp's speed instead of standing still, and stays inside the display instead of
  running over the rest of the player.
- **ClassicPro track info shows up** — in ClassicPro-based Winamp Modern skins such as cPro2 Dark
  Aluminum, the track-info panel under the library now lists the playing track's title, artist,
  rating, decoder, file size, filename and format instead of staying empty.
- **ClassicPro's Now Playing widget shows the song straight away** — opening the Now Playing
  widget while a track plays now shows its title, artist and album at once, instead of staying
  blank until the next track.
- **Itemskin's volume control works** — in the Itemskin Winamp Modern skin, clicking or dragging the volume bar did nothing, so a volume stuck at zero could not be raised and the skin played silently. The bar now responds anywhere along its length, and the seek bar shows the song's progress instead of the volume. BLAKK's seek bars and Bio-Nid's volume knob also respond to clicks now.
- **Itemskin's windows stay where they are placed** — in the Itemskin Winamp Modern skin, opening the Spectrum Analyzer or Waveform put it mostly below the bottom of the screen, and changing the UI Size could pull the playlist, library or a visualizer window back to where it had been, on top of its neighbours. Each window now opens in its own free spot and keeps it, with the skin's frame drawn around it.
- **No black bar on Itemskin's NullPlayer windows** — in the Itemskin Winamp Modern skin, windows such as the Spectrum Analyzer and Waveform had an empty black bar across the top of the frame, left where the skin's own visualizer buttons go. The bar is gone and the windows are that much shorter.
- **Defix's detached visualizer can be reattached** — in the Defix Hi-END 200 Winamp Modern skin,
  the detached visualizer window's **Reattach Visualizer** and **Random** buttons now work. The
  window's button bar shows while the window is focused and hides otherwise, as the skin intends.
  The same fix stops S7Reflex drawing its stereo and mono indicators on top of each other, and
  lines up the titlebar streaks in winampmodern566.
- **Winamp Modern 5.66's menu bar works** — File, Play, Options, View and Help in the
  winampmodern566 skin now open their menus when clicked; before, clicking them did nothing.
- **winampmodern566's menu bar lights up** — in the winampmodern566 Winamp Modern skin, pointing at
  File, Play, Options, View or Help now highlights the entry, and it shows as pressed while its menu
  is open.
- **winampmodern566's Album Art window can be reopened** — the skin's album art window is now
  listed in the **Windows** menu. Once it was closed, the skin's own Alt+A shortcut was the only
  way to bring it back.
- **Developer tooling: window census** — a new script,
  `skills/app-control/scripts/window-census.sh`, measures where each of NullPlayer's windows opens
  and how big it is for every installed skin (Classic, Original, Metal, Winamp Modern and Windows
  Media Player), and writes the results to spreadsheet-ready tables. Each skin is measured from the
  same saved settings, so one skin's window sizes do not carry over to the next. The app itself is
  unchanged.
- **Windows Media Player skins: no more gaps in window borders** — NullPlayer's own windows (the
  library, PeppyMeter, the analyzers and the rest) could show see-through seams in the border they
  borrow from a `.wmz` skin: a widening column in Crimson Skies' and T3 Skynet's top and bottom bars,
  a broken top edge and missing right side in WALL-E's white theme, and a strip under the bottom
  edge in Kids. Those borders now close. A one-pixel seam down both bars of Crimson Skies' own
  playlist on Retina displays is gone too.
- **Library tracks play on double-click, once** — in the Classic and Windows Media Player library,
  a single click played a track and a double-click played it three times, leaving three copies in
  the playlist. A single click now selects and a double-click plays, as in the Original library.
- **A track that can't be played now says so** — double-clicking a track whose file has been moved
  or deleted, or whose drive is disconnected, looked like nothing happened. It now shows an alert
  naming the file, in every skin mode, and no longer leaves a dead copy in the playlist on every
  try. Windows Media Player skins also show the failure in their status line and title, as the
  other modes already did in their marquee.
- **Playing locally after a cast** — after Stop Casting, pressing Play on a local file ran the
  clock with no sound; it now plays from the start, as after Stop, and a track picked during the
  cast is the one that plays. If the Mac's audio output changed during the cast, a Play Now right
  after it ended could leave nothing playing or resume the track from before the cast; it now plays
  the track you picked, and if that file can't be opened it is reported and taken back out of the
  playlist instead of the next queued track starting.
- **Cue tracks keep their place** — connecting headphones or switching the output device while a
  cue-sheet track played jumped into the album's first track at the same time, and Stop sent a cue
  track back to the start of the whole file; both now stay within the track.
- **Quieter logs** — the cast-device discovery refresh no longer writes to the log every few
  seconds; set `NULLPLAYER_CAST_DISCOVERY_LOG` to bring it back.
- **Developer tooling: playback snapshot** — `skills/app-control/scripts/playback-snapshot.sh`
  prints what a running debug build's player, audio output and cast session are doing, including
  a measured output level, so a silent-playback report can be diagnosed without a rebuild. Debug
  builds only; the app itself is unchanged.
- **Winamp Modern: framed windows resize by their frame** — on skins that draw a window's frame
  separately from its contents (Itemskin, MoonLight, K-jr, Pure Inspired, Ebonite), dragging the
  frame's edge or corner either snapped straight back or stretched the frame and left the contents
  behind, and on Itemskin worked only while a second window such as PeppyMeter was open. The frame
  and its contents now resize together, and dragging a top edge moves the top edge. A window
  resized while nothing is playing also re-lays out at once (ClassicPro's logo, tabs and equalizer
  stayed where they were).
- **Winamp Modern: resizing a window no longer resizes its text** — with Text Size on Auto, the
  embedded playlist and library text grew and shrank with the window. Auto now picks the size
  from the size the skin designed the window at and keeps it; use Text Size to change it.
- **Winamp Modern: framed windows keep their size at every UI Size** — at a UI Size such as 105%,
  115% or 125%, a window whose frame is drawn separately (Ebonite, Itemskin, K-jr, Pure Inspired)
  settled a point wider or taller than its own frame, shrank by itself after being dragged, and
  came back smaller after a trip through the UI Size menu. Frame and contents now stay the same
  size, and a window returns to the size it left at.

## 0.30.0

### New Features

- **Winamp 5.x "Modern" skins now run in NullPlayer** — a fourth skin family, alongside Classic,
  Original and Original-Metal. NullPlayer now loads and runs real Winamp 5.x modern skins — the
  `.wal` files people have been making since the mid-2000s — natively on macOS, with no Winamp
  install, plugin, or original application asset involved. Choose one from **Skins → Modern**, or
  add your own with **Skins → Modern → Import .wal Skin…**.

  A `.wal` skin is much more than artwork: it ships its own window layouts, its own scripted
  behaviour, and its own idea of where everything belongs. NullPlayer runs that, rather than an
  approximation of it. You get the skin's own frames, buttons, sliders, animations and colour
  themes; its playlist, equalizer, library and video surfaces drawn where the skin puts them,
  embedded in the player instead of in separate NullPlayer windows; its tabs, drawers, config
  screens and right-click menus, driven by the skin's own scripts; its About page; and its
  visualization box, which can show an oscilloscope, the spectrum analyzer, Cava or vis_classic.
  Skins resize and dock like any other NullPlayer window, and per-skin settings — text size, colour
  theme, waveform seeker — are remembered separately for each skin.

  Skins built on the **ClassicPro** engine work too: point NullPlayer at the ClassicPro plugin
  installer once, with **Skins → Modern → Import ClassicPro Engine…**, and it unpacks what it needs
  internally.

  Some skins reach for features that do not exist on macOS, or that NullPlayer does not implement
  yet. A skin that does degrades to a sensible fallback rather than refusing to load.

- **Cover Flow in the Library browser** — a new **FLOW** toggle in the source bar turns the current library list into a 3D, horizontally-scrolling wall of artwork, available in all three skin families (Original, Original-Metal, Classic) and across music, Movies, and TV Shows. It's a visual lens over whatever you're browsing: scroll or use the arrow keys to flip through covers, the centered item's name stays directly beneath the carousel, and a wider window fans out more covers. Clicking a **container** enters it and shows its contents, with a **‹ Back** cover to step out — folder/subfolder, artist→album, and show→season→episode navigation all work to any depth. Clicking an **album** plays the whole album; clicking a **track**, **movie**, or **episode** plays it. In Original/Original-Metal the covers float above the Library window's Cava/art backdrop, honoring whatever backdrop mode you've set.
- **Compact window can now show the playlist** — a Library | Playlist toggle at the bottom of the Compact window switches its content between the library browser and the current playlist, so you can view and edit what's playing without opening the full Playlist window. Double-click a track to play it; selection, scrolling, and live now-playing highlight all work in place. The choice is remembered across launches and is available in all three skin families (Original, Original-Metal, Classic). In Original/Original-Metal the playlist is translucent so the Cava/art backdrop shows through it just like the library list.

### Bug Fixes

- **A film watched to the end is now marked watched on Plex, Jellyfin and Emby** — and a queued
  video playlist moves on to the next film by itself. The video engine reports a film running out as
  a pause rather than as an ending, and NullPlayer was taking it at its word: the server was told the
  film had been *paused* at 100% and never that it had been finished, so it stayed unwatched, nothing
  was recorded, and a queued film simply sat there instead of starting the next one. This affected
  every video, local or streamed.

- **The transport resets when a film finishes** — in every skin mode. A film that had played to its
  end went on counting as the thing the player was playing: the readout kept its title, the position
  bar stayed parked at the end, and the play, stop and seek controls went on driving a film that was
  over, so the player could not be handed back to your music without closing the video window. The
  picture stays where it is, on its last frame, and can be played again from the start.

- **Switching skin family no longer leaves the player at the old skin's size** — going from a Winamp
  5.x modern skin to a Classic one left the classic player squeezed into the outgoing skin's window,
  drawing its artwork shrunk inside a box the wrong shape ("the main window is tiny in classic mode").
  Every skin family sizes the player from its own layout, so the rebuilt window now takes the incoming
  skin's own size instead of inheriting the outgoing one's, in every direction between every pair of
  modes. The window stays where you left it — its top-left corner does not move.

- **Compact Mode no longer leaves the Library Cava backdrop running against a hidden window** — entering Compact Mode orders the Library browser window out, but that doesn't reliably post an occlusion change, so the Library backdrop's 60 Hz Cava analyzer kept running as a second, wasted DSP queue alongside the visible Compact backdrop. The presenter is now reconciled to the window's hidden state on entry and restarted on exit.

- **Fixed a large memory leak while casting audio (grew unbounded over a long session)** — the cast status poll calls `AudioEngine.updateCastPosition` roughly once per second and reassigned the playback `state` every time, even when it hadn't changed. Because `state`'s observer posts a change notification on every assignment, this fired a Now Playing update storm — the system Now Playing info was re-pushed tens of thousands of times, and remote (Plex) artwork was re-fetched over a fresh network connection on each update, piling up network/dispatch objects into the gigabytes and never reclaiming them after the cast ended. `updateCastPosition` now only reassigns `state` on a real transition, and `NowPlayingManager` no longer re-fetches artwork that already failed for the current track.

- **Fixed a large memory leak that grew unbounded while a visualization window stayed open** — the Spectrum Analyzer (Metal) and OpenGL visualization views render from a `CVDisplayLink` callback, which runs on a dedicated thread with no run loop and therefore no autorelease pool draining between frames. Every frame's autoreleased objects — the Metal `nextDrawable()`, command buffers, and encoders, along with their backing textures — accumulated forever, so a window left open would climb into multiple gigabytes over hours/days of use. Each display-link frame now runs inside its own `autoreleasepool`, so per-frame objects are freed immediately.

- **Sonos volume no longer jumps around during a fast slider drag** — each volume change fired its own SOAP command, and on a rapid drag those requests could reach the speaker out of order, leaving it stuck on a stale value. Volume commands are now coalesced into a single in-flight request with latest-value-wins, so the speaker tracks the slider monotonically and settles exactly where you release it (GH #414).

- **Sonos playlists now advance to the next track** — when a track finished on Sonos the app saw the speaker report STOPPED and paused, halting the playlist after one song. A track that stops at or near its end is now recognized as a natural finish and auto-advances, while an external pause from the Sonos app, an explicit Stop near the end of a track, and genuinely short tracks all still behave correctly (GH #415).

- **Added diagnostics for a Sonos cast clock that occasionally starts stuck at zero** — when a Sonos position poll fails (often from SOAP contention while the volume slider is moving at cast start), the app previously applied a position of 0 and re-anchored the clock silently, freezing the elapsed time. It now logs the failed `GetPositionInfo`, the resulting clock reset, and the surrounding volume-command timeline so the intermittent case can be captured. No behavior change yet — instrumentation only.

- **Restored local videos play again instead of erroring** — a video file left in the playlist from a previous session was rebuilt on launch as an audio track (the saved state doesn't record media type), so playing it routed to the audio engine and failed to decode the video container. Restored local files now re-derive their media type from the file extension, so videos correctly open in the video player.

- **Exiting Compact Mode restores the menu bar** — leaving Compact Mode (including when the app launches straight into it and you exit for the first time) could leave the system menu bar owned by whatever app was frontmost before, with none of NullPlayer's menus. Because NullPlayer stays the active app across the whole transition, macOS never rebuilt the menu bar for it. NullPlayer now forces that rebuild on exit, so the full menu bar (and the correct Dock icon) return every time.

- **Quitting from Compact Mode no longer loses your settings** — Compact Mode has no menu bar or Dock icon, and the status-item menu had no Quit, so the only way to quit was force-quitting from Activity Monitor — which skipped the normal save-on-quit and discarded that session's changes (for example, the skin reverted on the next launch). The compact status-item menu now has a **Quit nullPlayer** item that quits cleanly and saves state.

### Changes

- **Modern and Metal skins are now named Original and Original-Metal** — the new names appear throughout the skin menus and documentation, while existing preferences, skin folders, and custom `.nsz` bundles remain compatible. The **Modern** name now belongs to the new Winamp 5.x `.wal` skin family.
- **Removed the Met Museum Art visualization** — the rotating public-domain artwork engine has been retired and no longer appears in the visualization engine picker. Any saved preference for it falls back to the default engine.

## 0.29.8

### Bug Fixes

- **Video playback no longer freezes on startup, and starts at the right volume** — writing the audio volume after the media was assigned but before the player started could enter libVLC's configuration lock while its event thread held the opposing lock, permanently hanging the main thread. The volume is now applied once the audio pipeline exists (as soon as the player begins buffering, before the first sample renders), so playback starts reliably and at the user's volume instead of briefly blasting at full volume. Dragging the volume slider during playback now writes only the volume, without re-running audio-track selection or unmuting on every tick.

## 0.29.7

### Bug Fixes

- **Adding and dragging local video files now works everywhere** — Dropping a video onto the main player window (Modern or Classic skin) now starts it in the video player; dropping a video onto the Library window adds it to Movies and switches to that tab; and **Add Video Files…** jumps to the Movies tab so the import is actually visible, with a file picker that no longer greys out `.mkv`/`.avi`/`.webm`/`.ts`. Local video is now recognized by file extension as well as by probing the container, so formats AVFoundation cannot parse (`.mkv`, `.avi`, `.webm`) are no longer misrouted to the audio engine and silently dropped.
- **Casting large local media no longer crashes the app** — the built-in media server served files by reading the entire file into memory, so casting a multi-gigabyte movie (a Chromecast requests the whole file up front) exhausted memory and the process was killed the instant playback started. Local files are now streamed to cast devices in bounded 256 KB chunks for both full and range (seek) requests, so memory stays flat regardless of file size.

## 0.29.6

### New Features

- **Library and Compact windows add visual backdrops (#410)** — Modern and Metal users can independently choose **Off**, **Cava**, **Art**, or **Cava + Art** for each browser surface from the Visuals menu or its context menu. Cava renders beneath the translucent browser with separate Library and Compact settings and lifecycle; artwork keeps its established list-area layout. Both surfaces default to Cava + Art with 64 bars, using Mono in Library and Stereo with Smooth tuning in Compact, while saved choices remain authoritative.

### Bug Fixes

- **Waveform generation no longer crashes on malformed or unsupported audio (#409)** — AVFoundation waveform decoding now catches Objective-C exceptions and reports a recoverable failure, while interrupted waveform prerenders, skin extractions, and rips are reclaimed safely on launch without deleting active work.
- **Video playback no longer silently starts on a remembered Chromecast** — a saved video-cast device is now used only as the default for an explicit cast action. Local files, streaming URLs, and server-backed video open in the local player unless a video cast session is already active, restoring the player window, video metadata, and local stop/playback controls.
- **Interrupted rips no longer leave multi-gigabyte temp folders behind** — a rip (YouTube/URL download or radio stream capture) stages into a temporary folder and only cleans it up when the rip finishes. Quitting, crashing, or sleeping mid-rip orphaned that folder in the system temp directory, where macOS rarely purges it, so failed rips could silently pile up gigabytes of hidden files. NullPlayer now sweeps orphaned rip staging folders on launch, deleting only those no active rip has touched in the last several minutes so a rip running in another instance is never disturbed.
- **Changing skin families preserves detached auxiliary-window positions** — switching between Classic, Modern, and Metal no longer moves floating windows into a stack. With the regular main window open, only windows docked to its connected layout are repositioned for the incoming skin; with Compact Window active, every visible auxiliary stays at its exact screen position.

## 0.29.5

### New Features

- **GitHub-style listening activity heatmap in the Library Data tab** — the **Data > Overview** tab now opens with a contribution-graph–style grid of the trailing year: one cell per day, shaded by minutes listened (relative to your busiest day), with month labels across the top, Mon/Wed/Fri row labels, a total-hours heading, and a Less→More legend. Hovering a cell shows the exact minutes and date. It always covers the last ~year regardless of the Overview time-range filter and appears in both the Library Data tab and the standalone Stats window.

### Improvements

- **Downstream editions can isolate UI state without changing shared preferences (#404, #405)** — forced-mode builds can now declare their required UI and a preference namespace through one edition policy seam. They ignore conflicting saved or command-line UI modes, initialize the correct EQ layout without consulting the shared legacy mode mirror, cannot switch into an unsupported controller family, and keep Remember State and legacy window geometry separate while still sharing accounts, servers, and media data intentionally.

### Bug Fixes

- **Remember State no longer distorts windows across UI modes (#403)** — UI Size and window frames now restore only when the saved and running modes match exactly, including treating Modern and Metal as distinct. A mismatched launch stays at 100% with valid default main and Library dimensions while audio, EQ, and playlist state continue to restore.
- **Fixed a crash when the audio graph rebuilt after casting ended during an output-device change** — when a Sonos/AirPlay/Chromecast route was torn down and the system output device changed at the same time, rebuilding the local audio graph could raise an Objective-C `NSException` from `AVAudioEngine.disconnectNodeOutput` (route-change reconfig state) that Swift `do/catch` cannot catch, aborting the app. The graph-teardown phase is now guarded exactly like the reconnect phase, so such a route-change exception defers the rebuild and retries instead of crashing.

## 0.29.4

### Bug Fixes

- **Audio Analyzer Spectrogram no longer freezes the app** — scrolling the waterfall now shifts each history row with one bounded memory move instead of triggering a full copy-on-write buffer copy for every pixel. The analyzer stays responsive in debug and release builds, including while streaming audio with the Cava window open.

## 0.29.3

### Improvements

- **Modern and Metal skins now default the main-window visualizer to Cava** — every bundled modern skin and built-in Metal finish starts with its palette-matched Cava analyzer. Classic UI continues to default to `vis_classic`; modern/Metal `vis_classic` profile mappings remain available when selected manually, and the dedicated Spectrum window remains unchanged.

## 0.29.2

### Bug Fixes

- **Switching between classic and modern/metal skins no longer carries the previous skin's analyzer colors or transparency across** — the `vis_classic` analyzer profile is stored per window (main vs Spectrum) and shared across the classic, modern, and metal UIs. Switching UI families used to *preserve* the outgoing skin's profile instead of applying the incoming skin's own default, so classic's "Purple Neon" could bleed into a modern skin, and a modern skin's profile ("Lavender Pink Tips") could persist back into classic — in the main window and the dedicated Spectrum window. Glass/metal transparency and opacity could likewise survive into an opaque skin whose sparse config omitted those fields. A UI switch is now treated as a skin change: each family applies a complete analyzer appearance, and the shared analyzer engines are fully re-synced so no window keeps the previous skin's profile, fit, or renderer transparency (even when a window isn't visible at the moment of the switch).
- **"Reset All Visualization Preferences" now restores the correct default in the classic UI** — while classic was active, the reset resolved defaults from the modern skin engine and applied the modern *default* skin's profile (e.g. NeonWave's "Lavender Pink Tips") instead of classic's "Purple Neon". Reset now resolves defaults from the active UI: classic restores its own analyzer default, while modern and metal restore the active finish's.
- **"Reset All Visualization Preferences" now also resets the standalone Cava window** — the separate Cava spectrum window's color, bar count, smoothing, and bass-tilt settings were left untouched by the global reset. They are now cleared with everything else, and the open Cava window updates immediately, falling back to the active skin's default gradient.
- **The standalone Cava window's custom colors no longer follow you from modern into classic** — picking non-default Cava colors in a modern/metal skin and then switching to a classic skin kept the modern colors instead of reverting to the classic default (Winamp green). Switching UI families now clears the shared "custom colors" flag on entry to classic, matching the existing behavior when entering modern/metal.

## 0.29.1

### Bug Fixes

- **Plex library no longer freezes on first launch** — on a fresh launch, a background content preload could finish midway through the first library load and supersede it, leaving the artist album-count index unbuilt. The browser then re-parsed every album for every artist on the main thread on each click, freezing all windows until relaunch. The index is now always built before artist rows render, and the per-artist rescan fallback was removed, so the library stays responsive.

## 0.29.0

### New Features

- **Cava spectrum analyzer window** — a bar-based spectrum visualizer modeled on [cava](https://github.com/karlstav/cava), opened from the **Windows** menu or main-window right-click menu, in classic, modern, and metal skins. Shows log-spaced frequency bars with gravity/falloff, in **mono** or mirrored **stereo** (double-click to toggle). Right-click to set colors (gradient presets and metallics, following the skin palette by default), bar count, smoothing, bass tilt, and a modern-only transparent background. Docks in the center stack and stays idle when closed.
- **Cava in the main-window visualization display** — the main-window analyzer area can render a mono Cava spectrum following the active skin palette, with its own color, bar count, smoothing, and bass tilt under **Visuals > Main Window** (independent of the standalone window). The **Visuals** menu is now organized into **Main Window**, **Spectrum Window**, and **Visualizations** submenus.

### Improvements

- **ProjectM upgraded to 4.1.7, fixing preset crashes at the source** — the bundled libprojectM was updated from 4.1.6 to 4.1.7, which fixes a null-texture dereference (`Renderer::Texture::Empty()`) that crashed the app when rendering presets containing a commented-out `sampler` declaration in a shader (upstream #958), along with other preset crash and rendering fixes. Presets that previously had to be caught-and-disabled — like the bundled *suksma - dotes hostile undertake - offx - flacc* — now render normally. (The crash-detection safety net above remains for any future bad preset.)

  **If your visualizations have gone missing or thinned out over time, restore them:** open **Visuals > Visualizations > Restore Disabled ProjectM Presets**. The number next to it is how many presets are currently disabled — the earlier blacklisting bug may have quietly turned off many (or all) of your presets, and now that these crashes are fixed it's safe to bring them all back. Choosing it re-enables every disabled preset immediately.
  
- **Video playback now uses the LGPL VLCKit engine** — the video player and cast-source decoding moved from KSPlayer/FFmpegKit (GPL-3.0) to the vendored VLCKit/libVLC (LGPL-2.1+). Play/pause, seek, skip, volume, and audio/subtitle track selection carry over, including a subtitle **Off** and subtitle-delay control.
- **Accurate third-party attribution for the Cava and Flow visualizers** — NullPlayer's Cava spectrum analyzer and Flow network meter are clean-room Swift reimplementations of the [cava](https://github.com/karlstav/cava) (C) and [flow](https://github.com/programmersd21/flow) (Go terminal app) projects — not ports of their source code. Their bundled third-party notices now credit them as algorithm/design references (no upstream code is included) rather than reproducing licenses as though their source shipped in the app.
- **Modern/Metal main window: quick Cava toggle** — the first button in the modern/metal main-window button row now opens the Cava spectrum window (labeled **CV**) instead of toggling Compact Mode. Compact Mode remains available from the main-window right-click menu.
- **ART tab rating uses emoji stars** — in Modern and Metal skins, the star rating shown at the top of the Library Browser's ART view now renders as ⭐/☆ emoji, matching the visualization menus. Star sizing and click-to-rate behavior are unchanged.

### Bug Fixes

- **Fixed the app refusing to launch on macOS 14–25** — the bundled audio libraries (`libaubio` and its `libsndfile`/`FLAC`/`vorbis`/`ogg`/`opus`/`mpg123`/`lame` dependencies) were built requiring macOS 26, so on any earlier system the whole app would fail to start. They are now built/packaged targeting macOS 14, matching the rest of the app.
- **Classic Library text now follows UI Size** — changing **UI Size** in classic mode scales Library Browser row text, headers, labels, and search text, matching Modern and Metal. Stretching the window still only adds browsing space.
- **Long-track timers stay readable** — elapsed and remaining times of 100 minutes or more no longer corrupt classic digits or overrun the Modern/Metal time panels; negative long times shift the status icon to make room for the minus sign.
- **Dragged-in tracks can now cast to Sonos** — dragged lossless files (FLAC/WAV) whose sample rate wasn't detected at drop time were wrongly rejected as unsupported. They are now re-probed before the Sonos check; genuine high-resolution files above 48 kHz remain rejected.
- **Modern/metal alphabet picker clicks land correctly** — in the modern library browser, the offline-volume banner shifts the alphabet strip up, but click hit-testing ignored that offset, so clicking a letter could jump to the wrong one or do nothing. Drawing and hit-testing now share one geometry.
- **Modern PeppyMeter and Flow windows no longer show a seam on their outer edges** — a ~1-pixel gap could show the desktop through the left, right, and bottom edges on non-Retina displays. Those content edges are now aligned to the backing pixel grid.
- **Docked ProjectM, Library, and Plex-browser windows can size to align in a center stack** — these windows had a hardcoded 480-pixel minimum width, so when docked top or bottom in a center stack they couldn't be narrowed to match the stack. Their minimum width now floors at the spectrum/center-stack width instead, so they align cleanly.
- **Narrow Library headers stay readable and clickable** — the server controls and browse tabs in both classic and modern/metal Library windows now shrink together as the window narrows, preventing labels and controls from overlapping while keeping their click targets aligned with what is drawn.
- **Rips and YouTube downloads to a NAS no longer fail with "Bad file descriptor"** — yt-dlp's `.part`/`fsync`/rename and ffmpeg `+faststart` patterns are rejected by SMB/AFP volumes. Downloads and transcodes now run in a local staging folder, and only the finished file is copied to the destination.
- **Playlist stays on the now-playing track when the skin changes** — changing skins during playback made the playlist jump to the top and lose the now-playing highlight. Both classic and modern playlists now restore the selection and re-center on the playing track after a reload.
- **ProjectM presets no longer get blacklisted by mistake** — a preset is now disabled only if it *actually* crashes the app (detected by a SIGSEGV/SIGBUS handler) while it is on screen, at any point in its lifetime. Previously the crash marker was written the moment a preset loaded and only cleared on a clean quit, so any other shutdown — a force quit, an unrelated crash, or a dev build script's SIGKILL — blamed whatever preset was displayed and disabled it on the next launch; over many launches this silently disabled healthy presets, for some users all of them. Normal quits, force quits, and kills no longer disable anything, while genuine crashes (including late texture-related ones) are still caught. Existing installs have their erroneously accumulated list cleared once on upgrade, and **Visuals > Visualizations** now has a **Restore Disabled ProjectM Presets** command (showing the disabled count) to bring back any presets disabled by mistake.

  **If your visualizations have gone missing or thinned out over time, restore them:** open **Visuals > Visualizations > Restore Disabled ProjectM Presets**. The number next to it is how many presets are currently disabled — the earlier blacklisting bug may have quietly turned off many (or all) of your presets, and now that these crashes are fixed it's safe to bring them all back. Choosing it re-enables every disabled preset immediately.

## 0.28.2

### Improvements

- **Saved state and visualization preferences now have explicit reset controls** — the app menu exposes **Reset Saved State...** next to Remember State so users can clear only the launch-restore snapshot without touching durable preferences. Visualization menus now include reset actions for the main-window analyzer, Spectrum window, standalone Visualizations window, and all visualization preferences, restoring skin/app defaults while preserving unrelated preferences such as custom ProjectM folders, library columns, accounts, and compact mode.

### Bug Fixes

- **Modern skin visualization choices persist across app relaunches** — modern/metal skin visualization defaults now act as first-use defaults on launch instead of overwriting user-selected modes and options. Main-window Fire/Lightning/Matrix choices, Fire intensity, Spectrum-window mode/style settings, and scoped `vis_classic` options still reset when explicitly changing skins or using skin reset, but no longer revert just because the app reopened.
- **Waveform window frame now saves with Remember State** — the Waveform window's frame was included in the AppState schema but was serialized as `nil`, so it could not restore to the prior position. It now saves through `WindowManager.waveformWindowFrame` like the other remembered utility windows.
- **Classic 16-color skins and themed EQ art render correctly** — packed 1-bit/4-bit BMP rows now use the BMP bit stride instead of treating every pixel as a byte, fixing scrambled transport buttons, numbers, and playlist art in skins such as `ascii.wsz`. The classic EQ also draws its slider tracks and graph curve from each skin's `eqmain.bmp`, so non-default skins such as `Purple_Glow.wsz` no longer fall back to hardcoded green/yellow/red art.
- **Docked PeppyMeter and Flow windows no longer show a thin seam under the main window** — dragging the PeppyMeter or Flow window to dock it below the main window could leave a roughly 1-pixel line where the desktop showed through the join, most visible on standard-resolution (non-Retina) displays. Classic skins left a sub-pixel gap between the two window frames, and modern translucent skins exposed a strip of window background at the shared edge. Both now dock flush with no gap, matching the seamless docking that Metal skins already had.
- **App no longer freezes when Play is pressed rapidly with a VU or Audio Analysis window open** — quickly re-triggering track loads while the PeppyMeter/VU meter or the Audio Analysis Scope/Octave panes were open could deadlock the app. Those windows subscribed to realtime audio-tap notifications with main-thread delivery, which blocked the audio tap thread while the main thread was tearing the tap down during a track load. The affected windows now receive tap updates without blocking the audio thread.

## 0.28.1

### Bug Fixes

- **Command-line tool installer no longer blocked by Gatekeeper** — installing the optional `nullplayer` command-line launcher from the DMG previously failed with a Gatekeeper "unidentified developer" error (`-128`), because the bundled installer scripts inherit macOS's download quarantine flag and a quarantined script cannot be launched directly. The `Install NullPlayer CLI.command` helper now runs its inner installer through `bash` (which reads the script as data rather than executing the quarantined file), and clears the quarantine flag on the installed `/usr/local/bin/nullplayer` launcher so the `nullplayer` command runs afterward.

## 0.28.0

### New Features

- **CLI can cast videos to Chromecast and DLNA TVs** — headless `--cli` mode now accepts `--file <path>` for local audio/video files plus `--movie`, `--show`, `--episode`, `--season`, and `--number` for Plex, Jellyfin, and Emby video libraries. Video casts require `--cast` and route through Chromecast or DLNA TV targets with keyboard pause/resume, seek, progress display, and clean terminal restore on exit. Sonos is rejected for video because it is audio-only; DLNA video casts currently require `q` to stop the CLI because the UPnP path does not provide a reliable end-of-stream signal.
- **UI Size adds discrete scale choices** — the old **Large UI** toggle is now a live **UI Size** submenu with percentage choices from **50%** to **200%**, remembered across launches and UI-mode switches.
- **Flow network monitor window** — a new **Flow** entry in the Windows menu and main-window context menu opens a live network throughput meter in both classic and modern UI. It docks in the center window stack at the normal single-window height, shows either download or upload throughput with a scrolling history graph, and tracks the selected network interface. Double-click the window or use its right-click menu to switch between download and upload views; the chosen view persists across launches.
- **PeppyMeter analog VU meter window** — a new **PeppyMeter** entry in the Windows menu and main-window context menu opens a skinnable analog VU meter (a port of PeppyMeter) in both classic and modern UI. Left/right levels drive rotating **needle** meters or **bar** meters composited from bundled image templates (25 meters, including `vintage`, `bar`, `compass`, `chillout`, and `big-bang`). Right-click the window to pick a meter or enable **Random**, which auto-switches meters on an interval. It docks and snaps in the window stack, remembers its position across launches, supports fullscreen mode with sharper high-resolution templates when available, and consumes the shared stereo audio tap so it stays idle when closed. Bundled meter artwork is GPL-3.0 (see the third-party notices).
- **Modern main-window button row updated** — the main toggle row now starts with **CP** for Compact Mode, **VZ** for Visualizations, **FL** for Flow, and **PM** for PeppyMeter, followed by the existing EQ/PL/SP/AA/WV/LB window toggles.

### Bug Fixes

- **Center-stack windows keep docking below the main window after detaches** — opening Spectrum, Flow, PeppyMeter, Audio Analysis, EQ, Playlist, or Waveform now ignores visible center-stack windows that were detached and moved aside. New stack windows again dock directly under the main window or fill real gaps in the docked stack instead of drifting downward below floating windows.
- **Audio Analyzer and Flow windows drag consistently from their faces** — in both classic and modern UI, clicking and dragging the body of the Audio Analyzer or Flow window now moves the window just like Spectrum and the other center-stack windows. Close buttons, Flow's double-click download/upload toggle, right-click menus, and interactive controls on other windows keep their existing behavior.
- **Large NAS-hosted local files seek smoothly** — local tracks on network-mounted volumes are now staged to a temp file based on available disk space instead of a hard 300 MB cap, so very large files avoid SMB/NFS reads during playback and seeking. NullPlayer also cleans up its staged playback temp files on launch after a crash or force-quit.
- **Docked side windows resize to the current center stack** — reopening a docked Library/browser or Visualizations window now recomputes its height from the current main/EQ/playlist/spectrum/waveform/audio-analysis/PeppyMeter stack instead of replaying a stale remembered height. Detached side windows still reopen at the exact position and size where you left them.
- **Sweet Fades local crossfades pause and time correctly** — after a completed local-file crossfade, Pause/Play now control the active audio node instead of the silent original node. The elapsed time also stays aligned with the incoming track's audible position after the handoff, so later Sweet Fades trigger with a real fade tail. End-of-queue or otherwise declined Sweet Fades are latched per queue boundary so the console logs the reason once instead of every timer tick.
- **CLI server queries no longer return empty results at launch** — headless `--cli` queries and playback against Plex, Jellyfin, and Emby (`--list-artists`, `--list-albums`, `--list-tracks`, `--artist`, `--search`, `--radio`, etc.) now wait for the background server connection before running, instead of racing it and silently returning nothing (which surfaced as "artist not found" / "0 artist(s)"). When the restored current library is a non-music section — a Plex Movies/TV library, or a Jellyfin/Emby "Playlists", "Video", "Movies", or "TV shows" view — the CLI now auto-selects a music library for every music operation (queries, `--search`, and server `--radio`), or prints the available music libraries and asks you to pick one with `--library` instead of returning empty. `--search` also honors an explicit `--library`. `--list-sources` shows configured Subsonic/Navidrome, Jellyfin, and Emby servers as **Connected** instead of momentarily "Not configured", and now returns promptly because the CLI waits only for the connection, not for the full background library preload.
- **Play button no longer rewinds the clock during local playback** — pressing ▶ while a local file was already playing snapped the progress bar and the elapsed-time display backward (by a fraction of a second, or all the way to the start), making the track look like it ended early even though the audio kept playing uninterrupted. The play button now preserves the true playback position on a redundant press. Streaming and cast playback were never affected.

### Documentation

- **Non-affiliation disclaimer now names the full Winamp Group** — the README disclaimer previously listed only Winamp, Nullsoft, and Radionomy Group. It now enumerates the entire Winamp Group SA family — Winamp Group SA, Llama Group (former name), Jamendo, Hotmix, Bridger, and SHOUTcast — alongside the existing Sonos and Plex mentions, and clarifies the project is "not affiliated with, endorsed by, or connected to" those parties.

## 0.27.0

### New Features

- **Compact Window adds a free-floating mini player** — the Windows menu and main-window context menu now include **Compact Window**, which uses the same compact Library Browser mini-player as Compact Mode but keeps NullPlayer as a regular Dock/menu-bar app. It hides only the main window, leaves Playlist/EQ/Spectrum/Library/visualization windows where they are, uses normal window level unless Always on Top is enabled, can be dragged from both the player bar and browser area, remembers its frame, and restores across launches.
- **Balance control added to Playback menu** — the Playback options now include a Balance submenu with a slider and common left/center/right presets, giving modern UI and menu-only workflows access to stereo balance without adding more controls to the player face.

### Improvements

- **Modern and Metal UI now use a modern system font** — the retro low-fi bitmap font (Departure Mono) has been replaced throughout the Modern and Metal windows — Library tabs and headers, the main window, playlist, EQ, and spectrum — with the crisp macOS system font. Time and track digits stay monospaced so they don't jitter. Skins that ship their own custom font still render it as before.
- **License and branding terms clarified** — the project license notice and README now state GPL-3.0-only distribution terms and clarify that modified distributions must not reuse the NullPlayer name, icon, logo, bundle identity, or other branding without permission.
- **Compact Mode player bar reads like the main window** — in Modern and Metal, the Compact Mode display now splits into two distinct LCD "windows" with a padded gap: a single elapsed/remaining time counter on the left and the scrolling track title on the right (previously the title sat left with a cramped "elapsed / total" reading pinned to the right). The counter matches the title's size and weight, and the transport buttons are slightly larger.
- **Larger Library tab and control fonts** — the Library Browser's tab labels and control text render at a slightly larger size in non-compact mode for better legibility. Compact Mode is unchanged.

### Changes

- **Window shade mode removed** — double-clicking a window's title bar no longer collapses it to a title-bar-only strip ("windowshade"). This legacy Winamp feature was the source of recurring layout glitches when combined with Large UI, Compact Mode, and live UI-mode switching; removing it makes window sizing and position memory behave consistently across every window in Classic, Modern, and Metal.
- **Library source menu lists only sources** — the Library Browser's source picker no longer injects local-library settings ("Manage Folders…" and the "Clear Local Library" submenu) when the local source is active. Those are settings, not sources, and already live in the Library menu-bar item, so the source menu now lists sources only.

### Bug Fixes

- **Metal skin transport icons are now fully filled** — the previous/next (and eject) icons in the Metal finishes no longer show a stray light vertical line: the icon bars now draw in the same transport-button color as the rest of the glyph instead of the skin's light primary color.
- **Plex Artists no longer show duplicate same-name rows** — the Library Browser now groups Plex artist records with the same display name into one visible artist row in both classic and modern UI. Expanding, playing, or queueing that row still fans out across every underlying Plex `ratingKey`, so albums and tracks attached to duplicate server-side artist records remain accessible instead of being hidden.
- **Compact Mode art ratings fit the small UI** — the modern Library Browser's art-view rating stars now shrink in Compact Mode, preventing them from crowding or overlapping the source/library picker row.
- **Compact Window no longer reopens the main window after Space switches** — returning from another desktop or fullscreen app now focuses the floating compact mini-player instead of treating the hidden main window as something to restore, so Compact Window stays a one-window main-player replacement until you exit it.
- **Library window remembers where you put it** — after unlocking the connected windows and moving the Library/browser window, it now reopens at the exact position and size you left it — across closing and reopening it (via the menu or the red close button) and across full app restarts, even when it was closed at quit. First-ever opens still dock to the right of the window stack, and the position survives Compact Mode. Playlist, EQ, and Spectrum still intentionally snap back into the column below the main window.
- **Classic Large UI toggles instantly — no restart** — turning Large UI on or off in the classic skin now resizes the windows in place, matching the modern UI, instead of asking you to relaunch. The player, EQ, playlist, and other windows redraw crisply at the new size (no leftover "ghost" of the old size), and switching between Classic, Modern, and Metal while Large UI is on no longer distorts the new look.
- **ProjectM visualizer recovers from a preset that crashes mid-playback** — a rare bug inside the MilkDrop preset engine could crash the app while a preset was on screen — including minutes into a track, not just when the preset first appeared. The crash-guard now watches a preset for its entire time on screen (previously only its first frame), so the offending preset is automatically skipped on the next launch and the crash never recurs. Normal quits never flag a good preset.
- **Metal playlist and Library highlights are now clearly visible** — in Metal skins, the playlist's now-playing track and the Library Browser's selected/expanded row were indicated by text color alone, which several metal finishes render nearly identical to normal rows, so the active row was easy to miss. Both now draw a translucent green backlit-LCD highlight bar (matching the hi-fi display panels) as the cue. The metal playlist's row text is also unified at the Library window's brightness — previously it was dimmer — and the current track no longer recolors to the accent tone that clashed with the new highlight.

## 0.26.1

### Bug Fixes

- **App icon no longer renders as a square on fresh installs** — the Dock and Cmd-Tab app icon could appear as a hard square (with the rounded logo visible inside it) on Macs that hadn't already cached the icon, while staying correct on machines that had. The icon's rounded "squircle" shape is now baked into the build, so it looks right everywhere on a clean install.
- **Cue albums split correctly even when the audio file was renamed** — library split-on-import now locates the backing audio by its same-named sibling when a `.cue`'s internal `FILE` reference is stale (for example, when the `.cue` and its audio were renamed together), instead of importing the whole album as one track. Adding the backing audio file directly with **Add Files…** now triggers the split too.

## 0.26.0

### New Features

- **Compact Mode — a menu-bar mini player** — collapse NullPlayer into a single menu-bar app: the Dock icon and all the player windows disappear, and a status-bar item gives you one slim window — the Library Browser with a built-in player bar across the top (transport, seek and time, a scrolling title, and volume). Open it from the main window's right-click menu, the **Windows** menu, or the new **CP** button in the modern toolbar; click the status item to bring it back or exit. A playing video stays on screen, so you can keep watching while you browse. Works in both classic and modern UI.

- **Audio Analysis window** — a real-time, multi-pane analyzer (inspired by [Friture](https://friture.org)), opened from the **Window** menu, a right-click, or the new **AA** button in the modern toolbar. Switch between three views: a **Scope** oscilloscope of the live waveform, a **Levels** meter showing per-channel peak and RMS, and a scrolling **Spectrogram** waterfall. It docks and snaps with the other windows and remembers its position and selected view. Works in both classic and modern UI.

- **YouTube channels in the Radio tab** — add YouTube channel links and browse each channel's uploads right in the Radio tab — no account or API key needed. Double-click a video to download its audio (FLAC or MP3) or video (720p/1080p) ad-free into a folder you choose; downloads play locally and cast to Sonos, Chromecast, and DLNA like any other track, and get their own **YouTube** entry in the Data tab. Quality and the download folder are set in the **Library** menu. Works in both classic and modern UI.

- **Metal mode — hi-fi faceplate finishes** — a new metallic look, selectable from **Skins → Metal**, with seven finishes: Brushed Steel, Aluminum, Gunmetal, Anodized Black, Brass, Bronze, and Copper. Each finish restyles the whole player — chrome, panels, sliders, transport, and EQ — with a backlit-green LCD for the time and track displays and a spectrum analyzer matched to the finish.

- **Switch between Classic, Modern, and Metal instantly — no restart** — changing UI mode, or picking a skin from a different mode, now happens live and in place. Playback, casting, the open playlist, the current track, and your play position all continue uninterrupted while the windows rebuild in the new look, reappearing where you left them.

### Improvements

- **Visualization window renamed "Visualizations"** — the window that hosts the ProjectM, Geiss, Tripex, and Met Museum visualizers is now labeled **Visualizations** everywhere.
- **Tidier Library tabs (classic & modern)** — Library tab names now sit in rounded boxes sized to fit their labels, so every tab has room to breathe. The **Shows** tab is now **TV**, and the Radio and Search tabs have swapped places.
- **Modern toolbar refresh** — clearer toolbar buttons in the modern main window, including the visualizer (**VZ**) toggle and the new **AA** (Audio Analysis) and **CP** (Compact Mode) buttons.
- **Titled utility windows (classic)** — the Spectrum Analyzer, Waveform, Library, and Visualizations windows now show their names in the title bar.

### Bug Fixes

- **Visualizations window now loads on open instead of after a click** — opening the Visualizations window on top of an already-connected window cluster could leave it showing just its background color (with the connected-window drag tint) until you clicked a window. Opening/positioning windows no longer starts a phantom "drag" that stranded the visualization render-suspended; it now starts rendering immediately.
- **Library search now lands on the artist you picked (Plex)** — choosing an artist from Library search results reliably switches to the Artists tab and selects that artist, in both classic and modern UI.
- **Cleartext `http://` radio stations play again (#310)** — after 0.25.0, many `http://` Icecast/SHOUTcast stations connected but produced no sound (they sat stuck at `0:00`); they now play again. `https://` stations were unaffected.
- **"Test" button in Add Station no longer fails working stations (#310)** — the station test now connects the same way the player does, so it stops reporting errors for stations that play perfectly.
- **Sample-rate (kHz) display now shows for streams without a visualization open (#285)** — the classic skin's kHz readout stayed blank for some streaming tracks unless a visualization was open; it now appears as soon as playback starts.
- **Album-art mode no longer traps you after clearing the playlist (#283)** — clearing the playlist while viewing album art now returns you to the normal browser, in both classic and modern UI.
- **Album-art mode exits when you change tab or source** — switching Library tabs or sources now leaves the artwork view and restores the normal list, instead of leaving you stuck on the artwork.
- **Video no longer auto-casts in the classic UI** — playing a video in classic UI no longer silently sends it to a Chromecast/DLNA TV; it opens in the local video player unless you've chosen a cast device.
- **Casting to a just-rebooted Sonos speaker now works on the first try** — a Sonos cast that used to fail right after the speaker rebooted now recovers on its own and plays.
- **Sonos recovers when a speaker reboots mid-playback (#304)** — if a Sonos speaker rebooted while casting, NullPlayer could end up playing from both the Mac and the speaker at once; it now cleanly ends the dead session so playback resumes correctly.

## 0.25.0

### New Features

- **`.cue` sheet playback — virtual split (#273)** — opening a `.cue` file (via **File → Open**, drag-and-drop, or double-click), or opening an audio file that has a sibling `.cue` next to it, now plays the single backing file **virtually split** into its cue tracks: one row per track in the now-playing playlist, with the title, performer, and duration taken from the cue. Prev/Next move per cue track and seeking stays within the current track, while playback crosses track boundaries **gaplessly** — the backing file is scheduled as one continuous stream and a boundary detector advances the playlist row (updating title, seek bar, Now Playing, and history) without touching the audio. Gapless applies with shuffle and repeat-single off; in those modes boundaries still advance correctly but a small gap is expected. Nothing is written to disk and nothing is added to the Local Library; a missing/renamed backing file simply shows its rows as unplayable. The parser reads the first `FILE` entry (extra ones warn), prefers `INDEX 01` (falling back to `INDEX 00`), and is the exact inverse of the Stream Ripper's chapter-`.cue` writer, so a rip's own cue round-trips. `.cue` is now also offered in the File → Open panel's file-type filter.

- **Split `.cue` albums on import (library, off by default)** — a new **Library → Split .cue Albums on Import** toggle (default **off**) makes the Local Library scan physically split a single-file album into per-track files when it finds a `.cue` next to it. When **on**, each track is cut with `ffmpeg` and re-encoded to **FLAC** (re-encoding, not stream-copy, so cuts are sample-accurate) into a **per-album subfolder named from the source file's own `ALBUM`/`ARTIST` tags** (e.g. `Artist - Album/`), falling back to the cue's performer/title, then the cue filename. Each track inherits the source's metadata (date, genre, embedded cover art) with the title/track-number and album/album-artist set from the source tags; the split tracks are added to the library in the same scan and the original backing file is excluded. The split is **idempotent** (a re-scan does no work if the per-track files already exist) and filenames are sanitized and de-duplicated so they can't collide or escape the album folder. If `ffmpeg` isn't installed — or a write fails (permissions, read-only volume, out of space) — splitting is skipped with a one-time notice and the original file imports normally as a single track (it's only hidden once real split tracks exist). When the toggle is **off**, `.cue` files are ignored by the scan entirely and the backing file imports as one normal track. Direct-play (above) is unaffected by this toggle. Changing the toggle takes effect on the next scan.

- **Local library reads FLAC/M4A album-artist and track/disc numbers** — metadata parsing previously read album-artist and track/disc numbers only from MP3 ID3 frames (`TPE2`/`TRCK`/`TPOS`), so FLAC/OGG (Vorbis `ALBUMARTIST`/`TRACKNUMBER`/`DISCNUMBER`) and M4A (`aART`/`trkn`/`disk`) tracks came back without them — causing single albums to fragment by per-track artist and lose their track ordering. These tags are now read across all containers (handling the `1/10` track form).

- **Stream Ripper — download a URL to FLAC/MP3 or a video file** — a new **Output → Streaming → Rip URL…** action opens a dialog where you paste a URL (auto-filled from the clipboard when it holds a web link) and choose an output type: **Audio — FLAC (lossless)**, **Audio — MP3**, or video at a resolution/bitrate profile you pick (**720p/2.5 Mbps, 1080p/4 Mbps recommended, 1080p/8 Mbps high quality, 1440p/16 Mbps, 4K/35 Mbps, Full/50 Mbps max**). Ripping shells out to a system-installed `yt-dlp` (+`ffmpeg`); if either isn't found it shows an install hint (`brew install yt-dlp ffmpeg`) rather than failing silently. Quality is prioritized for audio (`bestaudio`, then lossless FLAC encode or top-VBR MP3). Video grabs the best source streams within the selected height cap (or no height cap for Full), then ffmpeg creates a playback-safe H.264/AAC MP4 with `yuv420p` pixels and fast-start metadata so the app and cast targets do not receive VLC-only files. The video source file is temporary (`[source]`) and is removed after the compatible MP4 is written; existing MP4s are not overwritten. Output is tagged with the source's metadata (title/artist/album/date) and, for audio, the thumbnail is embedded as cover art; the final file is named **`Artist - Title`** from that metadata into a folder you pick. If the source has **chapter timestamps** (common on album/mix uploads), a matching **`.cue` sheet** is written alongside the audio — one TRACK per chapter. Progress shows as a spinner + message band at the top of the main window for the duration of the rip (works in both classic and modern UI). When it finishes, a dialog offers **Play Now** (audio loads into the player; video opens in the video player window, cast-aware), **Reveal in Finder**, or **Done**.

- **Local `.m3u`/`.pls` playlists in the Plists tab (#269)** — the local library browser's **Plists** tab now lists `.m3u`, `.m3u8`, and `.pls` playlist files found on disk, matching what the Plex/Subsonic/Jellyfin/Emby sources already show there (previously the tab was always empty for the local source). Playlist files are discovered during the normal library scan and their *locations* persisted in a small `library_playlists` table — the track contents are not stored, but parsed lazily the first time you expand a playlist. Expanding shows each entry as a row: entries that match a file already in your library carry its metadata and duration, while unmatched paths still appear and remain playable. Double-clicking a playlist row loads and plays the whole list; double-clicking a single entry plays just that track; the disclosure triangle expands as usual. Removing a playlist file from disk drops it from the tab on the next scan, while a transiently unreachable network folder leaves the list intact (the same offline-volume safety guard used for tracks). Implemented identically in both the modern and classic library browsers. Pairs with the earlier "browse by folder structure" work under the same "organize by what's actually on disk" philosophy.

- **Remove Orphaned Entries (library maintenance)** — new Library → **Clear…** → **Remove Orphaned Entries…** action removes library entries whose files are no longer inside *any* watched folder. These orphans are typically left behind by an older buggy removal that deleted the watch folder but not its entries, so they can't be cleared by removing a folder (none owns them). The action previews the count, auto-creates a backup first, deletes from both memory and the SQLite store (tracks, movies, episodes, playlists), and never touches files on disk. Path matching uses the resolved `url.path` so it stays fast on large libraries.

- **Browse local library by folder structure** — the local library can now be browsed by its actual on-disk folder hierarchy instead of by Artist/Album/Playlist metadata. Rather than adding a ninth tab, the existing **Plists** tab slot doubles as a toggle: **double-click** it (local source only) to flip between *Plists* and *Folders*; single-click selects whichever the slot currently shows, and the choice persists across launches. The Folders view reflects what is actually on disk right now — including files that haven't been scanned into the library yet — read lazily one directory level at a time as folders are expanded; library metadata (title, duration) enriches a file row only when that file is in the database. Folders sort first, then files, case-insensitively; symlinked directories are skipped to avoid loops. Right-click a folder for Play / Play and Replace Queue / Play Next / Add to Queue / Show in Finder, which recursively collect every supported audio file beneath it. Filesystem enumeration and database lookups run off the main thread (with per-click cancellation and a loading spinner) so large network/NAS folders don't stall the UI. Implemented independently in both the modern and classic library browsers.

### Improvements

- **Keychain credentials hardened (#253)** — saved server credentials (Plex, Subsonic, Jellyfin, Emby) are now stored with the `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` accessibility class, so they are only readable while the Mac is unlocked and never sync off the device. The previous permissive per-item ACL has been removed. Entries written by earlier versions are upgraded automatically and lazily the first time each one is read.

### Bug Fixes

- **Modern spectrum profile now persists across relaunches (#260)** — launching in modern UI no longer lets the remembered classic skin overwrite both scoped `vis_classic` profiles with Purple Neon. A modern skin's configured profile is applied on first use and when explicitly changing skins, while a profile selected afterward by the user is preserved when restoring that skin on the next launch.
- **Main-window right-click menu simplified** — the main window context menu no longer shows **Sleep Timer** or **Remember State** controls. Those settings remain available from the macOS menu bar, keeping the right-click menu focused on playback/window actions.
- **Removing a watch folder now actually deletes its tracks and persists** — removing a watched folder removed its tracks/movies/episodes from the in-memory arrays but **never deleted the rows from the SQLite store**, and the folder row itself often failed to delete too. Because the library browser reads from the store (not the in-memory arrays), removed tracks kept appearing and never went away, and the "removed" folders reappeared on next launch. Two underlying bugs: (1) `removeWatchFolder(removeEntries:)` only updated memory and called `store.deleteWatchFolder` for the folder — it now also deletes the matching track/movie/episode rows via new chunked, transactional bulk deletes; (2) `MediaLibraryStore.deleteWatchFolder` reconstructed the folder URL with `URL(fileURLWithPath:)`, which on an **offline network volume** can't stat the path to add the trailing slash that stored *directory* URLs carry (`file:///Volumes/home/MUSIC/`), so the `WHERE` clause matched nothing — it now matches the trailing-slash, no-slash, and raw-path forms so offline folders delete correctly. (Pre-existing orphans left by the old behavior aren't retroactively removed by removing a folder — use the new **Remove Orphaned Entries…** action to clean them.)
- **Watch-folder removal confirmation was invisible** — the "Remove Watched Folder?" confirmation opened as a free-floating alert at the normal window level, *below* the Manage Watch Folders window (which sits at `.modalPanel` for issue #254) and below any always-on-top windows, so it was hidden off-screen-behind and could never be confirmed — clicking **Remove…** appeared to do nothing. It's now a window-modal **sheet** attached to the manager window: always visible, and it blocks the folder table beneath it (you can no longer select another row while it's open). This was the root cause behind "removing folders does nothing."
- **Removing a watch folder took ~20 seconds on large libraries** — `removalCountsForWatchFolder()` and `removeWatchFolder()` called `resolvingSymlinksInPath()` once per track to normalize paths — roughly one filesystem call per library item (~60k on a large library). They now compare `track.url.path` directly (already resolved at scan time), the same optimization `watchFolderSummaries()` received, making removal near-instant.
- **Removing a watch folder no longer beachballs the app** — in the Manage Watch Folders window, clicking **Remove…** ran `removalCountsForWatchFolder()` and `removeWatchFolder()` directly on the main thread. Both block on `MediaLibrary`'s internal `dataQueue.sync`, and a running import scan (e.g. right after adding/rescanning a folder) holds that queue for many seconds — so the app froze with a spinning beachball until the scan finished. These calls now run off the main thread (only the confirmation alert stays on main, where it must), matching the pattern the window's folder-list reload already used. Also hardened the modern Library Browser's **Folders** view, which made the same blocking `watchFolderSummaries()` call on the main thread just before handing off to its background walk — that snapshot now happens inside the background task.
- **Popup dialogs no longer hide behind always-on-top windows (#254)** — with **Always on Top** enabled, opening a popup dialog (e.g. *Add Radio Station*) appeared to do nothing: the dialog opened at the normal window level, *below* the main window which had been raised to the floating level, so it was completely obscured until the main window was dragged aside. These transient dialogs now open at the `.modalPanel` level so they always sit above the app's floating windows, matching the tag-editor and Plex link dialogs that already did this. Covers Add/Edit Radio Station, the Subsonic/Jellyfin/Emby link and server-list sheets, the watch-folder manager, and the auto-tag album candidate picker.
- **Non-Retina classic skin colors fixed (#256)** — removed the blanket blue→grayscale conversion in `SkinLoader.processForNonRetina()` that ran on 1× displays, converting every blue-dominant pixel to gray across all classic skin sprites and stripping legitimate blue tones from every skin. The conversion never ran on Retina, which had masked the bug.
- **Non-Retina Data tab text/chart blur fixed (#257)** — the modern Library Browser "Data" tab hosting view is now opaque (`isOpaque = true` with an opaque skin background, kept in sync on skin change). A clear, non-opaque layer had disabled AppKit font smoothing, blurring text and charts on 1× displays; it now mirrors the classic PlexBrowser twin.
- **Local library expand re-sort fixed (#262)** — with a column sort active, double-clicking an Artist or Album to expand it no longer reshuffles the top-level list. The list shown before expanding came from the in-memory column sort (`LibraryTextSorter`: diacritic-insensitive, numeric, leading-article-aware), but expanding a row rebuilt it from the store's SQLite `BINARY` collation order and skipped re-sorting once nested rows were present — so the order silently snapped to the raw store order, most visibly around names with special characters, mixed case, or leading articles. The local-library views in `ModernLibraryBrowserView` and `PlexBrowserView` now re-sort top-level groups (each leader plus its expanded children) with the same comparator, keeping visible order stable through expand/collapse.
- **HTTP-only internet radio streams now play (#255)** — adding a station whose stream URL is plain `http://` (e.g. many Icecast/SHOUTcast servers on custom ports) silently failed to play: it sat buffering forever and never started. Internet radio plays through the AudioStreaming library, which fetches over `URLSession`, but the app's App Transport Security config only declared `NSAllowsArbitraryLoadsForMedia` — a key that exempts *AVFoundation* media loads, **not** `URLSession` — so cleartext connections were blocked by ATS. The reported "`.mp3` links work, others don't" pattern was a coincidence: the working stations happened to be `https://`, and the real distinction was scheme, not file extension or audio format. `Info.plist` now sets `NSAllowsArbitraryLoads` so http stations connect.

## 0.24.0

### New Features

- **Reference Tuning** — Playback > Options > **Reference Tuning** can pitch-shift all local playback to a different reference frequency (e.g. retune A=440 content to A=432). Presets for Off, 432 Hz, 440 Hz, and a Custom… dialog accepting source/target Hz are exposed in the menu; settings persist across launches. Applies to local files and HTTP streaming (Plex/Subsonic/Jellyfin/Emby/radio) via `AVAudioUnitTimePitch` nodes inserted into the active local or streaming graph; the spectrum analyzer continues to display source (pre-pitch) frequencies. Not available while casting (Sonos / Chromecast / DLNA) because the remote renderer receives the stream URL directly with no local audio graph to insert the pitch shifter into. CLI flags `--tuning <off|Hz>`, `--tuning-source <Hz>`, and `--tuning-offset-cents <n>` provide session-only overrides.
- **Playback Speed** — Playback > Options > **Playback Speed** can adjust tempo from 0.25× to 4.0× while preserving pitch. Presets for 0.25×, 0.5×, 0.75×, 1.0×, 1.25×, 1.5×, 1.75×, 2.0×, 2.5×, 3.0×, 4.0×, plus a Custom… dialog are exposed in the menu; settings persist across launches. Applies to local files and HTTP streaming (Plex/Subsonic/Jellyfin/Emby/radio). Not available while casting (Sonos / Chromecast / DLNA) because the remote renderer receives the stream URL directly with no local audio graph to time-stretch.

### Improvements

- **Snow visualization is now dynamic** — fall speed is driven solely by tempo. While `BPMDetector` (aubio) converges, a progressive transient-interval estimator (75th-percentile of recent beat intervals, with octave-folding above 100 BPM to favor calm half-time interpretations) provides an immediate moving target so the snow isn't stuck at zero for the first few seconds of each track. Audio energy now also drives a master "storm level" that controls sky whiteout/fog, beat-driven flake bursts, treble sparkle, streak length and slant, and exposure — quiet passages produce light flurries, loud passages build toward a near-whiteout blizzard.
- **Data tab — genre artist drill-down** — selecting a genre in the Data tab now shows the artists that play in that genre with their play counts and listen time, mirroring the existing artist → tracks drill-down. The panel appears directly under the Genres chart and clears when the genre filter is removed. Works in both modern and classic library browsers.
- **EKG visualization rebuilt as a pure peak detector** — the EKG mode no longer depends on BPM or aubio tempo tracking. Each detected audio peak now fires one QRS complex at the scan head, with height scaled to the peak's *prominence* (rise above the preceding valley) so soft and loud transients both register with proportional, oscilloscope-style heights. Detection runs on raw RMS instead of the saturated perceptual level signal, so brick-walled / compressed material no longer flatlines. Wider vertical clamp and a perceptual loudness curve give a much larger dynamic range between faint blips and tall kicks. The embedded main-window EKG trace also scrolls its persistent history by whole physical pixels to avoid blur from repeated fractional texture resampling in the tiny in-skin display.
- **Classic secondary window chrome refined** — playlist-style windows now share the playlist close-widget artwork and scale, with matching companion circle controls and the small title bar line gap on Spectrum, Waveform, ProjectM, and classic browser chrome while leaving Main and EQ unchanged.
- **Windows menu coverage** — all primary toggleable app windows are now discoverable from the top-level Windows menu, including the standalone Spectrum Analyzer and the Video Player when a video window exists.
- **Visualizations menu parity** — the top-level Visuals > Visualizations menu now exposes the visualization window toggle, engine selection before the window is opened, and the live visualization window controls once available, matching the functionality previously only reachable from the visualization window context menu.
- **Visualizations menu cleanup** — projectM-only preset count, preset-folder, rescan, and bundled-preset Finder actions have been removed from the generic Visualizations menu.
- **Main-window spectrum can be disabled** — Visuals > Spectrum Analyzer > Main Window > Mode now includes **Off**, matching Winamp's blank main-display option so compatible skins can show their prepared artwork without an analyzer overlay.
- **Homebrew cask install** — NullPlayer can now be installed via a personal tap: `brew install --cask ad-repo/nullplayer/nullplayer`. The cask strips the quarantine attribute on install (the app is still ad-hoc signed; Developer ID notarization is on the roadmap). `scripts/build_dmg.sh` now prints the final DMG SHA256 for the per-release cask bump, and `docs/development-workflow.md` documents the release flow.

### Bug Fixes

- **Sonos cast session preserved on Stop and end-of-playlist** — pressing the player Stop button or reaching the end of a playlist now sends Stop to Sonos without disconnecting the active Sonos target or ungrouping rooms, so the next compatible track can resume on the same speaker/group. Chromecast and non-Sonos DLNA still use the existing full-disconnect behavior.
- **Library source switching from Radio fixed** — selecting a different source while the Library Browser is on the Radio tab now keeps the Radio tab active and loads that source's library-radio view instead of forcing the browser back to Artists. Fixed in both classic and modern library browsers.
- **Internet radio column sorting fixed** — radio station columns now sort correctly in both classic and modern library browsers, including rating-aware sorting without repeated rating-store lookups during comparisons.

## 0.23.0

### New Features

- **Met Museum Art visualization** — a new ProjectM-peer engine in the visualization window displays a slideshow of public-domain artwork from the Metropolitan Museum of Art's Open Access collection. Right-click and keyboard hotkeys (→ / ← advance, R random, F fullscreen) work in both classic and modern UI. The context menu exposes Department filtering, slideshow interval, transition style (Crossfade / Ken Burns / Beat Cut / Slide), transition duration, aspect ratio (Fit / Fill / Stretch), Audio-Modulated Effects, Beat-Triggered Changes, Show Artist & Title, and image-cache clearing. Downloaded images are persisted to an on-disk cache and the Met API client throttles requests to stay under the public-API rate limit.
- **Tripex visualization** — the ben-marsh/tripex Direct3D9 visualization is ported to OpenGL and integrated as another ProjectM-peer engine, selectable from the **Visualization Engine** submenu in both classic and modern UI. Audio is fed through a shared ring buffer; the engine port and renderer details are documented in the new `tripex-port` skill.

### Improvements

- **Library browser columns are configurable across UI modes** — classic and modern library browsers now share the same Artist, Album, and Track column inventories, with sectioned right-click header menus for Artists and Albums. Classic column visibility persists separately from Modern, and the Title column remains locked on.
- **Per-engine visualization preferences** — preferences for ProjectM, Geiss, Tripex, and Met Museum no longer share UserDefaults keys, so switching engines preserves each one's independent settings (active preset/effect/department, transition, aspect, audio-reactivity, etc.).
- **Data tab — artist track drill-down** — selecting an artist in the Data tab now shows that artist's individual tracks with play counts and listen time. Track details are cleared before each stats refresh to prevent stale entries from a previous selection bleeding through.
- **Data tab — unknown genres preserved** — tracks with missing or unknown genre metadata are now kept visible in the Data tab breakdown instead of being filtered out, with a reconcile tooltip explaining how unknown entries are grouped.
- **Data tab — sparse sections collapsed** — list sections in the Data tab now collapse when they contain few entries, keeping the overview compact when a category has little data.
- **Library source menu — local and radio separated** — the library source picker now lists local-library and internet-radio entries in distinct sections with a separator between them, matching the way casting and source contexts handle the two origins.
- **Sonos cast preserved on source switch** — switching between library sources (local, Plex, Subsonic, Jellyfin, Emby, radio) no longer tears down an active Sonos cast session. The cast keeps streaming the current track and picks up the next track from the newly selected source.

### Bug Fixes

- **Audio route-change exception guarded** — `AVAudioEngine` graph reconnects now catch Objective-C exceptions raised by `AVAudioEngine.connect(_:to:format:)` during route churn. A failed reconnect is deferred and retried through the existing audio graph recovery path instead of aborting the app.
- **Sonos network-change recovery** — Sonos casts now survive Wi-Fi network/interface changes. `UPnPManager` watches the active network interface and, when it changes, refreshes the embedded media server's bind address and re-resolves Sonos devices on the new network instead of leaving the cast pointed at a dead address.

## 0.22.0

### New Features

- **Geiss visualization** — a port of Ryan Geiss's classic Winamp visualization is available alongside ProjectM in both classic and modern UI. The right-click context menu exposes effect navigation plus runtime levers: Geiss Sensitivity, Gamma, Beat Detection, Sync Color to Sound, Slide Shift, Mode Lock, Palette Lock, Auto-Switch interval, Visualization Mode (Wave/Spectrum), and Randomize Palette. The visualization fills the window, reacts to audio state (paused/silent/playing), and all settings persist across launches.

### Improvements

- **Spectrum analyzer modes refined** — Ultra now uses a denser professional analyzer look with cropped sub-frequency mapping, controlled low-bass shaping, fast decay, and clean peak caps. Enhanced has the same cropped sub curve in a compact LED presentation. Classic keeps a low-fi skin-palette aesthetic with stepped bars and chunky peaks while sharing the cropped analyzer curve so the sub range no longer appears as a shelf or empty left gap.
- **Visualization menus aligned** — main-window and spectrum-window visualization menus now use the same user-facing order and labels, with Classic/Enhanced/Ultra first, visual effects next, and `vis_classic` last.

### Bug Fixes

- **Main window transparency after occlusion fixed** — the main window no longer renders partially transparent after being occluded, minimized, or hidden behind other windows. Returning to visibility now triggers a full redraw rather than relying on per-tick sub-region repaints.
- **Internet radio Sonos discovery and cast classification fixed** — internet radio is now correctly treated as non-local for cast logging and Sonos device discovery. A new explicit `isRadioOrigin` flag on `Track` ensures radio sessions are routed and reported correctly when casting.
- **Classic playlist / spectrum / waveform / projectM / library chrome rebuilt as a continuous U-shape border** — these windows now render with a visible 7px bottom strip matching the side borders' artwork, side borders that extend through the bottom-corner regions, and a continuous gold-trim outline that wraps left → bottom → right with no slits at the corners. The top-right corner is also fixed to mirror the leftCorner sprite (with the close/shade button icons re-drawn on top), eliminating the offset that previously left the interior content area wider under the title bar than below it. Tile destinations are pixel-snapped to prevent the sub-pixel blue seams that appear at fractional `Skin.scaleFactor` values.

## 0.21.1

### Bug Fixes

- **Audio route-change crash fixed** — local audio graph rebuilds are now deferred while Chromecast, Sonos, DLNA, AirPlay-style, Zoom, or Wi-Fi-backed route changes are still active. This prevents an `AVAudioEngineGraph::UpdateGraphAfterReconfig` crash when switching rooms or outputs during casting, and preserves queued local playback intents once the route stabilizes.

## 0.21.0

### New Features

- **Output device analytics** — play events now record which audio output device (or cast target) was active. A new Output Devices breakdown chart appears in the Data tab with the same filter-and-chip interaction as Source and Genre. Cast sessions record the Chromecast, Sonos, or DLNA device name instead of the local CoreAudio output.
- **EKG visualization mode** — the main window and spectrum window now include a BPM-synced EKG mode in both classic and modern UI paths. The persistent Metal trace preserves already-drawn history while the scan head renders new beats, peak height follows raw PCM amplitude, and EKG Style menus offer Clinical, Cyan, Amber, Neon, Crimson, and Ice palettes.
- **Classic library Data tab** — the classic library browser now has a Data tab with the same play-history analytics available in the modern UI, including time-range filtering and source/genre breakdowns.
- **Media-specific Data tab charts** — the Data tab overview now shows separate Top Movies and Top TV Shows sections alongside Top Artists. TV episode events are grouped by show name. Internet radio listen sessions appear in a dedicated Internet Radio section ranked by station plays and total listen time.
- **Internet radio play history** — internet radio sessions are now recorded in play history with pause-aware duration tracking, 30-minute checkpoints for long sessions, and app-quit flushing.

### Improvements

- **Modern marquee art padding balanced** — album artwork in the modern main window marquee now has equal padding on both sides.
- **Data tab section order refined** — the dedicated Internet Radio section now appears directly below Top TV Shows in both classic and modern library browsers.

### Bug Fixes

- **Dock icon size fixed** — the app icon is now correctly sized in the Dock, matching the visual weight of neighboring icons. The symbol cutout renders correctly on dark backgrounds.
- **Classic auxiliary window borders fixed** — the library browser now uses matching ProjectM-style side borders without reserving scrollbar space, its title bar border remains continuous with visible window controls, and the playlist bottom border matches the waveform, spectrum, ProjectM, and library windows.
- **Output device color overflow fixed** — the hash function used to assign colors to output devices no longer traps on `Int.min` overflow.
- **Classic ProjectM fullscreen fixed** — the classic ProjectM visualizer no longer snaps down below the notch/menu-bar safe area shortly after entering fullscreen.

## 0.20.0

### New Features

- **Sleep Timer** — stop playback automatically via **Playback > Sleep Timer**. Three modes: timed durations (5, 10, 15, 30, 45, 60, 90 minutes, or 2, 5, 8, 12 hours) with a 10-second volume fade-out before firing; end of current track; end of queue. The active preset shows a live countdown in the submenu. Selecting it again cancels. Volume is restored if cancelled mid-fade.
- **Modern marquee album art** — the modern main window marquee now shows album artwork alongside scrolling track metadata.
- **Installable `nullplayer` CLI launcher** — releases now include a `nullplayer` launcher script, an installer, and a double-click `.command` helper for installing it into `/usr/local/bin`.
- **Modern timer number system options** — the modern UI timer supports additional number system styles for its time display.

### Improvements

- **Classic window borders aligned** — the playlist, spectrum analyzer, and waveform windows use identical 12 px side borders from the skin's `pledit.bmp` tile sprites, so windows sit flush when docked.
- **Classic playlist uses system font** — classic playlist rows now render with the system font instead of the skin bitmap font, improving legibility across all skins.
- **Classic playlist scrolling smoothed** — trackpad scrolling uses precise deltas and redraws only the list area; overflowing track titles use a layer-backed marquee instead of timer-driven full redraws.
- **Preferred video cast device routing** — video-capable Chromecast and DLNA TV devices can be set as the preferred video cast target. Starting another video while a cast is active routes it to the active device; selecting a device in a non-video context no longer forces subsequent videos to cast.
- **Video and audio cast menus separated** — the output menu treats video and audio casting as independent contexts, keeping audio playback explicit while letting active video casts continue on the TV.
- **Spectrum bar jitter removed** — Classic and CPU Spectrum modes no longer stutter at startup or when cycling modes. `AudioEngine` now coalesces spectrum dispatches to the main thread the same way `StreamingAudioPlayer` already did.
- **Punch spectrum mode removed** — the Punch mode has been removed from both the spectrum window and the main window visualization cycle.
- **Plex models consolidated into core** — Plex models now live in `NullPlayerCore` with public initializers and smart-playlist content decoding, shared across the app, CLI, and tests.

### Bug Fixes

#### Casting — Chromecast

- **Cast notifications always delivered on main thread** — `ChromecastManager` and `UPnPManager` are not `@MainActor`, so their notification posts arrived on background threads. Any observer touching AppKit would crash (`NSWindow geometry should only be modified on the main thread`). All cast notifications (`sessionDidChange`, `playbackStateDidChange`, `devicesDidChange`) now post through `CastManager.postNotificationOnMain`, which dispatches asynchronously when called off main.
- **Chromecast IDLE race hardened** — the initial IDLE that Chromecast sends when a new media session is created is now ignored until active playback (`PLAYING` or `BUFFERING`) has been observed. The guard flag is reset before each `LOAD` call and at the top of `stopCasting()`, eliminating failures on second and subsequent casts and across video→audio transitions.
- **Duplicate Chromecast devices removed** — Chromecast discovery now keys devices by the stable Cast TXT `id` record, falling back to the Bonjour service name, and updates existing entries when the resolved address changes. This prevents refresh from showing the same device twice on Macs that resolve it through different address forms.
- **Audio cast controls and seek bar fixed** — play/pause/stop controls and seek bar position now work correctly during audio casts. The status handler was gated on `.casting` state but audio starts in `.loaded`; it now branches on `currentCast == .audio`. Position interpolation uses `activeSession.position` and `activeSession.playbackStartDate` updated from each status message, matching the video tracking pattern. The seek bar freezes correctly when paused or buffering.
- **Stop dismisses the cast from the TV screen** — stopping a cast now closes the Default Media Receiver app on the Chromecast (sends STOP to `receiver-0`), triggering HDMI-CEC to clear the cast overlay from the TV. A 200 ms flush delay between the media STOP and socket disconnect ensures the command is delivered before the connection closes.
- **Video cast cleanup always runs on stop** — `wasVideoCast` is now captured before `activeSession` is cleared, so `clearVideoTrackInfo()` on the main window fires reliably when stopping a video cast.
- **Video player closes automatically when switching to audio cast** — when casting audio while the video player is open from a video cast, the video player window closes without interrupting the new audio session. This prevents stale video controls from remaining active.
- **Chromecast video cast controls fixed** — main-window video controls (play/pause, seek, skip, stop, title, duration, playback state) now correctly follow `CastManager` video cast state when casting from the context menu or switching videos on an active session.
- **Generic video URL casting fixed** — local-library video entries and video playlist tracks now cast correctly through `CastManager.castVideoURL(...)`, including local-file registration through the embedded media server.

#### Casting — Sonos

- **Sonos seek bar and position tracking fixed** — `activeSession.position` and `activeSession.playbackStartDate` are now initialized at cast start and updated on each PLAYING poll, enabling correct time interpolation. The seek bar freezes correctly when paused.
- **Stop button ends the Sonos cast session** — the stop handler now calls `stopCasting()` for all device types; previously Sonos only called `stopPlayback()`, leaving the session alive.
- **Sonos format filtering fixed for extensionless streams** — streams without file extensions now use `Track.contentType` for format identification, normalize MIME parameters case-insensitively, fetch missing Plex sample rates for lossless tracks, and reject unsupported or high-resolution formats before sending them to Sonos.
- **Plex stream content type preserved** — Plex tracks retain enough MIME information on extensionless URLs for Sonos casting compatibility checks.

#### Windows and UI

- **Classic stack windows collapse when closed via X** — closing a stacked sub-window (EQ, Playlist, Spectrum, Waveform) using its close button now slides up windows below it and tightens the stack.
- **Remember State no longer auto-resumes on launch** — restoring a saved session selects the current track for display only; the app starts paused instead of immediately resuming.
- **Modern marquee video artwork fixed** — switching from music to movies or TV in modern mode now replaces stale music artwork with the active video artwork.
- **Window toggle crash fixed** — Playlist, Equalizer, Spectrum, and Waveform toggles no longer force-unwrap window frames when hiding visible windows.

## 0.19.3

### Bug Fixes

- **External monitor display-link crash fixed** — ProjectM and the spectrum visualizer no longer create or re-pin `CVDisplayLink` objects before their views are associated with a real display. This fixes a GPU kernel panic/crash path seen on Apple Silicon Macs with external monitors connected at launch or when the display topology changed.
- **ProjectM startup restored** — the display-link safety guard introduced for the monitor crash no longer blocks ProjectM from starting up normally.
- **Safer display re-pinning** — OpenGL display-link updates now use the window screen's direct display ID instead of the older CGL-context rebind path, avoiding another unsafe re-association window during screen changes.
- **Spectrum display-change resync fixed** — the spectrum layer now resynchronizes when displays change so visualization rendering stays aligned after moving windows between monitors or changing monitor configuration.

## 0.19.2

### New Features

- **Content type tracking in play history** — play history now records content type (music, movies, TV, radio) for each play event, enabling per-type analytics.
- **Expanded Now Playing info panel** — the right-click Now Playing panel now shows all available metadata. Local library tracks show album artist, year, track/disc number, composer, BPM, key, file size, play count, rating, last played, date added, comment, grouping, ISRC, copyright, and MusicBrainz/Discogs IDs. Non-library local files read additional tags (album artist, etc.) directly from AVAsset. Streaming sources (Subsonic, Jellyfin, Emby, Plex) now fetch full song detail asynchronously for display.

### Bug Fixes

- **Chromecast idle timer fix** — the main window timer no longer keeps running after Chromecast content ends and the device goes idle. Previously the IDLE status was treated as a pause, preventing auto-advance from firing.
- **Audio engine config change fix** — the audio engine now stops before rebuilding its processing graph when configuration changes, preventing invalid-state crashes.
- **Sonos volume/mute now controls the full group** — volume and mute now use `GroupRenderingControl` instead of `RenderingControl`. The old service only affected the coordinator speaker, so adjusting volume had no effect after adding rooms to a group.
- **Plex video library browsing fixed** — movie and TV show browsing now auto-resolves the correct library rather than always querying the current music library, which returned empty results. Both browser views also now automatically switch to the correct browse mode (artists/movies/shows) when a library is selected.
- **Jellyfin/Emby video play history attribution fixed** — video tracks played from Jellyfin and Emby playlists now record the correct server source in play history instead of being attributed to local playback.
- **Video play analytics source detection restored** — Plex, Jellyfin, and Emby video play events now correctly attribute their server source in analytics (was accidentally hardcoded to "local" after a prior revert).
- **Cast idle completion hardened** — cast track completion now correctly handles IDLE status transitions, preventing missed auto-advance events and stale analytics.
- **Database init order fix** — `MediaLibraryStore` now assigns the `db` handle only after schema setup succeeds, so a failed migration leaves the store in a safe nil state rather than pointing at an un-migrated schema.
- **Window resize grab zones widened** — bottom and side resize edges are now easier to grab (8→12 px on borderless windows, 12→14 px on resizable windows) without affecting top edges where docked-window dragging is sensitive.

### Cosmetic

- **Glass skin opacity increased** — BloodGlass, SeaGlass, and SmoothGlass bundled skins have higher element opacity for better readability.
- **Right-click context menu reorganized** — menu items are regrouped with clearer separators between display toggles, window actions, settings, and exit. Items renamed for clarity: "Now Playing…", "Remember State", "Minimize All".

## 0.19.1

### Bug Fixes

- **Audio distortion after long idle fixed** — removed the `AUDynamicsProcessor` limiter from the audio chain. The node caused intermittent heavy distortion after macOS put the audio hardware into a power-saving state: `AVAudioEngineConfigurationChange` would fire, reconnect the node, and reset it to Apple's aggressive defaults (threshold −20 dB, 2:1 expansion) with no way to recover without restarting the app. Signal chain is now `playerNode → mixerNode → eqNode → output`.
- **Play/radio history no longer lost on quit** — history writes and play-event inserts now complete synchronously before the process exits. Cast track completions also now record play events (previously missing). The MediaLibrary WAL is checkpointed and closed on `applicationWillTerminate` to flush any pending writes before shutdown.

### Security

- **Redact auth tokens from logs** — Subsonic credentials (`u`, `t`, `s`) and Plex tokens (`X-Plex-Token`) are now stripped from all NSLog output. A shared `URL.redacted` extension covers streaming playback, gapless queue, cast, and recovery log sites.

## 0.19.0

### Play History (modern UI)

- **Play History analytics window (modern UI)** — added a modern analytics window that records listening events and persists history data across launches.
- **Play History in Library Data tab** — embedded play-history analytics directly into the modern Library Browser Data tab.
- **Genre discovery for history events** — added genre enrichment for play-history events to improve genre-based insights.
- **Play time and source summaries** — added total listening-time summaries and source-level breakdowns in the Data tab.
- **Top artists limit raised to 250** — the Data tab top-artists list now shows up to 250 entries.
- **Various Artists history attribution** — play history entries now use the track artist rather than "Various Artists" for compilation tracks.

### 21-Band EQ (modern UI)

- **Real 21-band equalizer (modern UI)** — modern mode now runs a full 21-band EQ processing chain (local and streaming), with updated presets/state mapping and a matching 21-band UI.
- **EQ fader grid style** — replaced the harsh grid borders on EQ faders with subtle vertical dividers.

### Radio

- **Radio playlist controls** — added playlist-level controls for radio playback behavior.
- **Library radio loading spinner** — a spinner is now shown while a library radio playlist is being generated.
- **Library radio hardening** — improved library radio playlist generation reliability.

### Local Library

- **Offline watch folder volumes surfaced** — watch folder entries for network volumes that are currently offline are now visible in the library UI so users can see which folders are unavailable.

### Library Browser

- **Search input accepts spaces** — the library browser search field no longer drops space characters mid-input.
- **Duplicate search results eliminated** — search results no longer show duplicate artists, albums, or tracks across sections or Plex libraries.
- **Plex search deduplication** — Plex search results are deduplicated by content identity rather than raw rating key, preventing the same item from appearing multiple times.
- **Plex search session fix** — Plex search now uses the configured server session, fixing searches that previously failed to authenticate.
- **Enter-to-search** — pressing Enter in the library browser search field now triggers the search immediately.
- **Remote search debounce** — remote library searches are debounced to avoid flooding the server with a request per keystroke.

### Playback

- **NAS audio dropout fix** — local files on network-mounted volumes (SMB/NFS/AFP) are now copied to a local temp path before scheduling with AVAudioPlayerNode, eliminating dropouts caused by NAS latency spikes stalling the engine's pre-fetch thread.
- **Zero-duration display fix** — tracks added via drag-and-drop, local radio, or state restore that had no duration now resolve their duration from the MediaLibrary index (instant) or a background AVAudioFile read, and update the playlist display without blocking the UI.
- **Fast app launch with large NAS playlists** — playlist state restore no longer opens each local file via AVAudioFile/AVAsset on the main thread at launch; saved metadata is used directly, eliminating multi-minute hangs on large NAS playlists.
- **Shuffle algorithm rewrite** — the shuffle playback cycle now correctly visits every track exactly once before repeating, anchors the cycle at the selected track when the user picks a specific song, and generates a fresh non-repeating order on each new cycle when Repeat is enabled. Explicit track selection mid-shuffle resets the cycle around the chosen track. Covered by tests for full-cycle coverage, repeat-cycle transitions, range-anchored starts, and mid-cycle selection resets.
- **Shuffle load race fix** — shuffle state mutation is now deferred until track load succeeds, preventing a race where a failed load left shuffle order in an inconsistent state.
- **Waveform prerender and corrupt stream fix** — fixed waveform prerender extension logic and a loop condition triggered by corrupt or truncated stream data.

### Stability

- **EQPreset startup crash fix** — fixed a crash at launch caused by invalid hex characters in UUID strings read from EQ preset storage.
- **NAS library scan deadlock fix** — eliminated a deadlock where filesystem I/O inside the `dataQueue` lock during a library scan blocked the main thread when a library-change notification fired concurrently.

## 0.18.1

### Visualization

- **vis_classic decay consistency** — fixed decay divergence between the main window and spectrum window when they run at different frame rates.
- **Shared vis_classic core** — the main window and spectrum window now share a single vis_classic core instance, eliminating state duplication.
- **Classic spectrum width fix** — fixed the classic spectrum not filling the full width of the analyzer window.
- **Main spectrum redraw rect fix** — corrected a coordinate conversion error in the main window spectrum redraw rect.
- **vis_classic jerkiness fix** — restored synchronous process+draw per frame to eliminate jerkiness in the classic visualizer.

### Library Browser

- **Gold star ratings** — filled ★ characters now render in gold in rating list columns (classic browser) and all Rate context submenu items (both classic and modern browsers).
- **Local metadata editing flow** — expanded the modern library metadata editor for local tracks, albums, and videos with broader field coverage, improved form layout, and shared metadata form helpers.
- **Classic metadata editor parity** — the classic library browser now exposes local `Edit Tags`, `Edit Album Tags`, and video `Edit Tags` actions, reusing the shared metadata editors and reloading local browser state after saves to prevent stale rows.
- **Auto-tagging from Discogs and MusicBrainz** — local tracks and albums can now search Discogs/MusicBrainz candidates, preview the proposed metadata, and apply merged results back into the library.
- **Album candidate review panel** — album auto-tagging now includes a dedicated candidate selection window with per-track comparison so releases can be reviewed before applying changes.
- **Artwork metadata support** — metadata editors now load and preview artwork more consistently, including remote artwork URLs used during metadata editing.
- **Navidrome alphabet navigation fix** — fixed alphabet bar navigation in the Navidrome browser.
- **Typeahead search in classic browser** — added typeahead/search input to the classic library browser.

### Local Library

- **Metadata persistence expansion** — local library save/update paths now persist the new metadata fields used by the editor and auto-tagging flow, including external IDs and artwork-related values.
- **Library update propagation** — metadata edits now trigger the necessary shared-library refresh behavior so edited values appear correctly across the browser and related views.

### Playback

- **Sleep/wake timer freeze** — local playback time no longer accumulates while the Mac is asleep; the play clock resumes from the pre-sleep position on wake.
- **Explicit restore intent** — saved-state restore now explicitly uses the persisted `wasPlaying` flag to decide whether launch should end in playing or paused state, while preserving the current user-visible startup behavior.

### Casting

- **Chromecast disconnect crash fix** — connecting to a Chromecast device no longer risks a continuation-resume crash if the device goes offline immediately afterward.
- **Sonos radio handoff fix** — switching radio playback to Sonos no longer risks restarting the same stream locally while the cast session is still coming up.
- **Discovery refresh guard** — cast discovery refresh work is now skipped during local playback to avoid unnecessary churn while the user is listening locally.

### Resources

- **App icon format fix** — the app icon asset is now stored as a proper PNG.
- **Version bump** — `CFBundleShortVersionString` is now `0.18.1`.

### Documentation

- **Playback follow-up report** — captured the remaining architectural issues around playback clocks, restore semantics, and testability that are intentionally out of scope for the conservative fix.

## 0.18.0

### CLI Mode

- **Headless playback** — NullPlayer can now run without a UI via `--cli` flag, enabling scriptable playback from the terminal.
- **Full keyboard control** — play/pause, skip, seek, volume, shuffle, repeat, and quit all work from the terminal in CLI mode.
- **Auto-exit on queue end** — the process exits automatically when the queue finishes playing; guarded by a `hasStartedPlaying` flag to prevent premature exit during async startup.
- **Source resolution** — CLI mode resolves the same library sources (local files, Plex, Subsonic, Jellyfin, Emby) as the UI.

### Window System

- **Window layout lock** — a new lock mode prevents all windows from being moved or resized until unlocked, useful for fixed desktop setups.
- **Large UI improvements** — Large UI is now 1.5× scale with corrected text scaling and waveform scaling.
- **Minimize All Windows** — a "Minimize All Windows" item is now available in the Windows menu.
- **Stretch + session restore for spectrum and playlist** — the spectrum and playlist windows can now be freely resized horizontally, and their last-set size is restored on reopen.
- **Active window stays on top during bring-to-front** — the currently active window is no longer pushed behind peers when bringing a group to the front.
- **Library window group drag** — the library window now correctly activates and participates in connected-window group drags.

### ProjectM

- **Preset star ratings** — ProjectM presets can be rated 1–5 stars directly from the visualization overlay. Ratings persist across sessions.
- **Rating overlay** — a five-star overlay appears on mouse hover in ProjectM; Delete/Backspace clears the rating for the current preset.
- **Persistent default preset** — a preset can be set as the default and will be loaded on every launch.
- **Presets menu renamed** — the ProjectM presets menu is renamed for clarity, and preset list entries now show gold stars for rated presets.
- **Proportional drag and ratings zones** — the top quarter of the ProjectM window is the drag handle; the bottom three quarters show the ratings overlay on click. Applies to both classic and modern UI.

### Visualizations

- **Art mode effect picker** — a grouped effect picker is now available in both the modern and classic art mode context menus, with a "Set as Default" option to persist the preferred effect across sessions.
- **Library and ProjectM window highlights** — the Library Browser and ProjectM windows now show a connected-window highlight when docked, matching the behavior of other windows.
- **Media controls type fix** — `MPNowPlayingInfoPropertyMediaType` is now correctly set to audio, fixing incorrect type metadata in the system media controls overlay.

### Library Browser

- **Rating column** — a rating column with gold stars is now shown in the library track list and in art-only mode, for all connected sources (local, Plex, Subsonic, Jellyfin, Emby). The column appears as the first column in the artist view.
- **Live rating updates** — ratings changed via the context menu now immediately update in the library list without requiring a refresh.
- **Horizontal scroll** — the library browser now supports horizontal scrolling when columns overflow the visible width.

### Local Library

- **Multi-artist support** — artist tags are now parsed into individual artist entries via a new `track_artists` join table (schema v3). Artists joined by `;` or `feat.`/`ft.` are stored as separate rows, enabling accurate per-artist browsing and radio.
- **Artist split fix** — `/` is no longer treated as a multi-artist separator, so artist names like `AC/DC` are no longer incorrectly split.
- **Album grouping** — album queries now group exclusively by `album_artist`, removing a fallback to the `artist` tag that caused incorrect album grouping.
- **Art window rating fix** — rating a track in art mode no longer moves the art window.
- **Occlusion cache on resize** — the window occlusion cache is now cleared on resize, fixing stale border segments after window size changes.

### Modern Skins

- **Element-level color overrides** — skin.json now supports per-element color keys in the `elements` block: `play_controls`, `seek_fill`, `volume_fill`, `minicontrol_buttons`, `playlist_text`, `tab_outline`, and `tab_text`, each with a typed fallback chain to palette colors.
- **Spectrum transparent background** — `window.spectrumTransparentBackground` (bool) in skin.json sets the spectrum window transparent background, using the same mechanism as the in-app toggle.
- **Waveform window opacity** — `window.waveformWindowOpacity` (float 0–1) in skin.json independently controls the waveform window background opacity, separate from the global `window.opacity`.
- **Save State on Exit in Windows menu** — "Save State on Exit" is now available in the Windows menu bar menu for quick access to session state persistence.

### Bug Fixes

- Fixed waveform squashing on horizontal resize in the classic skin
- Fixed waveform returning to 1× from Large UI
- Fixed waveform frame resetting on show/hide (now only resets on full close/reopen)
- Fixed waveform transparency not restoring after switching between classic and modern UI modes
- Fixed waveform pre-rendering for streaming service tracks
- Fixed classic main-window accepting edge resize gestures while docked
- Fixed window snapping re-entrancy recursion crash
- Fixed drag-mode group highlight activating incorrectly on startup
- Fixed classic ProjectM drag-detach leaving visualization paused
- Fixed intermittent playlist text disappearance in classic and modern views
- Fixed classic playlist titlebar tiling at stretched widths
- Fixed modern HT main-window stretching incorrectly when the display panel expands
- Honored `marqueeSize` from skin definition on skin reload; bumped modern UI marquee size
- Cleared stale cover art when switching to a track with no embedded artwork
- Removed output device selection from main window context menu
- Updated app icon
- Fixed SSDP socket crash on UPnP scan teardown (closed fd immediately after async cancel, triggering a kevent-vanished SIGSEGV in libdispatch; now closed inside the cancel handler)
- Fixed ProjectM 1–5 star keycode mapping (key "5" was silently dropped; key "6" was accepted as 5 stars)
- Fixed side windows (ProjectM, Library Browser) opening at the edge of only the vertical stack instead of the full cluster of docked windows
- Fixed glass/modern skin appearing fully transparent on app reopen when a partial-dirty draw fired before the first full draw
- Fixed spectrum transparent-background preference not restoring on launch in vis_classic exact mode (bridge created in render path skipped preference restore when mode was already active at init)
- Fixed spectrum window width not being preserved during classic window-stack repair
- Fixed play clock stuck at 00:00 after app restart when a previous track was restored (seek-while-paused during state restore never notified the UI)

## 0.17.3

### Window System

- **Hold-to-group drag** — windows now use a time-based drag model instead of a distance threshold. A quick drag (< 400 ms hold) separates the grabbed window from its group; a longer hold (≥ 400 ms) moves all connected windows together.
- **Drag group preview** — connected peer windows show a subtle highlight overlay at mouseDown so it's clear which windows will move as a group before the drag begins.
- **Group screen-edge clamping** — when dragging a connected group, the entire group is clamped so no window is pushed off-screen at the top of the display.
- **ProjectM suspend during drag** — ProjectM rendering is suspended for the duration of a window drag to prevent WindowServer stalls on Apple Silicon.

## 0.17.2

### Waveform

- **Horizontal stretch** — the waveform window can now be resized horizontally to any width, not just the default fixed size.
- **Size preserved across sessions** — the waveform window no longer resets to its default size when reopened; the last user-set size is restored.

### Visualizations

- **Classic spectrum/waveform transparency** — the transparent-background setting for classic spectrum and waveform visualizations no longer resets to off on every launch.

## 0.17.1

### Local Library

- **Manage Folders window** — the watch-folder list is now a proper resizable window instead of an alert sheet, with full editing support on large network-volume libraries that previously appeared empty.
- **Manage Folders in context menu** — a direct "Manage Folders…" link is now available in the Local Library context menu.
- **Import pipeline optimized** — the scan-to-import handoff is restructured to reduce redundant work on large libraries and NAS volumes; scan signatures are no longer persisted for fast-track entries before enrichment completes.
- **NAS safety: skip cleanup on empty scan** — library cleanup is skipped when a NAS returns 0 files, preventing accidental removal of the entire library when the volume is temporarily unreachable.
- **Scanning animation fixes** — the progress animation no longer stops mid-import or persists after a scan is cancelled.
- **Library toolbar count** — the toolbar now shows the total track count instead of the paginated-page count.
- **Alphabet navigation** — letter-jump navigation now works across all pages in the local library, not just the first.
- **Library browser layering** — the library browser no longer appears behind main center-stack windows when they overlap.
- **Border gap fixed** — the classic library browser no longer shows a gap at the scan-animation border.
- **Context menu track count** — the library context menu now shows the correct track count; orphaned DB tracks that couldn't previously be cleared can now be removed.

### Async Local Track Transitions

- **Beachball-free auto-advance** — opening the next local file is now performed on a background I/O queue (`advanceToLocalTrackAsync`) so the main thread is never blocked during track transitions.
- **Beachball-free Sweet Fades** — crossfade file opens are also moved to the background I/O queue and guarded by a `crossfadeFileLoadToken` to prevent stale loads from arriving late.

### Visualizations

- **vis_classic crash fix** — resolved a data race between the CVDisplayLink callback thread and the main thread accessing the C++ vis_classic core.
- **Spectrum/waveform border fix** — the classic spectrum and waveform visualizations no longer occlude the left and right window borders.
- **Double Size crash fix** — toggling Double Size no longer crashes with a stack overflow; the animated window repositioning triggered infinite recursion in the docked-window movement loop.

## 0.17.0

### Window System

- **Hide Title Bars extended to all windows** — sub-windows (EQ, Playlist, Spectrum) now always hide their titlebars when docked. With Hide Title Bars enabled, all six windows hide titlebars unconditionally. Now defaults to on. The main window shrinks to fill the frame without a gap at the top.
- **Per-corner window sharpness** — corners automatically sharpen when a window is aligned against a screen edge or adjacent docked window, so the UI looks clean against boundaries without hard corners everywhere else.
- **XL mode** — the 2X double-size button is now XL at 1.5× scale, giving a more usable intermediate size. State buttons (shuffle, repeat, etc.) are reordered.
- **Docking fixes** — resolved nine window behavior issues: over-eager snapping, window shift on undock, stack collapse gaps, HT startup sizing, and more.
- **Menu bar parity** — key player actions are now available from the macOS menu bar with dynamically refreshed checkmarks/state (Windows, Skins, Playback, Visuals, Libraries, Output).

### Modern Glass Skins

- **Skin-configurable window opacity** — `window.opacity` in skin.json sets background transparency per-window. Sub-windows can inherit or override independently.
- **Per-area opacity controls** — skins can set opacity independently for each region (display panel, playlist area, EQ bands, etc.) without affecting the rest of the window.
- **Text-only opacity** — a separate opacity knob for display text vs background glass, enabling frosted-glass aesthetics where the text reads clearly against a blurred background.
- **Spectrum opacity override** — the spectrum visualization layer has its own opacity control, independent of window opacity, so glass skins can keep the spectrum vivid.
- **Glass seam/darkening stability** — improved seam clearing and glass compositing so docked stacks stay visually consistent during moves and resizes.
- **New bundled skins** — NeonWave (default), SeaGlass, SmoothGlass, BloodGlass, and BananaParty are included.

### Waveform

- **Dockable waveform window** — a new Waveform window can be shown/hidden like other sub-windows and docks into the main stack.
- **Skin-configurable appearance** — waveform supports transparent background styles in modern skins and integrates with modern UI controls.

### Internet Radio

- **Folder organization** — stations can be organized into an expandable folder tree, visible in both the modern and classic library browsers. Folders persist across sessions. Smart reassignment moves a station's history and ratings when it changes folders.
- **Station ratings** — rate any internet radio station 1–10 directly in the library. Ratings are stored in a local SQLite database keyed by station URL and survive station edits.
- **Station artwork** — album art now loads for internet radio stations in both the modern and classic library browsers.
- **Station search** — search internet radio by metadata (name/genre/region/URL) with click-to-play results.
- **Expanded built-in catalog** — full SomaFM channel list added as defaults and auto-merged for existing users. Regional stations, jazz stations, verified Boston and scanner feeds included.
- **Grouped radio history** — playback histories from all sources (Plex, Subsonic, Jellyfin, Emby, local) are now consolidated under a single Radio History menu instead of scattered per-source.

### vis_classic

- **Exact mode** — vis_classic now runs as a faithful Winamp-replica visualizer with full FFT, bar, and color fidelity matching the original Nullsoft implementation.
- **Scoped profiles** — the main window and spectrum window each maintain their own independent vis_classic profile and fit-to-width setting. Changing one doesn't affect the other.
- **Skin visualization defaults** — skins can declare a default visualization mode and vis_classic profile in skin.json. The bundled classic skin defaults to the Purple Neon profile.
- **Bundled profile pack** — a full set of classic vis_classic profiles are included by default for quick switching.
- **Transparent background controls** — skins can default vis_classic transparency per-window and control its opacity independently for main vs spectrum windows.

### New Visualizations

- **Snow mode** — a new Metal spectrum shader that renders the frequency spectrum as falling snow particles.

### Classic Library UI

- **Local album and artist ratings** — albums and artists in your local library can now be rated directly in the classic browser. Ratings appear in both list view and art view.
- **Art mode interactions** — single-click an item in art view to rate it; double-click to cycle through its available artwork.
- **Date sorting parity** — the classic library browser now sorts by date and year using the same logic as the modern UI, consistently across all connected sources.
- **Replace Queue in library menus** — the "Replace Queue" action was missing from classic library context menus; it is now present alongside Play and Add to Queue.
- **Source radio parity** — source radio tabs in the classic browser now match the modern UI's behavior including F5 refresh support.
- **Watch folder manager** — manage watched local-library folders (rescan, reveal in Finder, remove with counts) from a dedicated dialog.

### Modern EQ

- **Preset buttons rework** — the preset button row now stretches to fill the available width, buttons are always enabled regardless of whether the EQ is active, and double-clicking a band's label resets that band to 0 dB.

### Other

- **Natural numeric sorting** — library tracks, albums, and artists sort in natural order (Track 2 before Track 10) consistently across all sources.
- **Modern skin bundles** — portable modern skins can be imported as `.nsz` (ZIP) bundles via UI → Modern → Load Skin....
- **Skin import persistence** — imported skins persist and remain selectable in future sessions.
- **Get More Skins** — a link to the skins directory is now in the Classic UI skin menu.
- **Credential storage hardened** — server credentials are stored in the data-protection keychain with a reduced attack surface. Dev builds use UserDefaults to avoid repeated Keychain authorization prompts during development.
- **Licensing/provenance** — added third-party license notices and waveform provenance documentation for distribution.

### Bug Fixes

- Fixed a streaming crossfade deadlock between the crossfade timer and `AVAudioEngine.stop()`
- Fixed streaming playlist restore by refreshing service-backed track URLs when needed (Plex/Subsonic/Jellyfin/Emby)
- Fixed audio engine state desync when handing off from cast back to local playback
- Fixed radio-to-local playback handoff leaving the engine in a stopped state
- Fixed library multi-remove hanging on large selections; added scoped local library clear actions
- Fixed classic library browser rendering artifacts (server bar transparency and incorrect text colors)
- Fixed volume slider not responding to arrow keys in the modern UI
- Fixed waveform window click-through during async waveform loading
- Reduced idle CPU and GPU usage across all spectrum visualization modes and during window dragging
- Improved Jellyfin loading resilience for large libraries (smaller page sizes, duplicate-page guards, background album warming)
