--!nonstrict

local tr = noctalia.tr
local opened = false
local expanded
local page = 1
local pageSize = 36

local osRelease = noctalia.readFile("/etc/os-release") or ""
local distro = ("\n" .. osRelease):match('\nID="?([%w-]+)')
local variant = ("\n" .. osRelease):match('\nVARIANT_ID="?([%w-]+)')
local zypperMode
if variant ~= "transactional" then
    if distro == "opensuse-tumbleweed" or distro == "opensuse-slowroll" then
        zypperMode = "dup"
    elseif distro == "opensuse-leap" or distro == "opensuse" then
        zypperMode = "update"
    end
end

local function iconButton(glyph, tooltip, onClick, enabled)
    return ui.button({
        glyph = glyph,
        tooltip = tooltip,
        variant = "ghost",
        controlSize = "sm",
        enabled = enabled,
        onClick = onClick,
    })
end

local function refresh(target)
    local previous = noctalia.state.get("check_requested")
    noctalia.state.set("check_requested", {
        target = target,
        sequence = previous and previous.sequence + 1 or 1,
    })
end

local function pending(result)
    return result.status == "ok" and result.count > 0
end

local function currentState()
    local state = noctalia.state.get("updates") or {}
    local waiting = { status = "checking" }
    return state, state.zypper or waiting, state.flatpak or waiting
end

local function upgradeTargets(zypper, flatpak)
    return zypperMode and pending(zypper) and zypperMode or "no",
        noctalia.getConfig("enable_flatpak") and pending(flatpak)
end

local function quote(text)
    return "'" .. text:gsub("'", "'\\''") .. "'"
end

local function runInTerminal(action, arguments, terminalError)
    local directory = noctalia.pluginDataDir()
    if not directory or not noctalia.commandExists("python3") then
        noctalia.notifyError(tr("panel.title"), tr("panel.launch_error"))
        return
    end

    local command = table.concat({
        "python3", quote(noctalia.pluginDir() .. "/backend.py"), action, quote(directory),
    }, " ")
    for _, argument in ipairs(arguments) do
        command ..= " " .. quote(argument)
    end
    command ..= " || { printf '%s\\n' " .. quote(tr(terminalError)) .. "; read -r answer; }"

    if noctalia.runInTerminal(command) then
        panel.close()
    else
        noctalia.notifyError(tr("panel.title"), tr("panel.launch_error"))
    end
end

function refreshRepositories()
    local _, zypper = currentState()
    if zypper.status ~= "missing" and zypper.status ~= "checking" then
        runInTerminal("refresh", {}, "panel.refresh_terminal_error")
    end
end

function applyUpdates()
    local _, zypper, flatpak = currentState()
    local mode, includeFlatpak = upgradeTargets(zypper, flatpak)
    if zypper.status == "checking" or flatpak.status == "checking" or (mode == "no" and not includeFlatpak) then
        return
    end

    runInTerminal("upgrade", { mode, includeFlatpak and "yes" or "no" }, "panel.terminal_error")
end

local render

local function setPage(nextPage)
    page = nextPage
    render()
end

local function packageList(source)
    local packages = noctalia.state.get("packages_" .. source) or {}
    local count = #packages
    if count == 0 then
        return nil
    end
    local pages = math.ceil(count / pageSize)
    page = math.min(page, pages)
    local first = (page - 1) * pageSize + 1
    local last = math.min(page * pageSize, count)
    local rows = {}

    for index = first, last do
        local item = packages[index]
        local detail = item[2] .. " · " .. item[3]
        table.insert(rows, ui.column({
            key = tostring(index), gap = 2, paddingH = 10, paddingV = 5,
            tooltip = item[1] .. "\n" .. detail,
        }, {
            ui.label({ text = item[1], maxLines = 1, fontWeight = "semibold", fontSize = 13 }),
            ui.label({ text = detail, maxLines = 1, color = "on_surface_variant", fontSize = 11 }),
        }))
    end

    local viewportHeight = math.min((last - first + 1) * 49, 204)
    local contents = {
        ui.column({ height = viewportHeight, clip = true, align = "stretch" }, {
            ui.scroll({ key = source .. "-page-" .. page, flexGrow = 1, align = "stretch" }, rows),
        }),
    }
    if pages > 1 then
        table.insert(contents, ui.row({ gap = 6, align = "center", justify = "center" }, {
            iconButton("chevron-left", tr("panel.previous_page"), function() setPage(page - 1) end, page > 1),
            ui.label({ text = tr("panel.page", { page = page, total = pages }), fontSize = 12 }),
            iconButton("chevron-right", tr("panel.next_page"), function() setPage(page + 1) end, page < pages),
        }))
    end

    return ui.column({ gap = 4, align = "stretch", fill = "surface_container_high", radius = 9 }, contents)
