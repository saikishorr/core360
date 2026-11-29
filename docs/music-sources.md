# Live radio sources

Reviewed 2026-11-29. Audius is excluded; no API key or music-service account is used.

Core360 uses only the official [Radio Browser API](https://api.radio-browser.info/) and its [server API documentation](https://de1.api.radio-browser.info/). The directory is free to use in free or commercial software, without an availability guarantee. Station streams and artwork belong to their respective broadcasters; directory inclusion does not grant redistribution rights.

- Discover mirrors through `/json/servers` on `all.api.radio-browser.info`, falling back to documented DNS lookup/reverse lookup. Randomize mirrors and try another on failure; never depend on one fixed mirror.
- Send the generic `User-Agent: Core360/0.11.0` for directory, stream, metadata and logo requests. Report each user playback click using `/json/url/<stationuuid>`. Store station UUIDs rather than server-specific numeric ids.
- Default to `countrycode=IN`, votes descending, with name/language/tag filters and other-country choices. Require `lastcheckok=1` and HTTPS streams. HTTP-only Indian stations are counted in debug logging; the development query on 2026-11-29 returned 734 stations, including 128 hidden HTTP-only streams.
- Live radio defaults off under Settings → Media → Live radio (`media.radioEnabled`). Neither directory requests nor DNS discovery run while off. Old online-music consent is not reused. Search words, directory filters and station ids are sent; local-library contents never are. Ordinary network requests disclose the device's IP address to the directory/broadcaster. The settings explain this before opt-in.
- Streams are played in real time through the existing app-wide player. No audio downloads, offline cache or saved recordings; only the player's streaming buffer. HTTPS is enforced without enabling Android cleartext traffic or a local header proxy.
- ICY metadata updates the current media item, notification, mini-player and widget. Visible favourite station cards probe at most once every 30 seconds while foregrounded; their temporary buffers are discarded. Missing metadata falls back to LIVE.
- Favourites/recent station UUIDs plus cached names and HTTPS logo URLs stay in device-only preferences; fresh playback URLs are resolved from the directory. Listening totals remain device-only and separate local music from radio. No analytics or account identifiers are sent.
- Data saver prefers low-bitrate stations when Android reports cellular transport. Network errors retry within a roughly 30-second deadline, then offer a recoverable station-unavailable message.
