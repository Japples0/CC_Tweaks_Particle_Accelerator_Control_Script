-- Oritech Particle Accelerator first-run stress test.
--
-- This script never touches the injector or a source inventory. Load one
-- harmless particle manually, keep the secondary chamber empty, then run it
-- to measure how your accelerator responds at increasing power levels.

--------------------------------------------------
-- User configuration
--------------------------------------------------

-- "auto" prefers a directly modemmed flux gate, then energy detectors.
-- "flux_gate_peripheral" and "energy_detector" force one mode.
local power_control_mode = "auto"
local flux_gate_name = nil -- nil asks when multiple flux gates are found

local flux_gate_min_flow = 1000
local flux_gate_max_flow = 5000000
local maximum_transfer_rate = 5000000 -- used by energy_detector mode

-- The test ramps through these percentages without releasing any item.
local stage_power_levels = {0.25, 0.50, 0.75, 1.00}
local stage_seconds = 4
local sample_interval = 0.10

-- Power is cut immediately at this speed. Keep this below any speed you are
-- uncomfortable testing. The default stays below the 15,000-speed recipes.
local maximum_test_speed = 12000

local report_file = "accelerator_stress_report.txt"

--------------------------------------------------
-- Discovery and control helpers
--------------------------------------------------

local function hasType(name, peripheral_type)
    local ok, result = pcall(peripheral.hasType, name, peripheral_type)
    return ok and result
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
        or hasMethod(name, "setTransferRate")
end

local function waitForTimer(seconds)
    local timer = os.startTimer(seconds)

    while true do
        local event, value = os.pullEventRaw()

        if event == "timer" and value == timer then
            return true
        elseif event == "terminate" then
            return false
        end
    end
end

local function callIfPresent(target, method_name, ...)
    if target and target[method_name] then
        local ok, result = pcall(target[method_name], ...)
        return ok, result
    end

    return false, nil
end

local function setFluxGateFlow(gate, flow)
    flow = math.max(0, math.floor(flow))

    if gate.setSignalLowFlow and gate.setSignalHighFlow then
        local low_ok = callIfPresent(gate, "setSignalLowFlow", flow)
        local high_ok = callIfPresent(gate, "setSignalHighFlow", flow)
        return low_ok and high_ok, "signal flow"
    end

    if gate.setFlowOverride then
        if gate.setOverrideEnabled then
            callIfPresent(gate, "setOverrideEnabled", true)
        end

        if gate.setOverrideMode then
            callIfPresent(gate, "setOverrideMode", true)
        end

        local ok = callIfPresent(gate, "setFlowOverride", flow)
        return ok, "override flow"
    end

    if gate.setTransferRate then
        local ok = callIfPresent(gate, "setTransferRate", flow)
        return ok, "transfer rate"
    end

    return false, "unsupported flux gate methods"
end

local function chooseFluxGate(candidates)
    if flux_gate_name then
        for _, name in ipairs(candidates) do
            if name == flux_gate_name then
                return name
            end
        end

        return nil, "Configured flux gate is not visible: " .. flux_gate_name
    end

    if #candidates == 1 then
        return candidates[1]
    end

    if #candidates == 0 then
        return nil, "No directly modemmed flux gate found"
    end

    print("Multiple flux gates found:")
    for index, name in ipairs(candidates) do
        print(tostring(index) .. ": " .. name)
    end

    while true do
        write("Choose the accelerator input gate number: ")
        local choice = tonumber(read())

        if choice and candidates[choice] then
            return candidates[choice]
        end

        print("Enter one of the listed numbers.")
    end
end

local function getParticle(block_reader)
    local ok, data = pcall(block_reader.getBlockData)
    if ok and data then
        return data.particle
    end

    return nil
end

local function getSpeed(block_reader)
    local particle = getParticle(block_reader)
    if particle and type(particle.speed) == "number" then
        return particle.speed, particle
    end

    return nil, particle
end

--------------------------------------------------
-- Setup
--------------------------------------------------

term.clear()
term.setCursorPos(1, 1)
print("Oritech Accelerator First-Run Stress Test")
print("")

local block_reader_name = nil
local detector_names = {}
local flux_gate_names = {}
local speaker_name = nil

for _, name in ipairs(peripheral.getNames()) do
    if not block_reader_name and hasType(name, "block_reader") then
        block_reader_name = name
    end

    if hasType(name, "energy_detector") then
        table.insert(detector_names, name)
    end

    if looksLikeFluxGate(name) then
        table.insert(flux_gate_names, name)
    end

    if not speaker_name and hasType(name, "speaker") then
        speaker_name = name
    end
end

if not block_reader_name then
    print("Missing block reader. Attach a modem and try again.")
    return
end

local block_reader = peripheral.wrap(block_reader_name)
local speaker = speaker_name and peripheral.wrap(speaker_name)
local selected_mode = nil
local selected_gate_name = nil
local selected_gate = nil
local detectors = {}

if power_control_mode == "auto" or power_control_mode == "flux_gate_peripheral" then
    local selected_gate_error
    selected_gate_name, selected_gate_error = chooseFluxGate(flux_gate_names)
    if selected_gate_name then
        selected_gate = peripheral.wrap(selected_gate_name)
        selected_mode = "flux_gate_peripheral"
    elseif power_control_mode == "flux_gate_peripheral" then
        print("Cannot use flux gate mode: " .. tostring(selected_gate_error))
        return
    end
