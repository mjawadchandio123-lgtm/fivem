MySQL = MySQL or {}
-- Minimal server-side logic for car market/showroom.
-- ESX Legacy integration (using exports)
local ESX = exports['es_extended']:getSharedObject()
local TestDriveDuration = 20 -- seconds, configurable
local TestDriveFee = 500 -- fee charged for requesting a test drive
local TestDriveSellerSharePercent = 50 -- percentage of fee credited to seller (0-100)
local ListingFee = 500 -- fee charged to seller when creating a listing
local PurchaseFee = 500 -- fee charged to buyer when purchasing a vehicle
local ShowroomCoords = { x = -1645.5405, y = -908.1283, z = 8.6153 }
local ShowroomHeading = 306.5464
local TestDriveSpawn = { x = -1658.2375, y = -963.5947, z = 7.6920, heading = 240.4844 }
local ShowroomListingRadius = 25.0 -- meters: sellers must be within this distance to create listing
local TestDriveAllowedRadius = 1000.0 -- meters from showroom center allowed for test drives

-- Discord logger moved to logging/discord.lua
-- configure webhook in logging/discord.lua by setting `DISCORD_WEBHOOK_URL` variable

TriggerEvent('esx:getSharedObject', function(obj) ESX = obj end)

local function getIdentifierFromSource(source)
    local xPlayer = ESX and ESX.GetPlayerFromId(source) or nil
    if xPlayer then
        return xPlayer.identifier
    end
    return tostring(source)
end

local function isVehicleOwner(source, vehicleId)
    local identifier = getIdentifierFromSource(source)
    local rows = MySQL.Sync.fetchAll('SELECT id FROM vehicles WHERE id = @id AND owner = @owner', {['@id'] = vehicleId, ['@owner'] = identifier})
    return rows and #rows > 0
end

RegisterNetEvent('market:createListing')
AddEventHandler('market:createListing', function(vehicleId, price, description, position)
    local src = source
    if not vehicleId or not price then
        TriggerClientEvent('market:error', src, 'Invalid args')
        return
    end
    if not isVehicleOwner(src, vehicleId) then
        TriggerClientEvent('market:error', src, 'You are not the owner')
        return
    end

    -- Charge listing fee to seller via ESX
    if not ESX then
        TriggerClientEvent('market:error', src, 'Server not ready (ESX)')
        return
    end
    local xSeller = ESX.GetPlayerFromId(src)
    if not xSeller then
        TriggerClientEvent('market:error', src, 'Seller not found')
        return
    end
    local sellerMoney = xSeller.getMoney()
    if sellerMoney < ListingFee then
        TriggerClientEvent('market:error', src, 'You need $' .. tostring(ListingFee) .. ' to list a vehicle')
        return
    end
    xSeller.removeMoney(ListingFee)
    TriggerClientEvent('market:notify', src, 'Listing fee of $' .. tostring(ListingFee) .. ' charged')

    -- Optional position check: client may send player's coords as extra arg
    if position and type(position) == 'table' then
        local px, py, pz = position.x, position.y, position.z
        if px and py and pz then
            local dx = px - ShowroomCoords.x
            local dy = py - ShowroomCoords.y
            local dist = math.sqrt(dx*dx + dy*dy)
            if dist > ShowroomListingRadius then
                TriggerClientEvent('market:error', src, 'You must be at the showroom to create a listing')
                return
            end
        end
    end

    local sellerId = getIdentifierFromSource(src)
    MySQL.Async.execute('INSERT INTO vehicle_listings (vehicle_id, seller_id, price, listing_fee, description) VALUES (@vehicle_id, @seller_id, @price, @listing_fee, @desc)', {
        ['@vehicle_id'] = vehicleId,
        ['@seller_id'] = sellerId,
        ['@price'] = price,
        ['@listing_fee'] = ListingFee,
        ['@desc'] = description or ''
    }, function(rowsChanged)
        TriggerClientEvent('market:listingCreated', src)
        local desc = string.format('Seller: %s\nVehicleID: %s\nPrice: $%s', sellerId, tostring(vehicleId), tostring(price))
        if position and type(position) == 'table' and position.x then
            desc = desc .. string.format('\nCoords: %.4f, %.4f, %.4f', position.x, position.y, position.z)
        end
        sendDiscordLog('Listing Created', desc)
    end)
end)

