local limit = 5000000
local found = 0

for _, name in ipairs(peripheral.getNames()) do
    if peripheral.hasType(name, "energy_detector") then
        local detector = peripheral.wrap(name)
        found = found + 1

        print("Opening " .. name .. " to " .. limit .. " FE/t")
        detector.setTransferRateLimit(limit)

        if detector.getTransferRateLimit then
            print("Limit now: " .. tostring(detector.getTransferRateLimit()))
        end

        if detector.getTransferRate then
            print("Current transfer: " .. tostring(detector.getTransferRate()))
        end
    end
end

if found == 0 then
    print("No energy detectors found")
else
    print("Opened " .. found .. " energy detector(s)")
end
