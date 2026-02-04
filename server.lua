local Config = {
    Webhook = {
        Users = "https://discord.com/api/webhooks/1392835998479683674/JZBw3avCe5CJRi3nDmWqdc-NMgnhZ9Fq0h9_wYOGRwDVCNNYo39pBJQVRUvUS8KPvGsh",
        Stashes = "https://discord.com/api/webhooks/1392836062744805388/QfmgAU_rGcVhKzJwdP8F3du7ZYd5yueic31NCPpqnh6kHr94-EBw71KdF2sRsOhuUd2Z",
        Glovebox = "https://discord.com/api/webhooks/1392836127462920192/vMzqi9-RH70hH4CpaaybOjPbJ7AnoKGHFyn1ahTSh2m9Rdi1QzGXID0uOUZVYt_0JdyY",
        Trunk = "https://discord.com/api/webhooks/1392836217305043046/G5bPZtfkewI9NN_FvQf5SmPIGKCwdNKtvyWKZccM2fhlld4ws68sXcLAsg1TfulYViBx"
    },
    CheckInterval = 30,
    MoneyThreshold = 200000,
    Colors = {
        Error = 15158332,
        Warning = 16776960,
        Success = 3066993
    },
    WebhookDelay = 1000,
    BatchSize = 100
}

local function formatMoney(amount)
    if not amount then return "0 $" end
    local formatted = tostring(math.floor(amount))
    local k
    while true do  
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", '%1 %2')
        if (k==0) then
            break
        end
    end
    return formatted .. " $"
end

local function getTimestamp()
    return os.date("%Y-%m-%d %H:%M:%S")
end

local function safePrint(msg)
    print(string.format("[MoneyCheck] %s | %s", getTimestamp(), msg))
end

local webhookQueue = {}
local isProcessingQueue = false

local function processWebhookQueue()
    if isProcessingQueue then return end
    isProcessingQueue = true
    
    CreateThread(function()
        while #webhookQueue > 0 do
            local item = table.remove(webhookQueue, 1)
            PerformHttpRequest(item.webhook, function(err, text, headers)
                if err == 429 then
                    safePrint("Rate limit dosažen, čekám 5 sekund...")
                    table.insert(webhookQueue, item)
                    Wait(5000)
                elseif err ~= 204 and err ~= 200 then
                    safePrint("Chyba při odesílání webhook zprávy: " .. tostring(err))
                end
            end, 'POST', json.encode({embeds = item.embed}), { ['Content-Type'] = 'application/json' })
            
            Wait(Config.WebhookDelay)
        end
        isProcessingQueue = false
    end)
end

local function queueWebhook(webhook, embed)
    table.insert(webhookQueue, {webhook = webhook, embed = embed})
    processWebhookQueue()
end

CreateThread(function()
    safePrint("System kontroly peněz spuštěn")
    while true do
        local success, error = pcall(function()
            checkTrunk(Config.MoneyThreshold)
            checkGlovebox(Config.MoneyThreshold)
            checkStahes(Config.MoneyThreshold)
            checkUsers(Config.MoneyThreshold)
        end)

        if not success then
            safePrint("Chyba při kontrole: " .. tostring(error))
        end

        Wait(Config.CheckInterval * 60000)
    end
end)

