---
name: phone-remote
description: NullPlayer's phone remote — a web page the running app serves on the local network, to control it from a phone's browser. Use when changing the page, its API, pairing or the app-menu item, or when a phone cannot connect. Covers the routes, the pairing key and what it does and does not protect, the page's rules (one file, no build step, no outside requests), and testing without a phone.
---

# Phone remote

A phone, tablet or any other browser on the same network controls the **running app**: what plays, the
queue, shuffle, the sleep timer, and search over every connected source. There is no app to install.
Code: `Sources/NullPlayer/PhoneRemote/`, the menu in `App/ContextMenuBuilder+PhoneRemote.swift`, the page in
`Resources/PhoneRemote/index.html`.

| File | Owns |
|---|---|
| `PhoneRemoteServer` | on/off, the port, the pairing key and link, starting and stopping |
| `PhoneRemoteAPI` | one request in, one reply out: routes, the key check, headers, covers as JPEG |
| `PhoneRemotePlayer` | `PhoneRemoteState`, `PhoneRemoteQueue` and `PhoneRemoteCommand`: the player as the page sees it |
| `PhoneRemoteSearch` | a search's rows, and playing or queueing one |
| `PhoneRemotePairingWindow` | the window with the QR code |

## Turning it on

**nullPlayer ▸ Phone Remote ▸ Allow Phone Remote** in the app menu, and only there. Off until switched on,
in debug builds too: unlike the MCP server it listens beyond this Mac. Defaults: `phoneRemoteEnabled`,
`phoneRemotePort` (**8767**), `phoneRemotePairingKey`. They are ordinary defaults, so launch arguments set
them for one run: `-phoneRemoteEnabled YES -phoneRemotePort 8768 -phoneRemotePairingKey probe`.
Unpair All Phones cannot change a key given that way.

The tick is the setting (`isAllowed`), not whether the server runs. When another app had the port at launch, the
setting stays on and the menu says **Not running** under it; switching it off and on tries again. Switching it on
by hand while the port is taken shows an alert and leaves it off. A start's result is the switch's only while the
switch has not changed since (`switchChanges`): off and on again, the start after it has its own. A start runs in a
`Task`, after the press that asked for it; `start()` does nothing while the switch is off, so one still waiting when
the switch goes off never listens.

## Pairing and what it protects

- The QR code holds `http://<this Mac's LAN address>:<port>/#<key>`. A browser never sends the part after `#`,
  so the key stays out of request lines and logs. The page reads it from its own address and sends
  it as `Authorization: Bearer`, so a bookmark or a Home Screen icon stays paired.
- Without the key, every `/api/` path answers 401 and does nothing. Only the page itself and its icon are open.
- **Unpair All Phones** makes a new key; the old one stops at a phone's next request.
- It listens on every interface and does not look at who asks, so a VPN or tailnet that reaches this Mac reaches
  the page too. The key is the protection, not the network.
- It is plain HTTP. Someone able to read the network's traffic can read the key, and then control playback.
  So nothing the API returns may be a secret: errors pass through `redactingSensitiveURLQueryItems`, covers
  are sent as pictures and never as the server's URL, and no reply holds a track's URL.
- The page shows names from files and servers, so it sets them as text, never as HTML. Its
  `Content-Security-Policy` allows no outside request, and no script but the page's own, by its hash. So the page
  has one `<script>`, and no `onclick=` in its HTML.

## Routes

| Route | Reply |
|---|---|
| `GET /`, `/icon.png` | the page and its icon |
| `GET /api/state` | what plays, position, volume, shuffle, repeat, sleep timer, output; asked once a second |
| `GET /api/queue?offset=&limit=` | rows, at most 200, and the `version` of the queue they are from |
| `GET /api/cover` | the current cover as a JPEG |
| `GET /api/search?q=` | up to 60 matches from every connected source, by `MCPTools.hits`, and the sources that failed; `q` counts up to 200 characters. A local playlist is not among them: `MCPTools.sourceHits` asks only servers for playlists |
| `POST /api/command` | does one `PhoneRemoteCommand`, waits for it to take, and replies with the new state; 400 when a field its action needs is missing |
| `POST /api/pick` | plays or queues a search's row by `MCPTools.perform`; the state, or 409 with the reason as text |

