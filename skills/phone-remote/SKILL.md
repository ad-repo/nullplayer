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
  `Content-Security-Policy` allows no outside request.

## Routes

| Route | Reply |
|---|---|
| `GET /`, `/icon.png` | the page and its icon |
| `GET /api/state` | what plays, position, volume, shuffle, repeat, sleep timer, output; asked once a second |
| `GET /api/queue?offset=&limit=` | rows, at most 200, and the queue's `revision` |
| `GET /api/cover` | the current cover as a JPEG |
| `GET /api/search?q=` | up to 60 matches from every connected source, by `MCPTools.hits`, and the sources that failed |
| `POST /api/command` | does one `PhoneRemoteCommand`, waits for it to take, and replies with the new state; 400 when a field its action needs is missing |
| `POST /api/pick` | plays or queues a search's row by `MCPTools.perform`; the state, or 409 with the reason as text |

- **A row is named twice.** `jump` carries the row and its track's id, and a pick carries the search's id, so a
  list that changed since the phone drew it never plays the wrong song.
- **Search and picking belong to the MCP server's tools.** Fix matching there, not here.
- Shuffle is one value, `off`, `songs` or `albums`: the engine's `shuffleMode`.
- **Pictures are scaled and encoded off the main thread**, and the icon, which needs no key, only once.

## The page

One file: HTML, CSS and plain JavaScript, with no library and no build step. Rules worth keeping:

- The queue draws only the rows on screen; queues of 16,000 tracks are normal.
- A slider sends its newest value once the last one was answered (`dragger`), never one request per movement.
- A press shows its result at once (`guess`); the reply corrects it. A poll sent before a press is dropped, and
  so is one during a command. A pick can take a minute, so polls go on during it.
- Panels follow the phone's own Back. The layouts are portrait, landscape, and two columns from 900 px.

## Testing

- `PhoneRemoteTests`: the key, bad requests, queue paging, stale rows, shuffle, the sleep timer, search rows, a taken port.
- **By hand, without a phone:** switch it on, choose **Copy Link** in the QR window and open it in any browser,
  then use the browser's device view for the phone layouts. The iOS Simulator's Safari can open it too.
- A phone that cannot connect: same Wi-Fi (guest networks often block it), a VPN on either side, or macOS's
  firewall refusing NullPlayer (**System Settings ▸ Network ▸ Firewall**).
