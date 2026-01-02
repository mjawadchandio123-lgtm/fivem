-- Minimal client-side hooks for car market
-- NUI + client integration for car market

local showroom = vector3(-1645.5405, -908.1283, 8.6153)
local showroomHeading = 306.5464
local testPoint = vector3(-1658.2375, -963.5947, 7.6920)
local testPointHeading = 240.4844
local isNuiOpen = false

-- Blip & NPC config
local showroomBlip = nil
local testBlip = nil
local showroomPed = nil
local testPed = nil
local pedModel = GetHashKey('s_m_m_autoshop_02')

local function loadModel(hash)
    if not HasModelLoaded(hash) then
        RequestModel(hash)
        local to = 0
        while not HasModelLoaded(hash) and to < 100 do
            Wait(50)
            to = to + 1
        end
    end
    return HasModelLoaded(hash)
end

Citizen.CreateThread(function()
    -- create blips
    showroomBlip = AddBlipForCoord(showroom.x, showroom.y, showroom.z)
    SetBlipSprite(showroomBlip, 225)
    SetBlipColour(showroomBlip, 3)
    SetBlipScale(showroomBlip, 0.9)
    SetBlipAsShortRange(showroomBlip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString('Car Market / Showroom')
    EndTextCommandSetBlipName(showroomBlip)

    testBlip = AddBlipForCoord(testPoint.x, testPoint.y, testPoint.z)
    SetBlipSprite(testBlip, 225)
    SetBlipColour(testBlip, 1)
    SetBlipScale(testBlip, 0.8)
    SetBlipAsShortRange(testBlip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString('Car Test Point')
    EndTextCommandSetBlipName(testBlip)

    -- spawn NPCs
    if loadModel(pedModel) then
        showroomPed = CreatePed(4, pedModel, showroom.x, showroom.y, showroom.z - 1.0, showroomHeading, false, true)
        SetEntityHeading(showroomPed, showroomHeading)
        FreezeEntityPosition(showroomPed, true)
        SetEntityInvincible(showroomPed, true)
        SetBlockingOfNonTemporaryEvents(showroomPed, true)

        testPed = CreatePed(4, pedModel, testPoint.x, testPoint.y, testPoint.z - 1.0, testPointHeading, false, true)
        SetEntityHeading(testPed, testPointHeading)
        FreezeEntityPosition(testPed, true)
        SetEntityInvincible(testPed, true)
        SetBlockingOfNonTemporaryEvents(testPed, true)
    end
end)

RegisterNetEvent('market:listingCreated')
AddEventHandler('market:listingCreated', function()
    SetNotificationTextEntry('STRING')
    AddTextComponentString('Listing created')
    DrawNotification(false, false)
    SendNUIMessage({type = 'refresh'})
end)

RegisterNetEvent('market:listingRemoved')
AddEventHandler('market:listingRemoved', function(listingId)
    SetNotificationTextEntry('STRING')
    AddTextComponentString('Listing removed: ' .. tostring(listingId))
    DrawNotification(false, false)
    SendNUIMessage({type = 'refresh'})
end)

RegisterNetEvent('market:purchaseComplete')
AddEventHandler('market:purchaseComplete', function(listingId)
    SetNotificationTextEntry('STRING')
    AddTextComponentString('Purchase complete: ' .. tostring(listingId))
    DrawNotification(false, false)
    SendNUIMessage({type = 'refresh'})
end)

-- Handle server sending listings
RegisterNetEvent('market:sendListings')
AddEventHandler('market:sendListings', function(listings)
    -- server may send config as 2nd arg
    local cfg = nil
    if select(2, ...) then cfg = select(2, ...) end
    SendNUIMessage({ type = 'setListings', listings = listings, config = cfg })
end)

-- Handle startTestDrive
RegisterNetEvent('market:startTestDrive')
AddEventHandler('market:startTestDrive', function(vehicleModel, duration, sessionId)
    Citizen.CreateThread(function()
        local model = vehicleModel
        local time = tonumber(duration) or 60
        local playerPed = PlayerPedId()

        if not IsModelInCdimage(model) then
            model = GetHashKey(model)
        end

        RequestModel(model)
        local wait = 0
        while not HasModelLoaded(model) and wait < 100 do
            Wait(50)
            wait = wait + 1
        end

        local spawn = testPoint
        local veh = CreateVehicle(model, spawn.x, spawn.y, spawn.z, testPointHeading, true, false)
        SetPedIntoVehicle(playerPed, veh, -1)
        SetEntityAsMissionEntity(veh, true, true)

        -- Start heartbeat thread to validate area server-side
        local ended = false
        Citizen.CreateThread(function()
            while not ended do
                local ppos = GetEntityCoords(PlayerPedId())
                TriggerServerEvent('market:testDriveHeartbeat', sessionId, { x = ppos.x, y = ppos.y, z = ppos.z })
                Wait(2000)
            end
        end)

        local start = GetGameTimer()
        while (GetGameTimer() - start) < (time * 1000) and not ended do
            local remaining = math.ceil((time*1000 - (GetGameTimer()-start))/1000)
            SetNotificationTextEntry('STRING')
            AddTextComponentString('Test drive time left: ' .. tostring(remaining) .. 's')
            DrawNotification(false, false)
            Wait(1000)
        end

        -- Cleanup: delete vehicle and teleport player back to showroom
        ended = true
        local coords = showroom
        if DoesEntityExist(veh) then
            DeleteEntity(veh)
        end
        SetEntityCoords(PlayerPedId(), coords.x, coords.y, coords.z)
        SetEntityHeading(PlayerPedId(), showroomHeading)
        local pos = GetEntityCoords(PlayerPedId())
        TriggerServerEvent('market:endTestDrive', sessionId, { x = pos.x, y = pos.y, z = pos.z }, false)
    end)
end)

-- Server forced end for test drive (out of bounds or expired)
RegisterNetEvent('market:forceEndTestDrive')
AddEventHandler('market:forceEndTestDrive', function(sessionId)
    local playerPed = PlayerPedId()
    local veh = GetVehiclePedIsIn(playerPed, false)
    if veh and veh ~= 0 then
        DeleteEntity(veh)
    end
    local coords = showroom
    SetEntityCoords(PlayerPedId(), coords.x, coords.y, coords.z)
    SetEntityHeading(PlayerPedId(), showroomHeading)
    local pos = GetEntityCoords(PlayerPedId())
    TriggerServerEvent('market:endTestDrive', sessionId, { x = pos.x, y = pos.y, z = pos.z }, true)
    SetNotificationTextEntry('STRING')
    AddTextComponentString('Test drive ended by server')
    DrawNotification(false, false)
end)

-- Commands / key to open NUI
RegisterCommand('carmarket', function()
    openMarketUI()
end)

function openMarketUI()
    isNuiOpen = true
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'open' })
    -- request current listings
    TriggerServerEvent('market:requestListings')