function checkUsers(amount)
    if amount == nil then amount = Config.MoneyThreshold end
    safePrint("Kontrola uživatelů...")
    
    local offset = 0
    local total = 0
    
    while true do
        local success, response = pcall(MySQL.query.await, 
            'SELECT * FROM `users` LIMIT ? OFFSET ?', 
            {Config.BatchSize, offset})
            
        if not success then
            safePrint("SQL Error při kontrole uživatelů: " .. tostring(response))
            return
        end
        
        if not response or #response == 0 then break end
        
        for i = 1, #response do
            local row = response[i]
            local success, data = pcall(json.decode, row.accounts or '{}')
            
            if success and data then
                local money = tonumber(data.money) or 0
                local bank = tonumber(data.bank) or 0
                local sum = money + bank

                if money >= amount or bank >= amount or sum >= amount then
                    total = total + 1
                    local discord_id = row.discord_id and string.gsub(row.discord_id, "discord:", "") or "N/A"

                    queueWebhook(Config.Webhook.Users, {
                        {
                            ["color"] = Config.Colors.Warning,
                            ["title"] = "🚨 Detekován nadměrný obnos peněz",
                            ["description"] = string.format("Uživatel **%s** má vysoký finanční obnos", row.name or "Neznámý"),
                            ["fields"] = {
                                {
                                    ["name"] = "💰 Hotovost",
                                    ["value"] = formatMoney(money),
                                    ["inline"] = true
                                },
                                {
                                    ["name"] = "🏦 Banka",
                                    ["value"] = formatMoney(bank),
                                    ["inline"] = true
                                },
                                {
                                    ["name"] = "💵 Celkem",
                                    ["value"] = formatMoney(sum),
                                    ["inline"] = true
                                },
                                {
                                    ["name"] = "🎮 Discord",
                                    ["value"] = discord_id ~= "N/A" and string.format("<@%s>", discord_id) or "Nepřipojen",
                                    ["inline"] = true
                                },
                                {
                                    ["name"] = "🔑 Identifier",
                                    ["value"] = "```" .. row.identifier .. "```",
                                    ["inline"] = false
                                }
                            },
                            ["footer"] = {
                                ["text"] = "Detekováno • " .. getTimestamp()
                            }
                        }
                    })
                end
            end
        end
        
        offset = offset + Config.BatchSize
    end
    
    safePrint(string.format("Kontrola uživatelů dokončena. Nalezeno %d podezřelých účtů.", total))
end

function checkStahes(amount)
    if amount == nil then amount = Config.MoneyThreshold end
    safePrint("Kontrola skladů...")
    
    local offset = 0
    local total = 0
    
    while true do
        local success, response = pcall(MySQL.query.await,
            'SELECT * FROM `ox_inventory` LIMIT ? OFFSET ?',
            {Config.BatchSize, offset})
            
        if not success then
            safePrint("SQL Error při kontrole skladů: " .. tostring(response))
            return
        end
        
        if not response or #response == 0 then break end
        
        for i = 1, #response do
            local row = response[i]
            local moneyCount = getItemByName(row.data)

            if moneyCount and moneyCount >= amount then
                total = total + 1
                local userData = getUserData(row.owner)
                local discord = userData.discord_id and string.gsub(userData.discord_id, "discord:", "") or "N/A"

                queueWebhook(Config.Webhook.Stashes, {
                    {
                        ["color"] = Config.Colors.Warning,
                        ["title"] = "🚨 Detekován nadměrný obnos peněz ve skladu",
                        ["description"] = string.format("Ve skladu hráče **%s** je vysoký finanční obnos", userData.name or "Neznámý"),
                        ["fields"] = {
                            {
                                ["name"] = "💰 Peníze",
                                ["value"] = formatMoney(moneyCount),
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🏦 Název skladu",
                                ["value"] = row.name or "Neznámý sklad",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🎮 Discord",
                                ["value"] = discord ~= "N/A" and string.format("<@%s>", discord) or "Nepřipojen",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🔑 Identifier",
                                ["value"] = "```" .. row.owner .. "```",
                                ["inline"] = false
                            }
                        },
                        ["footer"] = {
                            ["text"] = "Detekováno • " .. getTimestamp()
                        }
                    }
                })
            end
        end
        
        offset = offset + Config.BatchSize
    end
    
    safePrint(string.format("Kontrola skladů dokončena. Nalezeno %d podezřelých skladů.", total))
end

