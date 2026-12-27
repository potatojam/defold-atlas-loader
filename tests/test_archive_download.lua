-- Run from the repository root with LuaJIT, without accessing the network.
local archive = require "atlas_loader.archive_download"
local filename, path = "event.zip", "/cache/event.zip"
local info = {file_name = filename, path_to_file = "https://example.invalid/"}
local pending, delayed, mount, installed, calls, saved, connected
hash = function(v) return "#" .. v end
sys = {
    NETWORK_DISCONNECTED = 0,
    get_connectivity = function() return connected and 1 or 0 end,
    get_config_number = function(k) assert(k == "network.http_timeout"); return 17 end,
}
timer = {
    delay = function(seconds, repeating, callback)
        assert(not delayed)
        delayed = {seconds = seconds, repeating = repeating, callback = callback}
        return delayed
    end,
    cancel = function(handle) assert(handle == delayed); delayed = nil end,
}
local function advance(seconds, repeating)
    local current = assert(delayed)
    assert(current.seconds == seconds and current.repeating == (repeating == true))
    if not repeating then delayed = nil end
    current.callback(nil, current)
end
http = {request = function(url, method, cb, _, _, options)
    assert(not pending and method == "GET" and url == info.path_to_file .. filename)
    assert(options.path == path and options.timeout == 17)
    pending = cb
end}
local function reply(status)
    local cb = assert(pending)
    pending = nil
    cb(nil, nil, {status = status})
    return cb
end
liveupdate = {
    LIVEUPDATE_OK = 0,
    get_mounts = function() return installed end,
    add_mount = function(name, uri, priority, cb)
        assert(name == filename and uri == "zip:" .. path and priority == 8 and not mount)
        mount = cb
        return 0
    end,
}
local function record(ok, reason, reconnect)
    calls[#calls + 1] = {ok = ok, reason = reason, reconnect = reconnect}
end
local active = true
local options = {active = function() return active end}
calls, installed, saved, connected = {}, {{name = "_base", priority = 7}}, 0, true

-- An event expires in the middle of backoff. No new GET or mount is allowed.
archive.fetch(info, path, record, options)
local stale = reply(503)
active = false
advance(2)
stale(nil, nil, {status = 200})
assert(#calls == 1 and not calls[1].ok and not calls[1].reconnect and not pending and not mount)

-- The IndexedDB hook runs only for fresh downloads. A mount must be accepted.
html5 = {run = function(code)
    if code:find("Module.persistentSync()", 1, true) then saved = saved + 1 end
end}
active = true
archive.fetch(info, path, record, options)
reply(200)
assert(saved == 1 and #calls == 1)
local rejected = mount
mount = nil
rejected(nil, nil, nil, -1)
advance(2)
reply(304)
rejected(nil, nil, nil, 0)
assert(saved == 1 and #calls == 1)
installed[2] = {name = hash(filename), priority = 8}
mount(nil, nil, nil, 0)
mount(nil, nil, nil, -1)
assert(#calls == 2 and calls[2].ok and not delayed)
archive.fetch(info, path, record, options)
assert(#calls == 3 and calls[3].ok and not pending and saved == 1)
installed[2], mount = nil, nil

-- A reconnect listener does not issue GETs or fire merely because time passes.
for _, web in ipairs({false, true}) do
    html5 = web and {run = function(code)
        assert(code:find("navigator.onLine", 1, true))
        return tostring(not connected)
    end} or nil
    connected = false
    archive.fetch(info, path, record)
    reply(0)
    assert(calls[#calls].reconnect and not delayed and not pending)
    local reconnected = 0
    local function on_restore() reconnected = reconnected + 1 end
    archive.on_reconnect(on_restore)
    advance(2, true)
    assert(reconnected == 0)
    connected = true
    advance(2, true)
    assert(reconnected == 1 and not delayed and not pending)
    local handle = archive.on_reconnect(on_restore)
    advance(2, true)
    assert(reconnected == 1)
    timer.cancel(handle)
end
print("Atlas Loader archive, expiry, cache and reconnect checks passed")