end

function closeMarketUI()
    isNuiOpen = false
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'close' })
end

-- NUI callbacks
RegisterNUICallback('refresh', function(data, cb)
    TriggerServerEvent('market:requestListings')
    cb('ok')
end)

RegisterNUICallback('testDrive', function(data, cb)
    local pos = GetEntityCoords(PlayerPedId())
    TriggerServerEvent('market:requestTestDrive', data.listingId, { x = pos.x, y = pos.y, z = pos.z })
    cb('ok')
end)

RegisterNUICallback('buy', function(data, cb)
    TriggerServerEvent('market:buyListing', data.listingId)
    cb('ok')
end)

RegisterNUICallback('createListing', function(data, cb)
    local pos = GetEntityCoords(PlayerPedId())
    TriggerServerEvent('market:createListing', data.vehicleId, tonumber(data.price), data.description, { x = pos.x, y = pos.y, z = pos.z })
    cb('ok')
end)

-- Listen to NUI post messages (these will be sent by the HTML fetch endpoints)
RegisterNUICallback('close', function(data, cb)
    closeMarketUI()
    cb('ok')
end)

-- expose a simple control to open UI when near showroom
Citizen.CreateThread(function()
    while true do
        Wait(700)
        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)

        local near = false
        -- check distance to showroom coords
        local dist = #(pos - showroom)
        if dist < 5.0 then
            near = true
        end

        -- check distance to showroom NPC
        if showroomPed and DoesEntityExist(showroomPed) then
            local pedPos = GetEntityCoords(showroomPed)
            if #(pos - pedPos) < 3.0 then
                near = true
            end
        end

        -- check distance to test NPC
        if testPed and DoesEntityExist(testPed) then
            local pedPos = GetEntityCoords(testPed)
            if #(pos - pedPos) < 3.0 then
                near = true
            end
        end

        if near then
            SetTextComponentFormat('STRING')
            AddTextComponentString('Press ~INPUT_CONTEXT~ to open the Car Market')
            DisplayHelpTextFromStringLabel(0, 0, 1, -1)
            if IsControlJustReleased(0, 38) then -- E
                openMarketUI()
            end
        end
    end
end)

-- NUI endpoint handlers (http-like POST from NUI)
RegisterNUICallback('__cfx_internal:sendMessage', function(data, cb)
    cb('ok')
end)

