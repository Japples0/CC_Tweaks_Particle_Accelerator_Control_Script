local test_values = {0, 1000, 100000, 1000000, 5000000, 0}
local delay = 1

local function hasMethod(name, wanted)
    local ok, methods = pcall(peripheral.getMethods, name)
    if not ok or not methods then
        return false
    end

    for _, method in ipairs(methods) do
        if method == wanted then
            return true
        end
    end

    return false
end

local function findFluxGate()
    for _, name in ipairs(peripheral.getNames()) do
        if hasMethod(name, "setSignalLowFlow")
            or hasMethod(name, "setSignalHighFlow")
            or hasMethod(name, "setFlowOverride")
            or hasMethod(name, "setOverrideEnabled")
            or hasMethod(name, "setOverrideMode") then
            return name
        end
    end

    return nil
end

local function callIfPresent(target, method_name, ...)
    if target and target[method_name] then
        local ok = pcall(target[method_name], ...)
        return ok
    end

    return false
end

local function setFlow(gate, flow)
    if gate.setSignalLowFlow and gate.setSignalHighFlow then
        callIfPresent(gate, "setSignalLowFlow", flow)
        callIfPresent(gate, "setSignalHighFlow", flow)
        return true
    end

    if gate.setFlowOverride then
        callIfPresent(gate, "setOverrideEnabled", true)
        callIfPresent(gate, "setOverrideMode", true)
        callIfPresent(gate, "setFlowOverride", flow)
        return true
    end

    if gate.setTransferRate then
        callIfPresent(gate, "setTransferRate", flow)
        return true
    end

    return false
end

local name = findFluxGate()

if not name then
    print("No flux gate-like peripheral found.")
    print("Attach a wired modem directly to the flux gate.")
    return
end

local gate = peripheral.wrap(name)
print("Testing flux gate: " .. name)

for _, flow in ipairs(test_values) do
    print("Flow " .. flow .. " FE/t")

    if not setFlow(gate, flow) then
        print("No supported setter method found.")
        print("Run: flux_gate_methods")
        return
    end

    sleep(delay)
end

print("Done")
