local inv = peripheral.wrap("bottom")

print(peripheral.getType("bottom"))

for i = 1, inv.size() do
    local item = inv.getItemDetail(i)
    if item then
        print(i, item.name, item.count)
    end
end