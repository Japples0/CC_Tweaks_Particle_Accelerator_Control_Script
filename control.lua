-- Oritech Particle Accelerator controller for CC: Tweaked + Advanced Peripherals
--
-- The accelerator controller is not a ComputerCraft inventory/peripheral in this
-- setup. Item insertion therefore has to happen through a real inventory path:
-- push into a staging inventory, hopper, dropper, or item interface that is a
-- peripheral, then let a pipe/transporter move that item into the accelerator.
--
-- Mekanism logistical transporter pattern:
-- source chest -> ComputerCraft pushItems -> empty staging chest/barrel
-- staging chest/barrel -> logistical transporter -> accelerator inventory
-- Keep the transporter off the source chest unless it is separately gated, or it
-- may steal the ingredient before the target speed trigger.

--------------------------------------------------
-- Recipes
--------------------------------------------------

local recipes = {
    {"minecraft:redstone", "minecraft:rotten_flesh", 500, "Enderic Compound", false},
    {"oritech:overcharged_crystal", "minecraft:netherite_ingot", 15000, "Nether Star", false},
    {"minecraft:reinforced_deepslate", "oritech:duratium_dust", 8000, "Heavy Core", false},
    {"oritech:adamant_dust", "minecraft:netherrack", 2500, "Netherite Scrap", false},
    {"oritech:coal_dust", "oritech:coal_dust", 2500, "Diamond", false},
    {"oritech:fluxite", "oritech:energite_dust", 5000, "Overcharged Crystal", false},
    {"oritech:fluxite", "oritech:uranium_dust", 2500, "Plutonium Dust", false},
    {"oritech:electrum_dust", "minecraft:redstone", 1000, "Fluxite", false},
    {"minecraft:feather", "minecraft:saddle", 10000, "Elytra", false},
    {"minecraft:ender_pearl", "minecraft:amethyst_shard", 1000, "Echo Shard", false},
    {"oritech:gold_dust", "oritech:gold_dust", 500, "Platinum Dust", false},
    {"minecraft:ender_pearl","minecraft:ender_pearl", 10000, "End Incursion", true},
    {"minecraft:fire_charge", "minecraft:fire_charge", 5000, "Nether Incursion", true},
    {"oritech:overcharged_crystal", "minecraft:end_portal", 15000, "BLACK HOLE", true}
}

--------------------------------------------------
-- User configuration
--------------------------------------------------

local redstone_input_side = nil -- nil, "bottom", "top", "left", "right", "front", "back"

local source_inventory_name = "bottom"
local source_slot = 1

-- "auto" prefers an inventory target, then relay, then direct redstone.
-- "inventory" pushes into a modemmed staging inventory/hopper/dropper/item interface.
-- For Mekanism transporters, set this target to the empty inventory that feeds
-- the transporter, not the transporter itself.
-- "relay" pulses an Advanced Peripherals redstone relay.
-- "redstone" pulses this computer's redstone output.
local injection_mode = "relay"
local injection_inventory_name = nil
local injection_target_slot = nil

local redstone_relay_side = "front"
local direct_redstone_output_side = nil
local injection_pulse_seconds = 0.50
local manual_gui_enabled = true

-- Recipes whose final field is true are treated as incursion risks. They never
-- inject automatically: the controller cuts power, opens the drain, and sounds
-- a countdown until either ingredient is removed.
local incursion_countdown_seconds = 10
local incursion_alarm_volume = 3

-- Emergency STOP hopper. Wire this to a different relay side from the normal
-- injector. Leave this disabled until the side is connected and tested.
-- Set relay_name only when the STOP system uses a separate redstone relay.
local incursion_failsafe_enabled = false
local incursion_failsafe_relay_name = nil -- nil uses the first redstone relay found
local incursion_failsafe_relay_side = "front"
local incursion_failsafe_pulse_seconds = 0.50
local incursion_failsafe_speed_margin = 100

-- Power control. The preferred setup is a Draconic Evolution flux gate connected
-- directly to the ComputerCraft wired network. The script will set its FE/t flow
-- directly when the flux gate exposes Draconic's ComputerCraft methods.
--
-- Fallback relay setup:
--   relay front -> item release torch pulse
--   relay back  -> flux gate redstone input
local power_control_mode = "flux_gate_peripheral" -- "flux_gate_peripheral", "flux_gate_relay", "flux_gate_redstone", "energy_detector"
local flux_gate_name = nil -- nil auto-detects a flux gate-like peripheral
local flux_gate_min_flow = 1000
local flux_gate_max_flow = 5000000

-- Optional second flux gate that dumps stored cable energy into a blank creative
-- energy cube. This is only opened by pressing CUT in the GUI.
local drain_flux_gate_enabled = true
local drain_flux_gate_name = nil -- nil uses the second detected flux gate
local drain_flux_gate_flow = 5000000
local swap_auto_flux_gate_order = true
local drain_flux_gate_inverted = false

local flux_gate_relay_name = nil -- nil uses the first redstone relay found
local flux_gate_relay_side = "back"
local flux_gate_direct_side = nil
local flux_gate_min_signal = 1
local flux_gate_max_signal = 15

-- Legacy energy-detector settings. Kept as a fallback control mode, but the
-- flux gate mode above is now the normal path.
local maximum_transfer_rate = 5000000
local fallback_maximum_transfer_rate = 5000000
local unlimited_transfer_rate_limit = 1000000000

-- Never allow a non-zero throttle to drop below this FE/t.
local minimum_transfer_rate = 1000

local minimum_power = 0.15
local taper_exponent = 3
local emergency_overspeed = 1.05
local collision_trigger_power = 0

-- Calibration is useful only if getTransferRate reports a reliable non-zero
-- value during early acceleration. Leave this false for a fixed 5M FE/t ceiling.
local enable_transfer_calibration = false
local calibration_seconds = 0.35
local calibration_headroom = 1.25
local calibration_max_progress = 0.25