function checkGlovebox(amount)
    if amount == nil then amount = Config.MoneyThreshold end
    safePrint("Kontrola gloveboxů...")
    
    local offset = 0
    local total = 0
    
    while true do
        local success, response = pcall(MySQL.query.await,
            'SELECT * FROM `owned_vehicles` LIMIT ? OFFSET ?',
            {Config.BatchSize, offset})
            
        if not success then
            safePrint("SQL Error při kontrole gloveboxů: " .. tostring(response))
            return
        end
        
        if not response or #response == 0 then break end
        
        for i = 1, #response do
            local row = response[i]
            local moneyCount = getItemByName(row.glovebox)

            if moneyCount and moneyCount >= amount then
                total = total + 1
                local userData = getUserData(row.owner)
                local discord = userData.discord_id and string.gsub(userData.discord_id, "discord:", "") or "N/A"

                queueWebhook(Config.Webhook.Glovebox, {
                    {
                        ["color"] = Config.Colors.Warning,
                        ["title"] = "🚨 Detekován nadměrný obnos peněz v gloveboxu",
                        ["description"] = string.format("Vozidlo hráče **%s** má vysoký finanční obnos v gloveboxu", userData.name or "Neznámý"),
                        ["fields"] = {
                            {
                                ["name"] = "💰 Peníze",
                                ["value"] = formatMoney(moneyCount),
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🚗 SPZ",
                                ["value"] = row.plate or "Neznámá",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🚙 Typ vozidla",
                                ["value"] = row.type or "Neznámý",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🎮 Discord",
                                ["value"] = discord ~= "N/A" and string.format("<@%s>", discord) or "Nepřipojen",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🔑 Identifier",
                                ["value"] = "```" .. row.owner .. "```",
                                ["inline"] = false
                            }
                        },
                        ["footer"] = {
                            ["text"] = "Detekováno • " .. getTimestamp()
                        }
                    }
                })
            end
        end
        
        offset = offset + Config.BatchSize
    end
    
    safePrint(string.format("Kontrola gloveboxů dokončena. Nalezeno %d podezřelých vozidel.", total))
end

function checkTrunk(amount)
    if amount == nil then amount = Config.MoneyThreshold end
    safePrint("Kontrola kufrů...")
    
    local offset = 0
    local total = 0
    
    while true do
        local success, response = pcall(MySQL.query.await,
            'SELECT * FROM `owned_vehicles` LIMIT ? OFFSET ?',
            {Config.BatchSize, offset})
            
        if not success then
            safePrint("SQL Error při kontrole kufrů: " .. tostring(response))
            return
        end
        
        if not response or #response == 0 then break end
        
        for i = 1, #response do
            local row = response[i]
            local moneyCount = getItemByName(row.trunk)

            if moneyCount and moneyCount >= amount then
                total = total + 1
                local userData = getUserData(row.owner)
                local discord = userData.discord_id and string.gsub(userData.discord_id, "discord:", "") or "N/A"

                queueWebhook(Config.Webhook.Trunk, {
                    {
                        ["color"] = Config.Colors.Warning,
                        ["title"] = "🚨 Detekován nadměrný obnos peněz v kufru",
                        ["description"] = string.format("Vozidlo hráče **%s** má vysoký finanční obnos v kufru", userData.name or "Neznámý"),
                        ["fields"] = {
                            {
                                ["name"] = "💰 Peníze",
                                ["value"] = formatMoney(moneyCount),
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🚗 SPZ",
                                ["value"] = row.plate or "Neznámá",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🚙 Typ vozidla",
                                ["value"] = row.type or "Neznámý",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🎮 Discord",
                                ["value"] = discord ~= "N/A" and string.format("<@%s>", discord) or "Nepřipojen",
                                ["inline"] = true
                            },
                            {
                                ["name"] = "🔑 Identifier",
                                ["value"] = "```" .. row.owner .. "```",
                                ["inline"] = false
                            }
                        },
                        ["footer"] = {
                            ["text"] = "Detekováno • " .. getTimestamp()
                        }
                    }
                })
            end
        end
        
        offset = offset + Config.BatchSize
    end
    
    safePrint(string.format("Kontrola kufrů dokončena. Nalezeno %d podezřelých vozidel.", total))
end

function getItemByName(items)
    if not items then return nil end
    
    local success, itemTable = pcall(json.decode, items)
    if not success or not itemTable then return nil end
    
    local count = 0
    for i, item in pairs(itemTable) do
        if item.name == "money" and type(item.count) == "number" then
            count = count + item.count
        end
    end

    return count > 0 and count or nil
end

function getUserData(identifier)
    if not identifier then
        return {
            name = "Neznámý",
            discord_id = nil
        }
    end
    
    local success, response = pcall(MySQL.query.await,
        'SELECT name, identifier FROM `users` WHERE `identifier` = ? LIMIT 1',
        {identifier})
        
    if not success or not response or #response == 0 then
        return {
            name = "Neznámý",
            discord_id = nil
        }
    end

    return {
        name = response[1].name or "Neznámý",
        discord_id = response[1].discord_id
    }
end