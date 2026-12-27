-- Per-archive Live Update transfers. Keep callbacks and timers on the persistent loader.
local M = {}
local delays = {2, 5}

function M.mounted(filename, mounts)
    local key = hash(filename)
    for _, mount in pairs(mounts or liveupdate.get_mounts()) do
        if mount.name == filename or mount.name == key then return true end
    end
    return false
end

local function next_priority()
    local priority = 1
    for _, mount in pairs(liveupdate.get_mounts()) do
        priority = math.max(priority, mount.priority + 1)
    end
    return priority
end

-- Some errors return immediately without calling back. Accept each result once.
function M.mount(filename, path, priority, done)
    local finished = false
    local function finish(result)
        if finished then return end
        finished = true
        if result == liveupdate.LIVEUPDATE_OK and M.mounted(filename) then
            done(true)
        else
            done(false, "Cannot mount " .. filename .. " (result " .. tostring(result) .. ")")
        end
    end
    local status = liveupdate.add_mount(filename, "zip:" .. path, priority or next_priority(), function(_, _, _, result)
        finish(result)
    end)
    if status ~= nil and status ~= liveupdate.LIVEUPDATE_OK then finish(status) end
end

-- Defold can start an IndexedDB sync when its HTTP temporary file closes,
-- before the ZIP is renamed. Queue a sync of the final path as well, even
-- when this is the last file written before the player closes the tab.
local function persist()
    if not html5 then return end
    local ok, err = pcall(html5.run, [[
        if (typeof Module !== "undefined" && typeof Module.persistentSync === "function") {
            Module.persistentSync()
        }
    ]])
    if not ok then print("Could not request archive sync: " .. tostring(err)) end
end

local function offline()
    if html5 then
        -- sys.get_connectivity() always reports connected in the web engine.
        local ok, value = pcall(html5.run, "typeof navigator !== 'undefined' && navigator.onLine === false")
        return ok and (value == "true" or value == true)
    end
    return sys.get_connectivity and sys.get_connectivity() == sys.NETWORK_DISCONNECTED
end

-- Optional recovery for callers with a Retry UI. Never treat a server error
-- or the passage of time alone as evidence that connectivity was restored.
function M.on_reconnect(callback)
    local disconnected = offline()
    return timer.delay(2, true, function(_, handle)
        local was_offline = disconnected
        disconnected = offline()
        if was_offline and not disconnected then
            timer.cancel(handle)
            callback()
        end
    end)
end

---Fetch and mount one ZIP. Call done(ok, error, may_reconnect) exactly once.
---@param info table file_name, optional path_to_file and priority
---@param path string Local ZIP path
---@param done function
---@param options table|nil retries, active (check before each GET)
function M.fetch(info, path, done, options)
    options = options or {}
    local retries = options.retries or #delays
    local filename = info.file_name
    local url = (info.path_to_file or "./") .. filename
    -- Preserve the project's HTTP timeout. Defold's unset default is unlimited.
    local timeout = sys.get_config_number("network.http_timeout", 0) or 0
    local attempt = 0
    local request

    local function failed(reason, retryable, network)
        if retryable and attempt <= retries and not (network and offline()) then
            timer.delay(delays[math.min(attempt, #delays)], false, request)
        else
            done(false, reason, network)
        end
    end

    request = function()
        if options.active and not options.active() then return done(false, "Inactive archive") end
        if M.mounted(filename) then return done(true) end
        attempt = attempt + 1
        local received = false
        http.request(url, "GET", function(_, _, response)
            if received then return end
            received = true
            local status = response.status or 0
            if (status == 200 or status == 304) and not response.error then
                if status == 200 then persist() end
                M.mount(filename, response.path or path, info.priority, function(ok, reason)
                    if ok then return done(true) end
                    failed(reason, true, false)
                end)
            else
                local transient = status == 0 or status == 408 or status == 429 or status >= 500
                -- An otherwise successful response without a usable ZIP can be retried.
                local retryable = transient or (status >= 200 and status < 300)
                failed(response.error or ("HTTP " .. status .. " for " .. filename), retryable, transient)
            end
        end, {}, nil, {path = path, timeout = timeout > 0 and timeout or 60})
    end
    request()
end

return M