local control_interval = 0.05
local idle_interval = 0.90

local auto_climb_enabled = true
local manual_power = 1
local power_trim = 0
local power_step = 0.05

--------------------------------------------------
-- Peripheral helpers
--------------------------------------------------

local block_reader_type = "block_reader"
local inventory_type = "inventory"
local redstone_relay_type = "redstone_relay"
local energy_detector_type = "energy_detector"
local speaker_type = "speaker"

local function hasType(name, peripheral_type)
    local ok, result = pcall(peripheral.hasType, name, peripheral_type)
    return ok and result
end

local function wrap(name)
    local ok, result = pcall(peripheral.wrap, name)
    if ok then
        return result
    end
    return nil
end

local function join(list)
    if #list == 0 then
        return "(none)"
    end
    return table.concat(list, ", ")
end

local function hasMethod(name, method_name)
    local ok, methods = pcall(peripheral.getMethods, name)
    if not ok or not methods then
        return false
    end

    for _, method in ipairs(methods) do
        if method == method_name then
            return true
        end
    end

    return false
end

local function looksLikeFluxGate(name)
    return hasMethod(name, "setSignalLowFlow")
        or hasMethod(name, "setSignalHighFlow")
        or hasMethod(name, "setFlowOverride")
        or hasMethod(name, "setOverrideEnabled")
        or hasMethod(name, "setOverrideMode")
end

local speaker_name

for _, name in ipairs(peripheral.getNames()) do
    if peripheral.hasType(name,"speaker") then
        speaker_name = name
        break
    end
end

local speaker = speaker_name and peripheral.wrap(speaker_name)

local names = peripheral.getNames()
local block_reader_names = {}
local inventory_names = {}
local detector_names = {}
local redstone_relay_names = {}
local flux_gate_candidate_names = {}

for _, name in ipairs(names) do
    if hasType(name, block_reader_type) then
        table.insert(block_reader_names, name)
    end

    if hasType(name, inventory_type) then
        table.insert(inventory_names, name)
    end

    if hasType(name, energy_detector_type) then
        table.insert(detector_names, name)
    end

    if hasType(name, redstone_relay_type) then
        table.insert(redstone_relay_names, name)
    end

    if looksLikeFluxGate(name) then
        table.insert(flux_gate_candidate_names, name)
    end
end

local block_reader_name = block_reader_names[1]

if not block_reader_name then
    print("Missing block reader")
    error()
end

local function chooseSourceInventory()
    if source_inventory_name then
        if not hasType(source_inventory_name, inventory_type) then
            print("Configured source inventory is not visible: " .. source_inventory_name)
            error()
        end
        return source_inventory_name
    end

    if hasType("bottom", inventory_type) then
        return "bottom"
    end

    if #inventory_names == 1 then
        return inventory_names[1]
    end

    if #inventory_names == 0 then
        print("Missing source inventory")
    else
        print("Multiple inventories found. Set source_inventory_name.")
        print(join(inventory_names))
    end
    error()
end

local source_name = chooseSourceInventory()

local function chooseInjectionInventory()
    if injection_inventory_name then
        if not hasType(injection_inventory_name, inventory_type) then
            print("Configured injection inventory is not visible: " .. injection_inventory_name)
            error()
        end
        return injection_inventory_name
    end

    local candidates = {}
    for _, name in ipairs(inventory_names) do
        if name ~= source_name then
            table.insert(candidates, name)
        end
    end

    if #candidates == 1 then
        return candidates[1]
    end

    if #candidates > 1 then
        print("Multiple injection inventories found. Set injection_inventory_name.")
        print(join(candidates))
        error()
    end

    return nil
end

local block_reader = wrap(block_reader_name)
local source_inventory = wrap(source_name)
local detectors = {}

for _, name in ipairs(detector_names) do
    table.insert(detectors, wrap(name))
end

if power_control_mode == "energy_detector" then
    -- Fail open on startup. Energy detectors keep their transfer limit after the
    -- program exits, so a crash after an emergency cutoff can leave them stuck at 0.
    for _, detector in ipairs(detectors) do
        if detector then
            pcall(detector.setTransferRateLimit, maximum_transfer_rate or fallback_maximum_transfer_rate)
        end
    end
end

local redstone_relay_name = redstone_relay_names[1]
local redstone_relay = nil
if redstone_relay_name then
    redstone_relay = wrap(redstone_relay_name)
end

local incursion_failsafe_relay_name_resolved = nil
local incursion_failsafe_relay = nil
if incursion_failsafe_enabled then
    incursion_failsafe_relay_name_resolved = incursion_failsafe_relay_name or redstone_relay_name

    if not incursion_failsafe_relay_name_resolved or not incursion_failsafe_relay_side then
        print("Incursion STOP is enabled but relay name or side is missing.")
        print("Set incursion_failsafe_relay_side before starting the controller.")
        error()
    end

    incursion_failsafe_relay = wrap(incursion_failsafe_relay_name_resolved)
    if not incursion_failsafe_relay then
        print("Incursion STOP relay is not visible: " .. incursion_failsafe_relay_name_resolved)
        error()
    end
end

local flux_gate_name_resolved = flux_gate_name or flux_gate_candidate_names[1]
local drain_flux_gate_name_resolved = drain_flux_gate_name

if not drain_flux_gate_name_resolved then
    for _, candidate in ipairs(flux_gate_candidate_names) do
        if candidate ~= flux_gate_name_resolved then
            drain_flux_gate_name_resolved = candidate
            break
        end
    end
end

if swap_auto_flux_gate_order
    and not flux_gate_name
    and not drain_flux_gate_name
    and #flux_gate_candidate_names >= 2 then
    flux_gate_name_resolved = flux_gate_candidate_names[2]
    drain_flux_gate_name_resolved = flux_gate_candidate_names[1]
end