RegisterNetEvent('market:removeListing')
AddEventHandler('market:removeListing', function(listingId)
    local src = source
    if not listingId then return end
    local listing = MySQL.Sync.fetchAll('SELECT * FROM vehicle_listings WHERE id = @id', {['@id'] = listingId})
    if not listing or #listing == 0 then
        TriggerClientEvent('market:error', src, 'Listing not found')
        return
    end
    listing = listing[1]
    if listing.seller_id ~= getIdentifierFromSource(src) then
        TriggerClientEvent('market:error', src, 'Not listing owner')
        return
    end

    MySQL.Async.execute('UPDATE vehicle_listings SET status = @status WHERE id = @id', {['@status'] = 'cancelled', ['@id'] = listingId}, function()
        TriggerClientEvent('market:listingRemoved', src, listingId)
        sendDiscordLog('Listing Removed', string.format('ListingID: %s\nSeller: %s', tostring(listingId), tostring(listing.seller_id)))
    end)
end)

RegisterNetEvent('market:requestTestDrive')
AddEventHandler('market:requestTestDrive', function(listingId, position)
    local src = source
    if not listingId then return end
    local rows = MySQL.Sync.fetchAll('SELECT * FROM vehicle_listings WHERE id = @id AND status = "listed"', {['@id'] = listingId})
    if not rows or #rows == 0 then
        TriggerClientEvent('market:error', src, 'Listing unavailable')
        return
    end
    local listing = rows[1]


    -- Expect the client to send their position for validation (via arg)
    if position and type(position) == 'table' then
        local px, py, pz = position.x, position.y, position.z
        if px and py and pz then
            local dx = px - ShowroomCoords.x
            local dy = py - ShowroomCoords.y
            local dist = math.sqrt(dx*dx + dy*dy)
            if dist > TestDriveAllowedRadius then
                TriggerClientEvent('market:error', src, 'You are too far from the showroom to request a test drive')
                return
            end
        end
    end
    -- Check ESX and buyer funds for test drive fee
    if not ESX then
        TriggerClientEvent('market:error', src, 'Server not ready (ESX)')
        return
    end
    local xBuyer = ESX.GetPlayerFromId(src)
    if not xBuyer then
        TriggerClientEvent('market:error', src, 'Buyer not found')
        return
    end
    local buyerMoney = xBuyer.getMoney()
    if buyerMoney < TestDriveFee then
        TriggerClientEvent('market:error', src, 'You need $' .. tostring(TestDriveFee) .. ' for a test drive')
        return
    end

    -- Deduct fee (not credited to seller by default)
    xBuyer.removeMoney(TestDriveFee)
    TriggerClientEvent('market:notify', src, 'Test drive fee of $' .. tostring(TestDriveFee) .. ' charged')

    -- Compute seller share and credit seller
    local sellerShare = math.floor((TestDriveFee * TestDriveSellerSharePercent) / 100)
    local listingRow = MySQL.Sync.fetchAll('SELECT seller_id FROM vehicle_listings WHERE id = @id', { ['@id'] = listingId })
    if listingRow and listingRow[1] then
        local sellerIdentifier = listingRow[1].seller_id
        local sellerX = ESX.GetPlayerFromIdentifier(sellerIdentifier)
        if sellerX then
            if sellerX.addAccountMoney then
                sellerX.addAccountMoney('bank', sellerShare)
            else
                sellerX.addMoney(sellerShare)
            end
        else
            MySQL.Async.execute('UPDATE users SET bank = bank + @amount WHERE identifier = @identifier', { ['@amount'] = sellerShare, ['@identifier'] = sellerIdentifier })
        end
    end

    -- create a test drive session with allowed_until and record fee and seller_share
    MySQL.Async.insert('INSERT INTO test_drive_sessions (listing_id, buyer_id, allowed_until, fee, seller_share) VALUES (@listing_id, @buyer_id, DATE_ADD(NOW(), INTERVAL @dur SECOND), @fee, @sshare)', {
        ['@listing_id'] = listingId,
        ['@buyer_id'] = getIdentifierFromSource(src),
        ['@dur'] = TestDriveDuration,
        ['@fee'] = TestDriveFee,
        ['@sshare'] = sellerShare
    }, function(insertId)
        TriggerClientEvent('market:startTestDrive', src, listing.vehicle_id, TestDriveDuration, insertId)
        local buyerIdent = getIdentifierFromSource(src)
        local sellerIdent = listingRow and listingRow[1] and listingRow[1].seller_id or 'unknown'
        local desc = string.format('ListingID: %s\nSessionID: %s\nBuyer: %s\nSeller: %s\nFee: $%s\nSellerShare: $%s', tostring(listingId), tostring(insertId), buyerIdent, sellerIdent, tostring(TestDriveFee), tostring(sellerShare))
        sendDiscordLog('Test Drive Started', desc)
    end)
end)

