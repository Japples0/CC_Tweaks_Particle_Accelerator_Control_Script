local e = peripheral.wrap("energy_detector_0")

e.setTransferRateLimit(1000)
print("Limit:", e.getTransferRateLimit())
print("Current:", e.getTransferRate())