local flux_gate = nil
local drain_flux_gate = nil
if power_control_mode == "flux_gate_peripheral" then
    if not flux_gate_name_resolved then
        print("Power mode is flux_gate_peripheral, but no flux gate was found.")
        print("Attach a wired modem to the flux gate, then run flux_gate_methods.")
        error()
    end

    flux_gate = wrap(flux_gate_name_resolved)

    if drain_flux_gate_enabled then
        if not drain_flux_gate_name_resolved then
            print("Drain gate is enabled, but no second flux gate was found.")
            print("Attach a modem to the drain flux gate or set drain_flux_gate_enabled = false.")
            error()
        end

        if drain_flux_gate_name_resolved == flux_gate_name_resolved then
            print("Main and drain flux gate names are the same.")
            print("Set flux_gate_name and drain_flux_gate_name explicitly.")
            error()
        end

        drain_flux_gate = wrap(drain_flux_gate_name_resolved)
    end
end

local flux_gate_relay = nil
if power_control_mode == "flux_gate_peripheral" then
    -- Direct peripheral control selected above.
elseif power_control_mode == "flux_gate_relay" then
    local selected_relay_name = flux_gate_relay_name or redstone_relay_name

    if not selected_relay_name then
        print("Power mode is flux_gate_relay, but no redstone relay was found.")
        error()
    end

    flux_gate_relay = wrap(selected_relay_name)

    if not flux_gate_relay_side then
        print("Power mode is flux_gate_relay, but flux_gate_relay_side is missing.")
        error()
    end
elseif power_control_mode == "flux_gate_redstone" and not flux_gate_direct_side then
    print("Power mode is flux_gate_redstone, but flux_gate_direct_side is missing.")
    error()
elseif power_control_mode == "energy_detector" and #detector_names == 0 then
    print("Power mode is energy_detector, but no energy detectors were found.")
    error()
end

local injection_inventory_target = nil
local resolved_injection_mode = injection_mode

if injection_mode == "auto" or injection_mode == "inventory" then
    injection_inventory_target = chooseInjectionInventory()
end

if injection_mode == "auto" then
    if injection_inventory_target then
        resolved_injection_mode = "inventory"
    elseif redstone_relay and redstone_relay_side then
        resolved_injection_mode = "relay"
    elseif direct_redstone_output_side then
        resolved_injection_mode = "redstone"
    else
        print("No collision injector found.")
        print("Add a modemmed hopper/dropper/item interface, set redstone_relay_side,")
        print("or set direct_redstone_output_side for a physical inserter.")
        error()
    end
elseif injection_mode == "inventory" and not injection_inventory_target then
    print("Injection mode is inventory, but no target inventory was found.")
    print("Set injection_inventory_name to the hopper/dropper/item interface.")
    error()
elseif injection_mode == "relay" and (not redstone_relay or not redstone_relay_side) then
    print("Injection mode is relay, but relay or redstone_relay_side is missing.")
    error()
elseif injection_mode == "redstone" and not direct_redstone_output_side then
    print("Injection mode is redstone, but direct_redstone_output_side is missing.")
    error()
end


local incursion_alarm = {
    active = false,
    recipe_name = nil,
    deadline = 0,
    last_alarm_tick = -1,
    drain_engaged = false,
    failsafe_fired = false,
    failsafe_error = nil,
}


--------------------------------------------------
-- Terminal helpers
--------------------------------------------------

local line = 0
local last_content_line = 0
local setPower
local setDrainGate
local triggerCollision
local getIncursionSecondsRemaining
local findPresentIncursionRecipe

local function clearScreen()
    term.setCursorPos(1, 1)
    line = 0
end

local function writeLine(text, indent)
    line = line + 1
    term.setCursorPos(1 + (indent or 0), line)
    term.clearLine()
    term.write(tostring(text))

    if line > last_content_line then
        last_content_line = line
    end
end

local function status(text)
    line = line + 1
    term.setCursorPos(1, line)
    term.clearLine()
    term.write(tostring(text))

    if line > last_content_line then
        last_content_line = line
    end
end

local buttons = {}
local last_power_percent = 0
local last_power_output = 0
local drain_gate_open = false
local manual_controls_visible = false
local manual_relay_output_on = false
local manual_status = ""
local ui_dirty = true
local ui_snapshot = nil

local function clamp(value, low, high)
    if value < low then
        return low
    elseif value > high then
        return high
    end

    return value
end

local function setColor(fg, bg)
    if term.isColor and term.isColor() then
        if fg then
            term.setTextColor(fg)
        end
        if bg then
            term.setBackgroundColor(bg)
        end
    end
end

local function resetColor()
    setColor(colors.white, colors.black)
end

local function addButton(id, label, x, y, width, action)
    table.insert(buttons, {
        id = id,
        label = label,
        x = x,
        y = y,
        width = width,
        action = action,
    })
end

local function getUiLineCount()
    local lines = 3

    if manual_gui_enabled and manual_controls_visible then
        lines = 4
    end

    if incursion_alarm.active then
        lines = lines + 1
    end

    return lines
end

local function setRelayOutput(relay, side, enabled)
    if not relay or not side then
        return false
    end

    local ok = false

    if relay.setAnalogOutput then
        local success = pcall(relay.setAnalogOutput, side, enabled and 15 or 0)
        ok = ok or success
    end

    if relay.setOutput then
        local success = pcall(relay.setOutput, side, enabled)
        ok = ok or success
    end

    return ok
end

local function setInjectorRelayOutput(enabled)
    if not redstone_relay or not redstone_relay_side then
        manual_status = "Injector relay missing"
        ui_dirty = true
        return false
    end

    local present_incursion = findPresentIncursionRecipe and findPresentIncursionRecipe()
    if enabled and (incursion_alarm.active or present_incursion) then
        manual_status = "INCURSION LOCK: injector disabled"
        ui_dirty = true
        return false
    end

    local ok = setRelayOutput(redstone_relay, redstone_relay_side, enabled)

    if not ok then
        manual_status = "Relay output failed"
        ui_dirty = true
        return false
    end

    manual_relay_output_on = enabled
    manual_status = "Relay " .. redstone_relay_side .. ": " .. (enabled and "ON" or "off")
    ui_dirty = true
    return true
