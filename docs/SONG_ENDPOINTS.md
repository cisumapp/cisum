# Share Now Playing

Settings > Share Now Playing lets a listener add any https address. While it is on, cisum sends the
playing song from the device straight to that address. Addresses and keys are kept in the device's
Keychain. They never go to cisum's servers.

## What an address receives

A `POST` with a JSON body, plus `Authorization: Bearer <key>` if the listener set a key:

```json
{
  "event": "playing",
  "title": "Song",
  "artist": "Artist",
  "album": "Album",
  "artworkURL": "https://…",
  "duration": 214.3,
  "position": 12.8
}
```

- `event` is `playing`, `paused` or `stopped`. `stopped` comes with no other fields.
- `album`, `artworkURL` and `duration` (in seconds) are left out when unknown.
- It is sent when the song changes, pauses, resumes, is seeked or stops. There is no regular
  heartbeat, so treat a song as over once `duration - position` seconds have passed.
- Answer with any 2xx status. Redirects are not followed, and a failed update is not repeated.

## Discord

A channel webhook URL works as it is. cisum posts one message and edits it as songs change. This is a
message in a channel, not the "Listening to" status on a Discord profile.