-- Client informs server a test drive ended (normal exit)
RegisterNetEvent('market:endTestDrive')
AddEventHandler('market:endTestDrive', function(sessionId, position, force)
    if not sessionId then return end
    local src = source
    force = force or false

    local sessions = MySQL.Sync.fetchAll('SELECT * FROM test_drive_sessions WHERE id = @id AND end_ts IS NULL', { ['@id'] = sessionId })
    if not sessions or #sessions == 0 then return end
    local session = sessions[1]

    if force then
        MySQL.Async.execute('UPDATE test_drive_sessions SET end_ts = NOW() WHERE id = @id', { ['@id'] = sessionId })
        return
    end

    -- Check eligible for refund: returned within allowed time and within showroom radius
    local valid = MySQL.Sync.fetchAll('SELECT (allowed_until >= NOW()) AS valid, fee, seller_share FROM test_drive_sessions WHERE id = @id AND end_ts IS NULL', { ['@id'] = sessionId })
    if not valid or #valid == 0 then
        MySQL.Async.execute('UPDATE test_drive_sessions SET end_ts = NOW() WHERE id = @id', { ['@id'] = sessionId })
        return
    end
    local isValid = tonumber(valid[1].valid) == 1
    local fee = tonumber(valid[1].fee) or 0
    local sellerShare = tonumber(valid[1].seller_share) or 0

    local eligible = false
    if isValid and position and type(position) == 'table' then
        local dx = position.x - ShowroomCoords.x
        local dy = position.y - ShowroomCoords.y
        local dist = math.sqrt(dx*dx + dy*dy)
        if dist <= ShowroomListingRadius then
            eligible = true
        end
    end

    if eligible and fee > 0 then
        -- refund buyer
        local buyerIdentifier = session.buyer_id
        local buyerX = ESX.GetPlayerFromIdentifier(buyerIdentifier)
        if buyerX then
            if buyerX.addAccountMoney then
                buyerX.addAccountMoney('bank', fee)
            else
                buyerX.addMoney(fee)
            end
            TriggerClientEvent('market:notify', buyerX.source, 'Test drive fee refunded: $' .. tostring(fee))
        else
            MySQL.Async.execute('UPDATE users SET bank = bank + @amount WHERE identifier = @identifier', { ['@amount'] = fee, ['@identifier'] = buyerIdentifier })
        end

        -- deduct seller share
        local listingRow = MySQL.Sync.fetchAll('SELECT seller_id FROM vehicle_listings WHERE id = @id', { ['@id'] = session.listing_id })
        if listingRow and listingRow[1] then
            local sellerIdentifier = listingRow[1].seller_id
            local sellerX = ESX.GetPlayerFromIdentifier(sellerIdentifier)
            if sellerX then
                if sellerX.removeAccountMoney then
                    sellerX.removeAccountMoney('bank', sellerShare)
                elseif sellerX.removeMoney then
                    sellerX.removeMoney(sellerShare)
                end
            else
                MySQL.Async.execute('UPDATE users SET bank = GREATEST(bank - @amount, 0) WHERE identifier = @identifier', { ['@amount'] = sellerShare, ['@identifier'] = sellerIdentifier })
            end
        end
        -- Log refund and deduction
        sendDiscordLog('Test Drive Returned (Refunded)', string.format('SessionID: %s\nBuyer: %s\nSeller: %s\nFee: $%s\nSellerShareDeducted: $%s', tostring(session.id), tostring(session.buyer_id), tostring(listingRow and listingRow[1] and listingRow[1].seller_id or 'unknown'), tostring(fee), tostring(sellerShare)))
    end

    MySQL.Async.execute('UPDATE test_drive_sessions SET end_ts = NOW() WHERE id = @id', { ['@id'] = sessionId })
end)

