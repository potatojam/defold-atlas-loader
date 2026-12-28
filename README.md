# Atlas Loader

Add [Atlas Loader 1.4.0](https://github.com/potatojam/defold-atlas-loader/archive/refs/tags/1.4.0.zip)
as a dependency in `game.project`, then fetch libraries in Defold.

## Example web bundle

The example uses a Defold [Archive Manifest](https://defold.com/manuals/archive-manifest/)
to put the external collection in `mount_5.zip`. Select all packages for an HTML5
bundle in the editor. The project hook copies the ZIP beside `index.html`.
With Bob, add `--all-packages` to the web bundle command and copy the ZIP from
`build/packages` beside `index.html`. Keep the package name in
`content.archivemanifest` and the filename in `example/main.gui_script` in sync.
The library still uses Defold's `liveupdate` API to mount downloads.

## Live Update downloads

Use `require "atlas_loader.mount_loader"` for ordinary ZIP downloads.
Call `mount_loader.load(info)` from a persistent script. Mount keys that
share a ZIP also share a single download. Temporary failures get two retries,
after 2 and 5 seconds. A missing ZIP (HTTP 404) fails immediately.
Set `mount_loader.attempt_count` to the number of retries after the first
request, or zero to disable retries. Additional retries wait 5 seconds each.
The loader uses the project's positive HTTP timeout or a 60-second fallback.

The loader marks an archive ready only after Defold accepts the mount.
On failure, wait for `DATA_NOT_LOADED` and offer the player a Retry action
that calls `mount_loader.load(info)` again. The message includes `mount_key`,
`error` and `may_reconnect`. Only transient network and server failures set
`may_reconnect` to true. A device reporting that it is offline can stop early.

## Custom downloads

Use `local archive = require "atlas_loader.archive_download"` when a game
needs to control which packs are active or restore a cached file.

- `archive.mounted(filename[, mounts])` checks the current mount list.
- `archive.mount(filename, path, priority, done)` mounts a local ZIP and calls
  `done(ok, reason)` after checking the result and the installed mount.
- `archive.fetch(info, path, done[, options])` accepts a file name in
  `info.file_name` and optional `path_to_file` and `priority` fields. Supply
  the local destination as `path`. The callback receives `ok, reason, may_reconnect`.
  Options include `retries` and an `active()` check before each GET. On
  HTML5 the downloader requests an IndexedDB sync after writing a fresh ZIP.
  Keep one call in flight per file.
- `archive.on_reconnect(callback)` watches local connectivity and calls back
  once after an offline-to-online transition. It sends no HTTP requests.
  Cancel the returned timer with `timer.cancel(handle)` on manual retry or
  when the pack is no longer needed.

## Tests

Run `luajit tests/test_mount_retries.lua` and `luajit tests/test_archive_download.lua`
from this repository for offline checks.
