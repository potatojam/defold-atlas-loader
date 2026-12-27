# Welcome to Atlas Loader

## Live Update downloads

One GET per ZIP is active at a time. Temporary failures get two retries,
after 2 and 5 seconds. A missing ZIP (HTTP 404) fails immediately.
Set `mount_loader.attempt_count` to the number of retries after the first
request, or zero to disable retries. Additional retries wait 5 seconds each.

The loader marks an archive ready only after Defold accepts the mount.
On failure, wait for `DATA_NOT_LOADED` and offer the player a Retry action
that calls `mount_loader.load(info)` again. The loader does not poll the server.

Run `luajit tests/test_mount_retries.lua` from this repository for offline checks.