-- Heartbeat from client during an active test drive: server validates position against allowed radius
RegisterNetEvent('market:testDriveHeartbeat')
AddEventHandler('market:testDriveHeartbeat', function(sessionId, coords)
    if not sessionId or not coords then return end
    local src = source
    local rows = MySQL.Sync.fetchAll('SELECT * FROM test_drive_sessions WHERE id = @id AND end_ts IS NULL', { ['@id'] = sessionId })
    if not rows or #rows == 0 then return end
    local session = rows[1]
    local buyerIdentifier = getIdentifierFromSource(src)
    if session.buyer_id ~= buyerIdentifier then
        -- mismatch: ignore or potentially log
        return
    end

    local dx = coords.x - ShowroomCoords.x
    local dy = coords.y - ShowroomCoords.y
    local dist = math.sqrt(dx*dx + dy*dy)
    if dist > TestDriveAllowedRadius then
        -- Force end test drive for this player
        local xPlayer = ESX.GetPlayerFromIdentifier(session.buyer_id)
        if xPlayer then
            TriggerClientEvent('market:forceEndTestDrive', xPlayer.source, sessionId)
        end
        sendDiscordLog('Test Drive Forced End', string.format('SessionID: %s\nBuyer: %s\nReason: Out of bounds (%.2f m)', tostring(session.id), tostring(session.buyer_id), dist))
        MySQL.Async.execute('UPDATE test_drive_sessions SET end_ts = NOW() WHERE id = @id', { ['@id'] = sessionId })
    end
end)


-- Periodic server sweep: end expired test drives and notify players
Citizen.CreateThread(function()
    while true do
        Wait(5000)
        local expired = MySQL.Sync.fetchAll('SELECT * FROM test_drive_sessions WHERE allowed_until <= NOW() AND end_ts IS NULL', {})
        if expired and #expired > 0 then
            for _, s in ipairs(expired) do
                -- notify buyer if online
                local xBuyer = ESX.GetPlayerFromIdentifier(s.buyer_id)
                if xBuyer then
                    TriggerClientEvent('market:forceEndTestDrive', xBuyer.source, s.id)
                end
                sendDiscordLog('Test Drive Expired', string.format('SessionID: %s\nBuyer: %s\nListingID: %s', tostring(s.id), tostring(s.buyer_id), tostring(s.listing_id)))
                MySQL.Async.execute('UPDATE test_drive_sessions SET end_ts = NOW() WHERE id = @id', { ['@id'] = s.id })
            end
        end
    end
end)

