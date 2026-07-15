--[[
Previous startup script kept for reference. The active startup launcher is at
the bottom of this file.

--To add a recipe to the list, create a new line bellow the "local list = {"
--then open curly braces, type the ID of the 2 ingredients and desired speed
--each inside quotes (except the speed) and separated by comma.
--Finally close the curly braces and add a comma after that
--Optionally, add the name of the product after the speed to display the name
--in the terminal when crafting (simply leave it blank if not needed)
local list = {
    {"minecraft:redstone", "minecraft:rotten_flesh", 500, "Enderic Compound"}, --this one usually create enderic compound
    {"oritech:overcharged_crystal", "minecraft:netherite_ingot", 15000, "Nether Star"}, --"Nether Star" will be display in terminal during crafting
    {"minecraft:reinforced_deepslate", "oritech:duratium_dust", 8000, "Heavy Core"}
}
--There are no limit to the amount of recipes and the order of the 2 ingredient don't matter

--The program need to connect with 3 blocks:
--1) A block reader (from advanced peripherals) that's reading the first particle accelerator
--2) An inventory (like a chest or a drawer) that store one of the ingredient, the program only cares about the first inventory slot so make sure the item is in the right spot
--3) The second particle accelerator

--Note: The connection method of the inventory and the second accelerator needs to be the same 
--(if the inventory is connected via the computer side then the second accelerator should also be connected via the computer side, same goes for the wired modem), 
--or else it'll give you a weird error when moving item from the inventory into the accelerator

--(Optional) replace the nil value with the name of one of the computer sides to
--override the default behavior of the program and only checking for items when redstone
--signal are present on that side of the main computer (by default it'll check for items every ~1s)
local redstone_input_side = nil --Accepted value: nil, "bottom", "top", "left", "right", "front", "back"

--(Optional) replace the nil value with the name of one of the redstone relay sides (same as computer sides) to
--override the default behavior and send redstone pulse through the specified side of the redstone relay
--instead of transfering item when the speed reach the desired value
--This also mean that the program require a connection to a redstone relay instead of the second accelerator
local redstone_relay_side = nil --Accepted value: nil, "bottom", "top", "left", "right", "front", "back"


--The rest can be left unchanged
local block_reader_type = "block_reader"
local particle_accelerator_type = "oritech:accelerator_controller_block_entity"
local inventory_type = "inventory"
local redstone_relay_type = "redstone_relay"

local block_reader_name = nil
local particle_accelerator_name = nil
local inventory_name = nil
local redstone_relay_name = nil

local peripherals = peripheral.getNames()

for _, name in ipairs(peripherals) do
    if not block_reader_name and peripheral.hasType(name, block_reader_type) then
        block_reader_name = name
    elseif not redstone_relay_side and not particle_accelerator_name and peripheral.hasType(name, particle_accelerator_type) then
        particle_accelerator_name = name
    elseif not inventory_name and peripheral.hasType(name, inventory_type) and not peripheral.hasType(name, particle_accelerator_type) then
        inventory_name = name
    elseif redstone_relay_side and not redstone_relay_name and peripheral.hasType(name, redstone_relay_type) then
        redstone_relay_name = name
    end
end

if not block_reader_name or (not redstone_relay_side and not particle_accelerator_name) or not inventory_name or (redstone_relay_side and not redstone_relay_name) then
    print("Can't find peripheral type: ")
    if not block_reader_name then
        print(block_reader_type)
    end
    if not redstone_relay_side and not particle_accelerator_name then
        print(particle_accelerator_type)
    end
    if not inventory_name then
        print(inventory_type)
    end
    if redstone_relay_side and not redstone_relay_name then
        print(redstone_relay_type)
    end
    error()
else
    print("All peripherals found")
end

local block_reader = peripheral.wrap(block_reader_name)
local inventory = peripheral.wrap("bottom")
local redstone_relay = nil
if redstone_relay_side then
    redstone_relay = peripheral.wrap(redstone_relay_name)
end
local result = nil
local desired_speed = 0
local y = 0

local function write_line(str, x_offset, y_offset)
    y = y + 1
    term.setCursorPos(1 + x_offset, y)
    term.write(str)
    y = y + y_offset
end

while true do
    y = 0

    if redstone_input_side and not rs.getInput(redstone_input_side) then
        term.clear()
        write_line("Waitting for redstone signal", 0, 0)
        os.pullEvent("redstone")
        y = 0
    end

    local particle = block_reader.getBlockData().particle
    local inventory_item = inventory.getItemDetail(1)
    local item1 = nil
    local item2 = nil
    term.clear()
    if particle then
        item1 = particle.item.id
        write_line("Item being accelerated:", 0, 0)
        write_line(item1, 1, 1)
    end

    if inventory_item then
        item2 = inventory_item.name
        write_line("Item in inventory:", 0, 0)
        write_line(item2, 1, 1)
    end

    --Check for the present of item being accelerated and item inside the inventory
    if particle and inventory_item then
        for i = 1, #list, 1 do
            if item1 == list[i][1] then
                if item2 == list[i][2] then
                    desired_speed = list[i][3]
                    result = list[i][4]
                    goto continue
                end
            elseif item2 == list[i][1] then
                if item1 == list[i][2] then
                    desired_speed = list[i][3]
                    result = list[i][4]
                    goto continue
                end
            end
        end
    elseif not particle and not inventory_item then
        write_line("Waitting for items", 0, 0)
        --Check more frequently (every ~0.1s) when there are accelerated item in the particle accelerator
        --or when there are item inside the inventory or if the redstone option is enable
        --Else it will check for items evey ~1s
        if not redstone_input_side then
            os.sleep(0.9)
        end
        goto skip_iteration
    else
        goto skip_iteration
    end
    write_line("Can't find matching recipe", 0, 0)
    goto skip_iteration

    ::continue::
    write_line("Recipe found!", 0, 1)
    if result ~= nil then
        write_line("Crafting:", 0, 0)
        write_line(result, 1, 1)
    end

    y = y + 1
    while true do
        particle = block_reader.getBlockData().particle
        if particle then
            term.setCursorPos(1, y)
            term.clearLine()
            term.write("Speed: " .. particle.speed .. "/" .. desired_speed)
            if particle.speed >= desired_speed then
                if not redstone_relay then
                    inventory.pushItems(particle_accelerator_name, 1, 1)
                else
                    redstone_relay.setOutput(redstone_relay_side, true)
                    os.sleep(0.1)
                    redstone_relay.setOutput(redstone_relay_side, false)
                end
                os.sleep(0.1)
                --Detect the collision by checking for the present of the particle
                --or if the particle speed is lower than the desired_speed
                y = y + 1
                while true do
                    particle = block_reader.getBlockData().particle
                    if not particle or particle.speed < desired_speed then
                        break
                    end
                    term.setCursorPos(1, y)
                    term.write("Waitting for collision")
                end
                break
            end
        else
            break
        end
    end
    ::skip_iteration::
end
]]

shell.run("bg monitor left control")
