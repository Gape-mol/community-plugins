--!nonstrict

local sources = { "zypper", "flatpak" }
local results = {}
local lastCheck
local check
local recheckZypper = false
local checkInterval = noctalia.getConfig("check_interval") * 60000
local flatpakRetryInterval = 5 * 60000
local nextChecks = {}

local function scheduleUpdate()
    local now = noctalia.nowMs()
    local nextCheck = math.min(nextChecks.zypper or math.huge, nextChecks.flatpak or math.huge)
    local delay = nextCheck == math.huge and checkInterval or nextCheck - now
    noctalia.setUpdateInterval(math.max(16, delay))
end

local function publish()
    noctalia.state.set("updates", {
        zypper = results.zypper,
        flatpak = results.flatpak,
        lastCheck = lastCheck,
    })
end

local function flatpakPackages(output)
    local packages = {}
    for ref in output:gmatch("%S+") do
        local kind, name, arch, branch = ref:match("^([^/]+)/([^/]+)/([^/]+)/([^/]+)$")
        if kind ~= "app" and kind ~= "runtime" then
            return nil
        end
        table.insert(packages, { name, branch, arch })
    end
    table.sort(packages, function(a, b) return a[1] < b[1] end)
    return packages
end

local commands = {
    zypper = { "python3", noctalia.pluginDir() .. "/backend.py", "query" },
    flatpak = { "flatpak", "remote-ls", "--updates", "--all", "--arch=*", "--columns=ref:full" },
}
local parsers = { zypper = noctalia.json.decode, flatpak = flatpakPackages }

local function complete(source, status, packages)
    if packages then
        noctalia.state.set("packages_" .. source, packages)
    end
    results[source] = { status = status, count = packages and #packages }
    lastCheck = os.time()
    local interval = source == "flatpak" and status == "error" and flatpakRetryInterval or checkInterval
    nextChecks[source] = noctalia.nowMs() + interval
    if source == "zypper" and recheckZypper then
        recheckZypper = false
        check("zypper")
        return
    end
    publish()
    scheduleUpdate()
end

local function launch(source)
    local started = noctalia.runAsync(commands[source], function(result)
        if result.exitCode == 0 and not result.timedOut and not result.stdoutTruncated then
            local packages = parsers[source](result.stdout)
            if type(packages) == "table" then
                complete(source, "ok", packages)
                return
            end
        end
        local reason = "exit " .. result.exitCode
        if result.timedOut then
            reason = "timeout"
        elseif result.stdoutTruncated then
            reason = "truncated output"
        elseif result.exitCode == 0 then
            reason = "unexpected output"
        end
        noctalia.log(source .. " update check failed (" .. reason .. "): " .. result.stderr:sub(1, 500))
        complete(source, "error")
    end, 60000)

    if not started then
        complete(source, "error")
    end
end

check = function(target, dueOnly)
    local now = noctalia.nowMs()
    local pending = {}
    for _, source in ipairs(sources) do
        local previous = results[source]
        if (target == nil or target == "" or target == "all" or target == source)
            and (not dueOnly or (nextChecks[source] and nextChecks[source] <= now))
            and (not previous or previous.status ~= "checking") then
            if source == "flatpak" and not noctalia.getConfig("enable_flatpak") then
                results[source] = { status = "disabled" }
                nextChecks[source] = nil
            elseif not noctalia.commandExists(source) or (source == "zypper" and not noctalia.commandExists("python3")) then
                results[source] = { status = "missing" }
                nextChecks[source] = now + checkInterval
            else
                results[source] = {
                    status = "checking",
                    count = previous and previous.count,
                    retrying = previous and previous.status == "error",
                }
                nextChecks[source] = nil
                table.insert(pending, source)
            end
        end
    end

    publish()
    for _, source in ipairs(pending) do
        launch(source)
    end
    scheduleUpdate()
end

function update()
    check(nil, true)
end

function onIpc(event, target)
    if event == "check" then
        if target == "zypper" and results.zypper and results.zypper.status == "checking" then
            recheckZypper = true
            return
        end
        check(target)
    end
end

noctalia.state.watch("check_requested", function(request)
    check(request.target)
end)
check()