RegisterNetEvent('market:buyListing')
AddEventHandler('market:buyListing', function(listingId)
    local src = source
    if not listingId then return end
    local rows = MySQL.Sync.fetchAll('SELECT * FROM vehicle_listings WHERE id = @id AND status = "listed"', {['@id'] = listingId})
    if not rows or #rows == 0 then
        TriggerClientEvent('market:error', src, 'Listing unavailable')
        return
    end
    local listing = rows[1]

    if not ESX then
        TriggerClientEvent('market:error', src, 'Server not ready (ESX)')
        return
    end

    local xBuyer = ESX.GetPlayerFromId(src)
    if not xBuyer then
        TriggerClientEvent('market:error', src, 'Buyer not found')
        return
    end

    local buyerMoney = xBuyer.getMoney()
    local totalCost = tonumber(listing.price) + PurchaseFee
    if buyerMoney < totalCost then
        TriggerClientEvent('market:error', src, 'Insufficient funds (including $'..tostring(PurchaseFee)..' purchase fee)')
        return
    end

    -- Re-check listing availability then perform purchase
    local check = MySQL.Sync.fetchAll('SELECT * FROM vehicle_listings WHERE id = @id AND status = "listed"', {['@id'] = listingId})
    if not check or #check == 0 then
        TriggerClientEvent('market:error', src, 'Listing no longer available')
        return
    end


    -- Deduct buyer money (price + purchase fee)
    xBuyer.removeMoney(totalCost)
    TriggerClientEvent('market:notify', src, 'Purchase fee of $' .. tostring(PurchaseFee) .. ' charged')

    -- Credit seller: try online first
    local sellerXPlayer = ESX.GetPlayerFromIdentifier(listing.seller_id)
    if sellerXPlayer then
        sellerXPlayer.addMoney(listing.price)
    else
        -- Fallback: credit seller via DB (may need to adapt to your ESX schema)
        MySQL.Async.execute('UPDATE users SET money = money + @amount WHERE identifier = @identifier', {['@amount'] = listing.price, ['@identifier'] = listing.seller_id})
    end

    -- Transfer ownership in vehicles table
    MySQL.Async.execute('UPDATE vehicles SET owner = @newOwner WHERE id = @vehicleId', {['@newOwner'] = getIdentifierFromSource(src), ['@vehicleId'] = listing.vehicle_id}, function()
        MySQL.Async.execute('UPDATE vehicle_listings SET status = @status WHERE id = @id', {['@status'] = 'sold', ['@id'] = listingId}, function()
            TriggerClientEvent('market:purchaseComplete', src, listingId)
            -- Log sale to Discord
            sendDiscordLog('Vehicle Sold', string.format('ListingID: %s\nVehicleID: %s\nPrice: $%s\nBuyer: %s\nSeller: %s', tostring(listingId), tostring(listing.vehicle_id), tostring(listing.price), tostring(getIdentifierFromSource(src)), tostring(listing.seller_id)))
            -- Optionally notify seller via identifier if online
            if sellerXPlayer then
                TriggerClientEvent('market:notify', sellerXPlayer.source, 'Your vehicle was sold for $' .. tostring(listing.price))
            end
        end)
    end)
end)

-- Exports: fetch active listings
exports('getActiveListings', function(cb)
    MySQL.Async.fetchAll('SELECT * FROM vehicle_listings WHERE status = "listed" ORDER BY created_at DESC', {}, function(result)
        cb(result)
    end)
end)

-- Provide listings to clients on request
RegisterNetEvent('market:requestListings')
AddEventHandler('market:requestListings', function()
    local src = source
    MySQL.Async.fetchAll('SELECT vl.id, vl.vehicle_id, vl.price, vl.description, vl.seller_id, v.model AS model_name FROM vehicle_listings vl LEFT JOIN vehicles v ON v.id = vl.vehicle_id WHERE vl.status = "listed" ORDER BY vl.created_at DESC', {}, function(result)
        TriggerClientEvent('market:sendListings', src, result, { testDriveFee = TestDriveFee, sellerSharePercent = TestDriveSellerSharePercent })
    end)
end)
