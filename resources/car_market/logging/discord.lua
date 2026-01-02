-- Discord logger for Car Market resource
-- Set your webhook URL here (or override via environment/config)
DISCORD_WEBHOOK_URL = 'https://discord.com/api/webhooks/...'

local function performPayload(payload)
    if not DISCORD_WEBHOOK_URL or DISCORD_WEBHOOK_URL == '' then return end
    PerformHttpRequest(DISCORD_WEBHOOK_URL, function(err, text, headers) end, 'POST', json.encode(payload), { ['Content-Type'] = 'application/json' })
end

function sendDiscordLog(title, description, color)
    if not DISCORD_WEBHOOK_URL or DISCORD_WEBHOOK_URL == '' then return end
    local embed = {{ title = title, description = description or '', color = color or 3447003, footer = { text = os.date('%Y-%m-%d %H:%M:%S') } }}
    local payload = { username = 'CarMarketBot', embeds = embed }
    performPayload(payload)
end

-- Exported alias (optional)
exports('sendDiscordLog', function(title, description, color)
    sendDiscordLog(title, description, color)
end)
