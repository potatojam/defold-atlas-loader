-- Run from the repository root with LuaJIT. No network or filesystem writes.
local function id(value) return value end
hash = id
local requests, delays, mounts, pending, events, callbacks
local function start()
    requests, delays, mounts, pending, events, callbacks = {}, {}, {}, {}, {}, {}
    sys = {get_save_file = function(key, name) return key .. "/" .. name end,
        get_config_number = function(_, default) return default end}
    timer = {delay = function(seconds, repeating, callback)
        assert(not repeating)
        delays[#delays + 1] = {seconds, callback}
    end}
    http = {request = function(url, method, cb, _, _, options)
        assert(method == "GET" and options.timeout == 60 and not pending[url])
        assert(options.path == "external_data/" .. url:sub(3))
        requests[#requests + 1], pending[url] = url, cb
    end}
    liveupdate = {
        LIVEUPDATE_OK = 0, is_built_with_excluded_files = function() return true end,
        get_mounts = function() return mounts end,
        add_mount = function(name, uri, priority, callback)
            assert(uri == "zip:external_data/" .. name and priority > 0)
            callbacks[name] = callback
            return 0
        end,
    }
    package.loaded["atlas_loader.mount_loader"] = nil
    local loader = require "atlas_loader.mount_loader"
    loader.events.add(function(event, data)
        events[event] = (events[event] or 0) + 1
        if event == loader.EVENTS.DATA_NOT_LOADED then
            assert(data.error ~= "nil" and type(data.may_reconnect) == "boolean")
            events.may_reconnect = data.may_reconnect
        end
    end)
    return loader
end

local function respond(name, code, error)
    local url = "./" .. name
    local callback = assert(pending[url])
    pending[url] = nil
    callback(nil, nil, {status = code, error = error})
    return callback
end

local function advance(seconds)
    local delay = assert(table.remove(delays, 1))
    assert(delay[1] == seconds)
    delay[2]()
end

local function mount(name, success)
    if success then mounts[#mounts + 1] = {name = name, priority = 1} end
    callbacks[name](nil, name, "", success and 0 or -1)
end

local file = {mount_key = "first", file_name = "assets.zip"}
for _, status in ipairs({0, 408, 429, 500, 503}) do
    local loader = start()
    loader.load(file)
    local late = respond(file.file_name, status, "unavailable")
    assert(loader.is_mount_processing("first") and #requests == 1 and not next(events))
    loader.load({mount_key = "second", file_name = file.file_name})
    assert(#requests == 1, "do not duplicate a shared download during backoff")
    advance(2)
    late(nil, nil, {status = 200})
    assert(not callbacks[file.file_name])
    respond(file.file_name, status)
    assert(#requests == 2 and not events.LOAD_COMPLETE)
    advance(5)
    respond(file.file_name, status)
    assert(#requests == 3 and not next(delays) and not loader.is_mount_processing("first"))
    assert(not loader.is_mount_processing("second") and not loader.is_mount_loaded("second"))
    assert(events.DATA_NOT_LOADED == 2 and events.LOAD_COMPLETE == 1)
    assert(events.may_reconnect)
    loader.load(file)
    assert(loader.is_mount_processing("second"))
    respond(file.file_name, 200)
    assert(not loader.is_mount_loaded("first") and loader.is_mount_processing("first"))
    mount(file.file_name, true)
    assert(loader.is_mount_loaded("first") and loader.is_mount_loaded("second"))
    assert(events.DATA_LOADED == 2 and events.LOAD_COMPLETE == 2)
end

for _, status in ipairs({301, 400, 403, 404, 410}) do
    local loader = start()
    loader.load(file)
    respond(file.file_name, status, "unavailable")
    assert(#requests == 1 and not next(delays) and events.DATA_NOT_LOADED == 1 and events.LOAD_COMPLETE == 1)
    assert(not events.may_reconnect)
end

local loader = start()
loader.attempt_count = 0
loader.load(file)
local priority = loader.get_file_data(file.file_name).priority
respond(file.file_name, 503)
assert(not next(delays) and events.DATA_NOT_LOADED == 1)
loader.load(file)
assert(loader.get_file_data(file.file_name).priority == priority, "a retry must not move this ZIP above other packs")
respond(file.file_name, 304)
mount(file.file_name, false)
assert(not loader.is_mount_loaded("first") and events.DATA_NOT_LOADED == 2)
assert(not events.may_reconnect)
loader.load(file)
respond(file.file_name, 200)
callbacks[file.file_name](nil, file.file_name, "", 0)
assert(not loader.is_mount_loaded("first") and events.DATA_NOT_LOADED == 3, "missing installed ZIP")
liveupdate.add_mount = function() return -1 end
loader.load(file)
respond(file.file_name, 200)
assert(not loader.is_mount_processing("first") and events.DATA_NOT_LOADED == 4)

loader = start()
loader.attempt_count = 0
loader.load({mount_key = "first", file_name = file.file_name, allow_old_mount = true})
respond(file.file_name, 503)
assert(loader.is_old_mount_available("first"))
loader.load({mount_key = "other", file_name = "other.zip"})
loader.load(file)
assert(loader.get_file_data(file.file_name).priority < loader.get_file_data("other.zip").priority)
respond(file.file_name, 200)
mount(file.file_name, true)
assert(not loader.is_old_mount_available("first") and events.LOAD_COMPLETE == 1)
respond("other.zip", 404)
assert(events.LOAD_COMPLETE == 2)

loader = start()
loader.load(file)
loader.load({mount_key = "other", file_name = "other.zip"})
respond(file.file_name, 503)
respond("other.zip", 200)
mount("other.zip", true)
assert(loader.is_mount_loaded("other") and not events.LOAD_COMPLETE)
advance(2)
respond(file.file_name, 304)
mount(file.file_name, true)
assert(events.LOAD_COMPLETE == 1 and events.DATA_LOADED == 2)
loader.load({mount_key = "cached", file_name = "other.zip"})
assert(loader.is_mount_loaded("cached") and #requests == 3)
loader.is_built_with_excluded_files = false
loader.load({mount_key = "bundled", file_name = "more.zip"})
assert(loader.is_mount_loaded("bundled") and #requests == 3)
print("Atlas Loader retry and mount checks passed")
