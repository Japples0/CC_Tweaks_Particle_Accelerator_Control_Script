local candidates = {}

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

for _, name in ipairs(peripheral.getNames()) do
    if hasMethod(name, "setSignalLowFlow")
        or hasMethod(name, "setSignalHighFlow")
        or hasMethod(name, "setFlowOverride")
        or hasMethod(name, "setOverrideEnabled")
        or hasMethod(name, "setOverrideMode") then
        table.insert(candidates, name)
    end
end

if #candidates == 0 then
    print("No flux gate-like peripheral found.")
    print("Attach a wired modem directly to the flux gate.")
    return
end

for i, name in ipairs(candidates) do
    print("Candidate " .. i .. ": " .. name)
    print("Type: " .. table.concat({peripheral.getType(name)}, ", "))
    print("Methods:")

    for _, method in ipairs(peripheral.getMethods(name)) do
        print("  " .. method)
    end

    print("")
end

print("If auto-detection chooses backwards, set these in control.lua:")
print("  flux_gate_name = \"candidate_name\"")
print("  drain_flux_gate_name = \"candidate_name\"")