end

local function category(source, name, glyph, result)
    local count = result.count
    local subtitle = result.status == "ok" and noctalia.trp("panel.packages", count)
        or tr("status." .. result.status)
    local canExpand = count ~= nil and count > 0
    local showing = canExpand and expanded == source
    local header = {
        ui.glyph({ name = glyph, size = 18, color = "primary" }),
        ui.column({ gap = 2, flexGrow = 1 }, {
            ui.label({ text = name, fontSize = 14, fontWeight = "semibold" }),
            ui.label({ text = subtitle, fontSize = 12, color = "on_surface_variant" }),
        }),
    }
    if source == "zypper" then
        table.insert(header, iconButton("database", tr("panel.refresh_repositories"), "refreshRepositories",
            result.status ~= "missing" and result.status ~= "checking"))
    end
    table.insert(header, iconButton("refresh", tr("panel.check_source", { source = name }), function()
        refresh(source)
    end, result.status ~= "checking"))
    table.insert(header, iconButton(showing and "chevron-up" or "chevron-down",
        tr(showing and "panel.collapse" or "panel.expand"), function()
            if showing then
                expanded = nil
            else
                expanded = source
            end
            page = 1
            render()
        end, canExpand))

    local rows = { ui.row({ align = "center", gap = 10 }, header) }
    if showing then
        table.insert(rows, packageList(source))
    end

    return ui.column({ key = source, gap = 8, padding = 10, align = "stretch",
        fill = "surface_container", radius = 12 }, rows)
end

function openSettings()
    noctalia.openSettings()
end

function refreshAll()
    refresh("all")
end

render = function()
    local state, zypper, flatpak = currentState()
    local enableFlatpak = noctalia.getConfig("enable_flatpak")
    local checking = zypper.status == "checking" or (enableFlatpak and flatpak.status == "checking")
    local subtitle = tr("panel.never_checked")
    if state.lastCheck then
        subtitle = tr("panel.last_checked", {
            date = noctalia.formatTime(tr("panel.date_format"), state.lastCheck),
            time = noctalia.formatTime(noctalia.timeFormat(), state.lastCheck),
        })
    end

    local rows = {
        ui.row({ align = "center", gap = 4 }, {
            ui.label({ text = tr("panel.title"), fontSize = 19, fontWeight = "bold", flexGrow = 1 }),
            iconButton("refresh", tr("panel.check"), "refreshAll", not checking),
            iconButton("settings", tr("panel.settings"), "openSettings", true),
        }),
        ui.label({ text = subtitle, fontSize = 12, color = "on_surface_variant" }),
        category("zypper", "Zypper", "package", zypper),
    }
    if enableFlatpak then
        table.insert(rows, category("flatpak", "Flatpak", "apps", flatpak))
    end

    local mode, includeFlatpak = upgradeTargets(zypper, flatpak)
    if not zypperMode and pending(zypper) then
        table.insert(rows, ui.label({ text = tr("panel.zypper_unsupported"),
            maxWidth = 370, maxLines = 2, fontSize = 12, color = "on_surface_variant" }))
    end
    table.insert(rows, ui.button({
        text = tr("panel.update"),
        tooltip = tr("panel.update_tooltip"),
        glyph = "download",
        variant = "primary",
        enabled = not checking and (mode ~= "no" or includeFlatpak),
        onClick = "applyUpdates",
    }))
    panel.render(ui.column({ gap = 10, padding = 12, align = "stretch" }, rows))
end

function onOpen()
    opened = true
    render()
end

function onClose()
    opened = false
end

noctalia.state.watch("updates", function()
    if opened then
        render()
    end
end)