end

if not selected_mode and (power_control_mode == "auto" or power_control_mode == "energy_detector") then
    for _, name in ipairs(detector_names) do
        local detector = peripheral.wrap(name)
        if detector and detector.setTransferRateLimit then
            table.insert(detectors, detector)
        end
    end

    if #detectors > 0 then
        selected_mode = "energy_detector"
    elseif power_control_mode == "energy_detector" then
        print("No energy detector with setTransferRateLimit was found.")
        return
    end
end

if not selected_mode then
    print("No supported power controller found.")
    print("Attach a modem to a flux gate or an energy detector.")
    return
end

local function setPower(percent)
    percent = math.max(0, math.min(1, percent))

    if selected_mode == "flux_gate_peripheral" then
        local flow = 0
        if percent > 0 then
            flow = math.floor(flux_gate_min_flow + ((flux_gate_max_flow - flux_gate_min_flow) * percent))
        end

        return setFluxGateFlow(selected_gate, flow), flow
    end

    local limit = math.floor(maximum_transfer_rate * percent)
    local ok = true

    for _, detector in ipairs(detectors) do
        local success = pcall(detector.setTransferRateLimit, limit)
        ok = ok and success
    end

    return ok, limit
end

local report = {}

local function log(message)
    print(message)
    table.insert(report, message)
end

local function playCue(pitch)
    if speaker and speaker.playSound then
        pcall(speaker.playSound, "minecraft:block.note_block.pling", 1, pitch)
    end
end

local function writeReport()
    local handle = fs.open(report_file, "w")
    if not handle then
        print("Could not write " .. report_file)
        return
    end

    for _, entry in ipairs(report) do
        handle.writeLine(entry)
    end

    handle.close()
    print("Report saved as " .. report_file)
end

local function stopTest(message)
    setPower(0)
    if message then
        log(message)
    end
    writeReport()
end

--------------------------------------------------
-- Benchmark
--------------------------------------------------

log("Block reader: " .. block_reader_name)
if selected_mode == "flux_gate_peripheral" then
    log("Power controller: " .. selected_gate_name)
    log("Flow ceiling: " .. tostring(flux_gate_max_flow) .. " FE/t")
else
    log("Power controller: " .. tostring(#detectors) .. " energy detector(s)")
    log("Transfer ceiling: " .. tostring(maximum_transfer_rate) .. " FE/t")
end
log("Test speed ceiling: " .. tostring(maximum_test_speed))
log("")
log("Safety checklist:")
log("- Put one harmless particle in the primary accelerator.")
log("- Empty the secondary chamber and remove every injection item.")
log("- This script never pulses an injector or redstone relay.")
log("- Ctrl+T stops the test and cuts test power.")
log("")

write("Press Enter when the accelerator is ready: ")
read()

print("Waiting for a particle...")
local initial_speed = nil

while not initial_speed do
    initial_speed = getSpeed(block_reader)
    if not initial_speed then
        if not waitForTimer(0.25) then
            stopTest("Test cancelled before a particle was detected.")
            return
        end
    end
end

if initial_speed >= maximum_test_speed then
    stopTest("Particle already exceeds the test speed ceiling. Power cut.")
    return
end

log("Initial speed: " .. string.format("%.1f", initial_speed))
playCue(1.0)

for _, level in ipairs(stage_power_levels) do
    local power_ok, output = setPower(level)
    if not power_ok then
        stopTest("Unable to set test power. Power cut.")
        return
    end

    local start_speed = getSpeed(block_reader)
    if not start_speed then
        stopTest("Particle disappeared before the next stage. Power cut.")
        return
    end

    local peak_speed = start_speed
    local stage_start = os.clock()
    local reached_ceiling = false
    local cancelled = false

    log("")
    log("Stage " .. tostring(math.floor(level * 100)) .. "%: output " .. tostring(output))
    playCue(0.8 + level)

    while os.clock() - stage_start < stage_seconds do
        if not waitForTimer(sample_interval) then
            cancelled = true
            break
        end

        local speed = getSpeed(block_reader)
        if not speed then
            stopTest("Particle disappeared during the test. Power cut.")
            return
        end

        if speed > peak_speed then
            peak_speed = speed
        end

        if speed >= maximum_test_speed then
            reached_ceiling = true
            break
        end
    end

    local end_speed = getSpeed(block_reader) or peak_speed
    local elapsed = math.max(0.01, os.clock() - stage_start)
    local acceleration = (end_speed - start_speed) / elapsed

    log(
        "  start " .. string.format("%.1f", start_speed)
            .. "  peak " .. string.format("%.1f", peak_speed)
            .. "  end " .. string.format("%.1f", end_speed)
            .. "  rise " .. string.format("%.1f", acceleration) .. "/s"
    )

    if cancelled then
        stopTest("Test cancelled. Power cut.")
        return
    end

    if reached_ceiling then
        stopTest("Safety ceiling reached at " .. string.format("%.1f", peak_speed) .. ". Power cut.")
        return
    end
end

stopTest("Benchmark complete. Power cut; compare the stage peaks and rise rates.")