- **A row is named twice.** `jump` carries the row and its track's id, and a pick carries the search's id, so a
  list that changed since the phone drew it never plays the wrong song.
- **An artist, album or playlist row is kept by name**, and looked up again when picked. A search keeps each
  source's server and library with its rows (`CLISourceResolver.selection`), and a pick after either changed is
  refused with "Search again": another library can have the name too. They are read once the servers restored at
  launch are connected (`SourceQueries.startupConnections`), as the search itself waits for them.
- **Play and Replace Queue is refused when none of the files exist** (`MCPTools.perform`, so for the MCP server's
  `play` too): `loadTracks` would leave an empty queue in place of the one playing.
- **Search and picking belong to the MCP server's tools.** Fix matching there, not here.
- **A pick that plays is a play like one pressed on the Mac.** It takes the play epoch when it is sent
  (`MCPTools.perform`, as `TrackVerb.run`), so a play still fetching its songs, on the Mac or by the MCP server, is
  dropped then, and stays dropped when the pick is refused. `radio-streaming` has the epoch's rules.
- **The phone never selects another library on the Mac.** Its searches, and the rows they return, pass
  `keepsLibrary`: a server showing films is not searched, and the page says to choose a music library on the Mac.
  The MCP server's own tools still select one.
- **The queue has two stamps in the state.** `queue` changes with its songs and their order, and the page goes back to
  the current song. `queueVersion` also changes when a row is filled in, such as a length read later, and the page
  only reads its rows again. It is the engine's `playlistVersion`, so a poll does not read a long queue to compare it.
- A command waits up to 1.5 s for its result, a seek on a cast too, so the reply is not the state before it. A skip
  or a jump on a cast waits for the device to take the song: the queue moves to a file's row before that.
- Play and pause do nothing when the player already does so, except on an audio cast: its state follows the device,
  so a press can come while the one before it is on its way, and is sent after it.
- `serial` counts the states read. Replies can cross on their way, and the page keeps the highest.
- Shuffle is one value, `off`, `songs` or `albums`: the engine's `shuffleMode`.
- **Pictures are scaled and encoded off the main thread**, and the icon, which needs no key, only once.

## The page

One file: HTML, CSS and plain JavaScript, with no library and no build step. Rules worth keeping:

- The queue draws only the rows on screen; queues of 16,000 tracks are normal.
- A slider sends its newest value once the last one was answered (`dragger`), never one request per movement.
- A press shows its result at once (`guess`); the reply corrects it. A poll sent before a press is dropped, and
  so is one during a command. A pick can take a minute, so polls go on during it. Of several commands' replies the
  page shows the one with the highest `serial`, once the last is in.
- A request's time limit covers reading the reply's body (`api`'s `read`), not only its headers.
- Typing searches from the third letter; the Search key sends any length.
- The Search key searches again with the same words: a library selected on the Mac since has other rows. Typing
  the same words again does not.
- A request that failed is told by `reason`: the player's own words, or "Can't reach nullPlayer", never the browser's.
- Panels follow the phone's own Back. The layouts are portrait, landscape, and two columns from 900 px.

## Testing

- `PhoneRemoteTests`: the key, bad requests, queue paging, stale rows, rows filled in later,
  shuffle, the sleep timer, a seek and a skip on a cast, search rows, a row after its library changed, a
  replacement with no file left, the menu's switch, a taken port, a start outlived by the switch, a switch-off
  before the start ran.
- **By hand, without a phone:** switch it on, choose **Copy Link** in the QR window and open it in any browser,
  then use the browser's device view for the phone layouts. The iOS Simulator's Safari can open it too.
- A phone that cannot connect: same Wi-Fi (guest networks often block it), a VPN on either side, or macOS's
  firewall refusing NullPlayer (**System Settings ▸ Network ▸ Firewall**).
