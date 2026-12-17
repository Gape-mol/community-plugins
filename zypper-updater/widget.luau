--!nonstrict

local customIcon = noctalia.string.trim(noctalia.getConfig("widget_icon"))
local automaticIcon = customIcon == "" or customIcon:lower() == "u+f314"
-- Earlier releases stored literal characters in the same setting.
local isLiteral = customIcon ~= "" and (
    utf8.len(customIcon) == 1 or not customIcon:match("^[%w_+%-]+$")
)
local nerdFont

local function render(state)
    local text = "…"
    if state and state.zypper and state.flatpak then
        local zypper = state.zypper
        local flatpak = state.flatpak
        local total = (zypper.count or 0) + (flatpak.count or 0)
        local checking = zypper.status == "checking" or flatpak.status == "checking"
        if flatpak.status == "error" or flatpak.retrying then
            text = "?"
        elseif not checking then
            text = zypper.status ~= "ok" and (total > 0 and tostring(total) .. "+?" or "?") or tostring(total)
        elseif total > 0 then
            text = tostring(total) .. "…"
        end
    end

    local icon = ui.glyph({ name = "package", size = 16 })
    if automaticIcon then
        if nerdFont then
            icon = ui.label({ text = utf8.char(0xf314), fontFamily = nerdFont, fontSize = 16 })
        end
    elseif isLiteral then
        icon = ui.label({ text = customIcon, fontFamily = nerdFont, fontSize = 16 })
    else
        icon = ui.glyph({ name = customIcon, size = 16 })
    end
    local container = barWidget.isVertical() and ui.column or ui.row
    barWidget.render(container({ gap = 5, align = "center" }, {
        icon, ui.label({ text = text, fontWeight = "semibold" }),
    }))
end

barWidget.setTooltip(noctalia.tr("panel.title"))
noctalia.state.watch("updates", render)
render(noctalia.state.get("updates"))

if (automaticIcon or isLiteral) and noctalia.commandExists("fc-list") then
    noctalia.runAsync({ "fc-list", ":charset=f314", "--format", "%{family[0]}\n" }, function(result)
        if result.exitCode == 0 then
            for family in result.stdout:gmatch("[^\r\n]+") do
                if family:find("Nerd Font", 1, true) then
                    nerdFont = family
                    break
                end
            end
            render(noctalia.state.get("updates"))
        end
    end)
end