end

local function blockUnsafeControl()
    if not incursion_alarm.active then
        return false
    end

    manual_status = "INCURSION LOCK: remove an item"
    ui_dirty = true
    return true
end

local function drawButton(button)
    local active = false
    local locked = incursion_alarm.active and (
        button.id == "pulse"
        or button.id == "relay_toggle"
        or button.id == "drain_toggle"
        or button.id == "p50"
        or button.id == "p100"
        or button.id == "auto"
        or button.id == "down"
        or button.id == "up"
        or button.id == "full"
    )

    if button.id == "auto" then
        active = auto_climb_enabled
    elseif button.id == "cut" then
        active = last_power_percent == 0
    elseif button.id == "manual_page" then
        active = manual_controls_visible
    elseif button.id == "relay_toggle" then
        active = manual_relay_output_on
    elseif button.id == "drain_toggle" then
        active = drain_gate_open
    end

    local label = button.label
    if #label > button.width then
        label = string.sub(label, 1, button.width)
    end

    setColor(colors.white, locked and colors.red or (active and colors.green or colors.gray))
    term.setCursorPos(button.x, button.y)
    term.write(string.rep(" ", button.width))
    term.setCursorPos(button.x + math.floor((button.width - #label) / 2), button.y)
    term.write(label)
    resetColor()
end

local function drawUi()
    local width, height = term.getSize()
    local display_percent = math.floor(last_power_percent * 100)
    local display_output = last_power_output
    local ui_lines = getUiLineCount()
    local ui_top = height - ui_lines + 1
    local incursion_seconds = 0

    if incursion_alarm.active then
        incursion_seconds = getIncursionSecondsRemaining()
    end

    if power_control_mode == "flux_gate_peripheral" then
        display_output = math.floor(last_power_output / 1000) * 1000
    end

    local snapshot = table.concat({
        tostring(width),
        tostring(height),
        tostring(display_percent),
        tostring(display_output),
        tostring(auto_climb_enabled),
        tostring(manual_power),
        tostring(power_trim),
        tostring(drain_gate_open),
        tostring(manual_controls_visible),
        tostring(manual_relay_output_on),
        manual_status,
        power_control_mode,
        tostring(incursion_alarm.active),
        tostring(incursion_seconds),
        tostring(incursion_alarm.recipe_name),
        tostring(incursion_alarm.failsafe_fired),
        tostring(incursion_alarm.failsafe_error),
    }, "|")

    if not ui_dirty and ui_snapshot == snapshot and #buttons > 0 then
        return
    end

    ui_dirty = false
    ui_snapshot = snapshot
    buttons = {}

    setColor(colors.white, colors.black)
    local controls_top = ui_top

    if incursion_alarm.active then
        setColor(colors.white, colors.red)
        term.setCursorPos(1, controls_top)
        term.clearLine()
        if incursion_alarm.failsafe_fired then
            term.write("!!! STOP PULSE FIRED !!!")
        elseif incursion_alarm.failsafe_error then
            term.write("!!! STOP OUTPUT FAILED !!!")
        elseif incursion_seconds > 0 then
            term.write("!!! INCURSION LOCK: " .. tostring(incursion_seconds) .. "s !!!")
        else
            term.write("!!! REMOVE ITEM - LOCKED !!!")
        end
        resetColor()
        controls_top = controls_top + 1
    end

    term.setCursorPos(1, controls_top)
    term.clearLine()
    term.write("Power: " .. display_percent .. "%")

    if power_control_mode == "flux_gate_peripheral" then
        term.write("  Flow: " .. tostring(display_output) .. " FE/t")
    elseif power_control_mode == "flux_gate_relay" or power_control_mode == "flux_gate_redstone" then
        term.write("  Signal: " .. tostring(last_power_output))
    end

    if drain_flux_gate_enabled then
        term.write("  Drain: " .. (drain_gate_open and "OPEN" or "off"))
    end

    term.setCursorPos(1, controls_top + 1)
    term.clearLine()

    if manual_gui_enabled and manual_controls_visible then
        term.write("Relay: " .. tostring(redstone_relay_name or "none"))
        term.write(" " .. tostring(redstone_relay_side or "?") .. "=" .. (manual_relay_output_on and "ON" or "off"))
        if manual_status ~= "" then
            term.write("  " .. manual_status)
        end
    else
        term.write("Mode: " .. (auto_climb_enabled and "AUTO" or "MANUAL"))

        if auto_climb_enabled then
            term.write("  Trim: " .. tostring(math.floor(power_trim * 100)) .. "%")
        end
    end

    if manual_gui_enabled and manual_controls_visible then
        term.setCursorPos(1, controls_top + 2)
        term.clearLine()

        local x = 1
        addButton("pulse", "PULSE", x, controls_top + 2, 7, function()
            if blockUnsafeControl() then
                return
            end
            local ok, detail = triggerCollision()
            manual_status = "Pulse: " .. tostring(detail)
            if not ok then
                setPower(0)
            end
            ui_dirty = true
        end)
        x = x + 8

        addButton("relay_toggle", manual_relay_output_on and "RLY OFF" or "RLY ON", x, controls_top + 2, 8, function()
            if not manual_relay_output_on and blockUnsafeControl() then
                return
            end
            setInjectorRelayOutput(not manual_relay_output_on)
        end)
        x = x + 9

        addButton("drain_toggle", drain_gate_open and "DRN OFF" or "DRN ON", x, controls_top + 2, 8, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(not drain_gate_open)
            manual_status = "Drain " .. (drain_gate_open and "open" or "off")
            ui_dirty = true
        end)
        x = x + 9

        addButton("p0", "P0", x, controls_top + 2, 4, function()
            auto_climb_enabled = false
            manual_power = 0
            setPower(0)
            manual_status = "Power 0%"
            ui_dirty = true
        end)
        x = x + 5

        addButton("p50", "P50", x, controls_top + 2, 5, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            auto_climb_enabled = false
            manual_power = 0.5
            setPower(0.5)
            manual_status = "Power 50%"
            ui_dirty = true
        end)
        x = x + 6

        addButton("p100", "P100", x, controls_top + 2, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            auto_climb_enabled = false
            manual_power = 1
            setPower(1)
            manual_status = "Power 100%"
            ui_dirty = true
        end)

        term.setCursorPos(1, height)
        term.clearLine()

        x = 1
        addButton("auto", auto_climb_enabled and "AUTO" or "MAN", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            auto_climb_enabled = not auto_climb_enabled
            if not auto_climb_enabled then
                manual_power = last_power_percent
            end
            ui_dirty = true
        end)
        x = x + 7

        addButton("down", "-PWR", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            manual_power = clamp(manual_power - power_step, 0, 1)
            auto_climb_enabled = false
            setPower(manual_power)
            manual_status = "Power " .. tostring(math.floor(manual_power * 100)) .. "%"
            ui_dirty = true
        end)
        x = x + 7

        addButton("up", "+PWR", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            manual_power = clamp(manual_power + power_step, 0, 1)
            auto_climb_enabled = false
            setPower(manual_power)
            manual_status = "Power " .. tostring(math.floor(manual_power * 100)) .. "%"
            ui_dirty = true
        end)
        x = x + 7

        addButton("manual_page", "MAIN", x, height, 6, function()
            manual_controls_visible = false
            ui_dirty = true
        end)
    else
        term.setCursorPos(1, height)
        term.clearLine()

        local x = 1
        addButton("auto", auto_climb_enabled and "AUTO" or "MAN", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            auto_climb_enabled = not auto_climb_enabled
            if not auto_climb_enabled then
                manual_power = last_power_percent
            end
            ui_dirty = true
        end)
        x = x + 7

        addButton("down", "-PWR", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            if auto_climb_enabled then
                power_trim = clamp(power_trim - power_step, -0.5, 0.5)
            else
                manual_power = clamp(manual_power - power_step, 0, 1)
                setPower(manual_power)
            end
            ui_dirty = true
        end)
        x = x + 7

        addButton("up", "+PWR", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            if auto_climb_enabled then
                power_trim = clamp(power_trim + power_step, -0.5, 0.5)
            else
                manual_power = clamp(manual_power + power_step, 0, 1)
                setPower(manual_power)
            end
            ui_dirty = true
        end)
        x = x + 7

        addButton("cut", "CUT", x, height, 5, function()
            auto_climb_enabled = false
            manual_power = 0
            setPower(0)
            setDrainGate(true)
            ui_dirty = true
        end)
        x = x + 6

        addButton("full", "FULL", x, height, 6, function()
            if blockUnsafeControl() then
                return
            end
            setDrainGate(false)
            auto_climb_enabled = false
            manual_power = 1
            setPower(1)
            ui_dirty = true
        end)
        x = x + 7

        if manual_gui_enabled then
            addButton("manual_page", "MAN", x, height, 5, function()
                manual_controls_visible = true
                ui_dirty = true
            end)
        end
    end

    for _, button in ipairs(buttons) do
        drawButton(button)
    end

    resetColor()
end

local function handleClick(x, y)
    for _, button in ipairs(buttons) do
        if y == button.y and x >= button.x and x < button.x + button.width then
            button.action()
            drawUi()
            return true
        end
    end

    return false
end

local function waitWithUi(seconds)
    local _, height = term.getSize()
    local max_content_line = math.max(1, height - getUiLineCount())

    if line < last_content_line then
        for row = line + 1, math.min(last_content_line, max_content_line) do
            term.setCursorPos(1, row)
            term.clearLine()
        end
    end

    last_content_line = line
    drawUi()

    local timer = os.startTimer(seconds)

    while true do
        local event, a, b, c = os.pullEvent()

        if event == "timer" and a == timer then
            return event, a, b, c
        elseif event == "mouse_click" then
            handleClick(b, c)
            return event, a, b, c
        elseif event == "monitor_touch" then
            handleClick(b, c)
            return event, a, b, c
        elseif event == "term_resize" or event == "monitor_resize" then
            ui_dirty = true
            drawUi()
        elseif event == "redstone" then
            return event, a, b, c
        end
    end
end

--------------------------------------------------
-- Accelerator control
--------------------------------------------------

local configured_maximum_transfer_rate = maximum_transfer_rate
local active_maximum_transfer_rate = maximum_transfer_rate or fallback_maximum_transfer_rate
local calibrated = maximum_transfer_rate ~= nil or not enable_transfer_calibration

local function setRawDetectorLimit(limit)
    limit = math.max(0, math.floor(limit))

    for _, detector in ipairs(detectors) do
        if detector then
            pcall(detector.setTransferRateLimit, limit)
        end
    end
end

local function powerToSignal(percent)
    percent = math.max(0, math.min(1, percent))

    if percent <= 0 then
        return 0
    end

    local signal = flux_gate_min_signal + ((flux_gate_max_signal - flux_gate_min_signal) * percent)
    signal = math.floor(signal + 0.5)

    if signal < 1 then
        signal = 1
    elseif signal > 15 then
        signal = 15
    end

    return signal
end

local function powerToFlow(percent)
    percent = math.max(0, math.min(1, percent))

    if percent <= 0 then
        return 0
    end

    return math.floor(flux_gate_min_flow + ((flux_gate_max_flow - flux_gate_min_flow) * percent))
end

local function callIfPresent(target, method_name, ...)
    if target and target[method_name] then
        local ok, result = pcall(target[method_name], ...)
        return ok, result
    end

    return false, nil
end

local function setGateFlow(gate, flow)
    flow = math.max(0, math.floor(flow))

    if not gate then
        return false
    end

    local ok = false

    if gate.setSignalLowFlow and gate.setSignalHighFlow then
        ok = callIfPresent(gate, "setSignalLowFlow", flow)
        callIfPresent(gate, "setSignalHighFlow", flow)
        return ok
    end

    if gate.setFlowOverride then
        if gate.setOverrideEnabled then
            callIfPresent(gate, "setOverrideEnabled", true)
        end

        if gate.setOverrideMode then
            callIfPresent(gate, "setOverrideMode", true)
        end

        ok = callIfPresent(gate, "setFlowOverride", flow)
        return ok
    end

    if gate.setTransferRate then
        ok = callIfPresent(gate, "setTransferRate", flow)
        return ok
    end

    print("Flux gate found, but no supported setter method was detected.")
    print("Run: flux_gate_methods")
    error()
end

local function setFluxGateFlow(flow)
    return setGateFlow(flux_gate, flow)
end

function setDrainGate(enabled)
    if power_control_mode ~= "flux_gate_peripheral" or not drain_flux_gate_enabled then
        drain_gate_open = false
        return
    end

    local physical_open = enabled
    if drain_flux_gate_inverted then
        physical_open = not physical_open
    end

    setGateFlow(drain_flux_gate, physical_open and drain_flux_gate_flow or 0)
    drain_gate_open = enabled

    ui_dirty = true
end

local function setRelayAnalogOutput(relay, side, signal)
    if relay.setAnalogOutput then
        relay.setAnalogOutput(side, signal)
        return true
    end

    if signal == 0 and relay.setOutput then
        relay.setOutput(side, false)
        return true
    end

    if signal == 15 and relay.setOutput then
        relay.setOutput(side, true)
        return true
    end

    print("Relay does not expose setAnalogOutput.")
    print("Run: peripheral.getMethods(\"" .. tostring(flux_gate_relay_name or redstone_relay_name) .. "\")")
    error()
end

local function setFluxGateSignal(signal)
    signal = math.max(0, math.min(15, math.floor(signal)))

    if power_control_mode == "flux_gate_relay" then
        setRelayAnalogOutput(flux_gate_relay, flux_gate_relay_side, signal)
    elseif power_control_mode == "flux_gate_redstone" then
        rs.setAnalogOutput(flux_gate_direct_side, signal)
    end
end

local function setDetectorPower(percent)
    if percent == 1 and not calibrated and not configured_maximum_transfer_rate then
        setRawDetectorLimit(unlimited_transfer_rate_limit)
        return
    end

    local limit = active_maximum_transfer_rate * percent

    if percent > 0 then
        limit = math.max(limit, minimum_transfer_rate)
    end

    setRawDetectorLimit(limit)
end

function setPower(percent)
    local old_percent_bucket = math.floor(last_power_percent * 100)
    local old_output_bucket = last_power_output

    if power_control_mode == "flux_gate_peripheral" then
        old_output_bucket = math.floor(last_power_output / 1000) * 1000
    end

    percent = math.max(0, math.min(1, percent))
    if incursion_alarm.active then
        percent = 0
    end
    last_power_percent = percent

    if power_control_mode == "flux_gate_peripheral" then
        last_power_output = powerToFlow(percent)
        setFluxGateFlow(last_power_output)
    elseif power_control_mode == "flux_gate_relay" or power_control_mode == "flux_gate_redstone" then
        last_power_output = powerToSignal(percent)
        setFluxGateSignal(last_power_output)
    else
        last_power_output = math.floor(active_maximum_transfer_rate * percent)
        setDetectorPower(percent)
    end

    local new_percent_bucket = math.floor(last_power_percent * 100)
    local new_output_bucket = last_power_output

    if power_control_mode == "flux_gate_peripheral" then
        new_output_bucket = math.floor(last_power_output / 1000) * 1000
    end

    if old_percent_bucket ~= new_percent_bucket or old_output_bucket ~= new_output_bucket then
        ui_dirty = true
    end
end

local function resetPower()
    if auto_climb_enabled then
        setPower(1)
    else
        setPower(manual_power)
    end
end

getIncursionSecondsRemaining = function()
    if not incursion_alarm.active then
        return 0
    end

    return math.max(0, math.ceil(incursion_alarm.deadline - os.clock()))
end

local function playIncursionAlarm()
    if not speaker or not speaker.playSound then
        return
    end

    local tick = math.floor(os.clock())
    if tick == incursion_alarm.last_alarm_tick then
        return
    end

    local seconds = getIncursionSecondsRemaining()
    if seconds == 0 and tick % 2 ~= 0 then
        return
    end

    incursion_alarm.last_alarm_tick = tick

    local sound = "minecraft:block.note_block.bell"
    local pitch = seconds <= 3 and 1.8 or 1.1

    if seconds == 0 then
        sound = "minecraft:block.note_block.bass"
        pitch = 0.5
    end

    pcall(speaker.playSound, sound, incursion_alarm_volume, pitch)
end

local function disableInjectorOutput()
    if resolved_injection_mode == "relay" then
        setInjectorRelayOutput(false)
    elseif resolved_injection_mode == "redstone" and direct_redstone_output_side then
        pcall(rs.setOutput, direct_redstone_output_side, false)
    end
end

local function pulseIncursionFailsafe()
    if not incursion_failsafe_enabled or not incursion_failsafe_relay then
        return false, "STOP relay is not configured"
    end

    if incursion_alarm.failsafe_fired then
        return true, "STOP already fired"
    end

    if not setRelayOutput(incursion_failsafe_relay, incursion_failsafe_relay_side, true) then
        return false, "STOP relay output failed"
    end

    sleep(incursion_failsafe_pulse_seconds)

    if not setRelayOutput(incursion_failsafe_relay, incursion_failsafe_relay_side, false) then
        return false, "STOP relay reset failed"
    end

    incursion_alarm.failsafe_fired = true
    incursion_alarm.failsafe_error = nil
    manual_status = "STOP pulse fired"
    ui_dirty = true
    return true, "STOP pulse fired"
end

local function checkIncursionFailsafe(recipe, particle)
    if not incursion_failsafe_enabled or incursion_alarm.failsafe_fired then
        return
    end

    if not particle or type(particle.speed) ~= "number" then
        return
    end

    local threshold = math.max(0, recipe.desired_speed - incursion_failsafe_speed_margin)
    if particle.speed < threshold then
        return
    end

    local ok, detail = pulseIncursionFailsafe()
    if not ok then
        incursion_alarm.failsafe_error = detail
        manual_status = "STOP failure: " .. tostring(detail)
        ui_dirty = true
    end
end

local function startIncursionAlarm(recipe)
    if not incursion_alarm.active then
        incursion_alarm.active = true
        incursion_alarm.recipe_name = recipe.result or "dangerous recipe"
        incursion_alarm.deadline = os.clock() + incursion_countdown_seconds
        incursion_alarm.last_alarm_tick = -1
        incursion_alarm.failsafe_fired = false
        incursion_alarm.failsafe_error = nil

        auto_climb_enabled = false
        manual_power = 0
        power_trim = 0
        setPower(0)
        disableInjectorOutput()

        if drain_flux_gate_enabled then
            setDrainGate(true)
            incursion_alarm.drain_engaged = drain_gate_open
        end

        manual_status = "INCURSION LOCK: power cut"
        ui_dirty = true
    end

    playIncursionAlarm()
end

local function clearIncursionAlarm()
    if not incursion_alarm.active then
        return
    end

    local close_drain = incursion_alarm.drain_engaged

    incursion_alarm.active = false
    incursion_alarm.recipe_name = nil
    incursion_alarm.deadline = 0
    incursion_alarm.last_alarm_tick = -1
    incursion_alarm.drain_engaged = false
    incursion_alarm.failsafe_fired = false
    incursion_alarm.failsafe_error = nil

    if close_drain then
        setDrainGate(false)
    end

    manual_status = "Incursion cleared: power remains cut"
    ui_dirty = true
end

local function getDetectorTransferRate()
    local peak = 0

    for _, detector in ipairs(detectors) do
        if detector then
            local ok, rate = pcall(detector.getTransferRate)
            if ok and type(rate) == "number" and rate > 0 then
                peak = math.max(peak, rate)
            end
        end
    end

    return peak
end

local function calibrateTransferRate(desired_speed)
    if power_control_mode ~= "energy_detector" then
        return
    end

    if not enable_transfer_calibration or calibrated or configured_maximum_transfer_rate then
        return
    end

    local particle = block_reader.getBlockData().particle
    if not particle or not particle.speed or particle.speed / desired_speed > calibration_max_progress then
        calibrated = true
        return
    end

    setRawDetectorLimit(unlimited_transfer_rate_limit)

    local samples = math.max(1, math.floor(calibration_seconds / 0.05))
    local measured = 0

    for _ = 1, samples do
        particle = block_reader.getBlockData().particle
        if not particle or not particle.speed or particle.speed / desired_speed > calibration_max_progress then
            break
        end

        measured = math.max(measured, getDetectorTransferRate())
        sleep(0.05)
    end

    if measured > 0 then
        active_maximum_transfer_rate = math.max(
            math.ceil(minimum_transfer_rate / minimum_power),
            math.floor(measured * calibration_headroom)
        )
    end

    calibrated = true
end

local function throttleFor(speed, desired_speed)
    local progress = speed / desired_speed
    local throttle = 1 - (progress ^ taper_exponent)

    if throttle < minimum_power then
        throttle = minimum_power
    end

    if throttle > 1 then
        throttle = 1
    end

    return throttle, progress
end

--------------------------------------------------
-- Recipe and item handling
--------------------------------------------------

local function getParticle()
    local ok, data = pcall(block_reader.getBlockData)
    if ok and data then
        return data.particle
    end
    return nil
end

local function getParticleItemId(particle)
    if particle and particle.item then
        return particle.item.id or particle.item.name
    end
    return nil
end

local function getSourceItem()
    return source_inventory.getItemDetail(source_slot)
end

local function findRecipe(particle_item, source_item)
    if not particle_item or not source_item then
        return nil
    end

    local source_item_name = source_item.name

    for _, recipe in ipairs(recipes) do
        local first = recipe[1]
        local second = recipe[2]

        if (particle_item == first and source_item_name == second)
            or (particle_item == second and source_item_name == first) then
            return {
                ingredient_a = first,
                ingredient_b = second,
                desired_speed = recipe[3],
                result = recipe[4],
                danger = recipe[5] or false,
            }
        end
    end

    return nil
end

findPresentIncursionRecipe = function()
    local particle = getParticle()
    local source_item = getSourceItem()
    local recipe = findRecipe(getParticleItemId(particle), source_item)

    if recipe and recipe.danger then
        return recipe
    end

    return nil
end

function triggerCollision()
    if incursion_alarm.active then
        return false, "incursion safety lock"
    end

    local incursion_recipe = findPresentIncursionRecipe()
    if incursion_recipe then
        startIncursionAlarm(incursion_recipe)
        return false, "incursion safety lock"
    end

    if resolved_injection_mode == "inventory" then
        local moved = source_inventory.pushItems(
            injection_inventory_target,
            source_slot,
            1,
            injection_target_slot
        )

        return moved and moved > 0, "moved " .. tostring(moved or 0) .. " item"
    end

    if resolved_injection_mode == "relay" then
        local relay_was_on = manual_relay_output_on
        if not setInjectorRelayOutput(true) then
            return false, "relay output failed"
        end

        sleep(injection_pulse_seconds)

        if not setInjectorRelayOutput(relay_was_on) then
            return false, "relay reset failed"
        end

        return true, "relay pulse"
    end

    if resolved_injection_mode == "redstone" then
        rs.setOutput(direct_redstone_output_side, true)
        sleep(injection_pulse_seconds)
        rs.setOutput(direct_redstone_output_side, false)
        return true, "redstone pulse"
    end

    return false, "no injector"
end

local function waitForCollision(desired_speed)
    while true do
        local particle = getParticle()

        if not particle or not particle.speed or particle.speed < desired_speed then
            return true
        end

        if particle.speed > desired_speed * emergency_overspeed then
            setPower(0)
        end

        term.setCursorPos(1, line)
        term.clearLine()
        term.write("Waiting for collision")
        waitWithUi(control_interval)
    end
end

--------------------------------------------------
-- Main
--------------------------------------------------

setDrainGate(false)

term.clear()
clearScreen()
writeLine("Oritech Accelerator Controller")
writeLine("Block reader: " .. block_reader_name)
writeLine("Source inventory: " .. source_name)
writeLine("Power mode: " .. power_control_mode)
if power_control_mode == "flux_gate_peripheral" then
    writeLine("Flux gate: " .. tostring(flux_gate_name_resolved))
    if drain_flux_gate_enabled then
        writeLine("Drain gate: " .. tostring(drain_flux_gate_name_resolved))
    end
    writeLine("Flow range: " .. flux_gate_min_flow .. "-" .. flux_gate_max_flow .. " FE/t")
elseif power_control_mode == "flux_gate_relay" then
    writeLine("Flux gate relay side: " .. flux_gate_relay_side)
elseif power_control_mode == "flux_gate_redstone" then
    writeLine("Flux gate computer side: " .. flux_gate_direct_side)
else
    writeLine("Energy detectors: " .. #detector_names)
end
writeLine("Injection: " .. resolved_injection_mode)
if injection_inventory_target then
    writeLine("Target inventory: " .. injection_inventory_target)
elseif resolved_injection_mode == "relay" then
    writeLine("Relay: " .. tostring(redstone_relay_name) .. " / " .. tostring(redstone_relay_side))
end
if incursion_failsafe_enabled then
    writeLine("STOP relay: " .. tostring(incursion_failsafe_relay_name_resolved) .. " / " .. tostring(incursion_failsafe_relay_side))
end
waitWithUi(1.5)

resetPower()

while true do
    clearScreen()

    while redstone_input_side and not rs.getInput(redstone_input_side) do
        writeLine("Waiting for redstone signal")
        resetPower()
        waitWithUi(0.5)
    end

    local particle = getParticle()
    local particle_item = getParticleItemId(particle)
    local source_item = getSourceItem()
    local recipe = findRecipe(particle_item, source_item)

    if recipe and recipe.danger then
        startIncursionAlarm(recipe)
    elseif incursion_alarm.active then
        clearIncursionAlarm()
    end

    if particle_item then
        writeLine("Accelerating:")
        writeLine(particle_item, 1)
    end

    if source_item then
        writeLine("Inventory slot " .. source_slot .. ":")
        writeLine(source_item.name, 1)
    end

    if not particle_item and not source_item then
        writeLine("Waiting for items")
        resetPower()
        waitWithUi(idle_interval)
    elseif not recipe then
        writeLine("No matching recipe")
        resetPower()
        waitWithUi(control_interval)
    elseif recipe.danger then
        checkIncursionFailsafe(recipe, particle)
        local seconds = getIncursionSecondsRemaining()
        writeLine("!!! INCURSION RISK: " .. tostring(recipe.result) .. " !!!")
        if seconds > 0 then
            writeLine("Power cut. Remove an item: " .. tostring(seconds) .. "s")
        else
            writeLine("Remove either item before re-arming")
        end
        waitWithUi(control_interval)
    else
        writeLine("Recipe found")
        if recipe.result then
            writeLine("Crafting: " .. recipe.result)
        end


        calibrateTransferRate(recipe.desired_speed)

        local speed_line = line + 1
        local triggered = false

        while true do
            particle = getParticle()
            source_item = getSourceItem()

            if not particle or not particle.speed then
                resetPower()
                break
            end

            if not source_item then
                setPower(0)
                term.setCursorPos(1, speed_line)
                term.clearLine()
                term.write("Source item missing, power cut")
                waitWithUi(0.5)
                break
            end

            local speed = particle.speed

            if speed >= recipe.desired_speed then
                setPower(collision_trigger_power)
                term.setCursorPos(1, speed_line)
                term.clearLine()
                term.write("Target speed reached, injecting")

                local ok, detail = triggerCollision()
                status("Injection: " .. detail)

                if ok then
                    triggered = true
                    waitForCollision(recipe.desired_speed)
                else
                    setPower(0)
                    status("Injection failed, power cut")
                    waitWithUi(1)
                end

                break
            end

            local throttle, progress = throttleFor(speed, recipe.desired_speed)

            if progress > emergency_overspeed then
                setPower(0)
                throttle = 0
            else
                if auto_climb_enabled then
                    throttle = clamp(throttle + power_trim, 0, 1)
                else
                    throttle = manual_power
                end

                setPower(throttle)
            end

            term.setCursorPos(1, speed_line)
            term.clearLine()
            term.write(
                "Speed: "
                .. tostring(speed)
                .. "/"
                .. tostring(recipe.desired_speed)
                .. " Power: "
                .. tostring(math.floor(throttle * 100))
                .. "%"
            )

            waitWithUi(control_interval)
        end

        if triggered then
            waitWithUi(0.1)
        end

        resetPower()
    end
end
