local fs = require("fs")
local json = require("json")
local uv = require("uv")

---------------------------------------------------------------------------
-- 1. Wczytanie pliku .env (opcjonalne) – przed załadowaniem config.lua
---------------------------------------------------------------------------
local function loadDotEnv(path)
  local ok, data = pcall(fs.readFileSync, path)
  if not ok or not data then return end
  for line in data:gmatch("[^\r\n]+") do
    if not line:match("^%s*#") then
      local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
      if k and v then
        v = v:gsub('^"(.*)"$', "%1"):gsub("^'(.*)'$", "%1")
        if not os.getenv(k) then uv.os_setenv(k, v) end
      end
    end
  end
end
loadDotEnv(".env")

local config = require("./config")

local discordia = require("discordia")
local enums = discordia.enums

local token = os.getenv("DISCORD_TOKEN")
if not token or token == "" then
  print("[BŁĄD] Brak DISCORD_TOKEN. Ustaw go w pliku .env lub w zmiennych środowiskowych.")
  os.exit(1)
end

-- Intenty: guilds(1) + guildMembers(2) + guildMessages(512) + messageContent(32768)
-- UWAGA: "Server Members Intent" oraz "Message Content Intent" trzeba włączyć
-- w Discord Developer Portal -> Bot -> Privileged Gateway Intents.
local client = discordia.Client({
  gatewayIntents = 1 + 2 + 512 + 32768,
})

local startTime = os.time()
local prefix = config.prefix

---------------------------------------------------------------------------
-- 2. Narzędzia pomocnicze
---------------------------------------------------------------------------
local function embed(title, description, color)
  return {
    title = title,
    description = description,
    color = color or config.distro.color,
    footer = { text = config.distro.name },
    timestamp = discordia.Date():toISO("T", "Z"),
  }
end

local function reply(message, e)
  if type(e) == "string" then
    return message:reply(e)
  end
  return message:reply({ embed = e })
end

local function parseUserId(s)
  if not s then return nil end
  return s:match("^<@!?(%d+)>$") or s:match("^(%d+)$")
end

local function formatDuration(seconds)
  local d = math.floor(seconds / 86400)
  local h = math.floor(seconds % 86400 / 3600)
  local m = math.floor(seconds % 3600 / 60)
  local s = seconds % 60
  return string.format("%dd %dh %dm %ds", d, h, m, s)
end

local function logToChannel(guild, e)
  local id = config.channels.logs
  if not id or not guild then return end
  local ch = guild:getChannel(id)
  if ch then ch:send({ embed = e }) end
end

-- Czy autor może używać komend moderacyjnych?
local function isMod(member, perm)
  if not member then return false end
  if member:hasPermission(enums.permission.administrator) then return true end
  if member:hasPermission(perm) then return true end
  local role = config.roles.moderator
  if role and member:hasRole(role) then return true end
  return false
end

---------------------------------------------------------------------------
-- 3. Ostrzeżenia (warns.json)
---------------------------------------------------------------------------
local WARN_FILE = "warns.json"
local warns = {}

do
  local ok, data = pcall(fs.readFileSync, WARN_FILE)
  if ok and data then
    local ok2, decoded = pcall(json.decode, data)
    if ok2 and type(decoded) == "table" then warns = decoded end
  end
end

local function saveWarns()
  local ok, encoded = pcall(json.encode, warns)
  if ok then fs.writeFileSync(WARN_FILE, encoded) end
end

local function getWarns(guildId, userId)
  warns[guildId] = warns[guildId] or {}
  warns[guildId][userId] = warns[guildId][userId] or {}
  return warns[guildId][userId]
end

---------------------------------------------------------------------------
-- 4. Komendy
---------------------------------------------------------------------------
local commands = {}

commands.help = {
  desc = "Lista komend",
  run = function(message)
    local e = embed(config.distro.name .. " – pomoc",
      "Prefiks komend: `" .. prefix .. "`")
    e.fields = {
      { name = "Ogólne", inline = false, value = table.concat({
        "`help` – ta lista",
        "`info` – informacje o dystrybucji",
        "`links` – ważne linki",
        "`download` – pobieranie systemu",
        "`rules` – regulamin serwera",
        "`faq [temat]` – najczęstsze pytania",
        "`ping` – opóźnienie bota",
        "`uptime` – czas działania bota",
        "`serverinfo` – informacje o serwerze",
        "`userinfo [@osoba]` – informacje o użytkowniku",
      }, "\n") },
      { name = "Moderacja", inline = false, value = table.concat({
        "`kick @osoba [powód]`",
        "`ban @osoba [powód]`",
        "`warn @osoba [powód]`",
        "`warns @osoba` – lista ostrzeżeń",
        "`clearwarns @osoba`",
        "`clear <1-100>` – usuwa wiadomości",
      }, "\n") },
    }
    reply(message, e)
  end,
}

commands.info = {
  run = function(message)
    local d = config.distro
    local e = embed(d.name, d.tagline)
    e.fields = {
      { name = "Strona", value = d.website, inline = true },
      { name = "GitHub", value = d.github, inline = true },
      { name = "Dokumentacja", value = d.docs, inline = true },
    }
    reply(message, e)
  end,
}

commands.links = {
  run = function(message)
    local d = config.distro
    reply(message, embed("Linki " .. d.name, table.concat({
      "🌐 [Strona](" .. d.website .. ")",
      "💻 [GitHub](" .. d.github .. ")",
      "📚 [Dokumentacja](" .. d.docs .. ")",
      "⬇️ [Pobierz](" .. d.download .. ")",
    }, "\n")))
  end,
}

commands.download = {
  run = function(message)
    reply(message, embed("Pobierz " .. config.distro.name,
      "Najnowszy obraz systemu znajdziesz tutaj:\n" .. config.distro.download))
  end,
}

commands.rules = {
  run = function(message)
    local lines = {}
    for i, rule in ipairs(config.rules) do
      lines[#lines + 1] = string.format("**%d.** %s", i, rule)
    end
    reply(message, embed("Regulamin serwera " .. config.distro.name, table.concat(lines, "\n")))
  end,
}

commands.faq = {
  run = function(message, args)
    local key = args[1] and args[1]:lower()
    if key and config.faq[key] then
      local item = config.faq[key]
      return reply(message, embed(item.title, item.text))
    end
    local keys = {}
    for k in pairs(config.faq) do keys[#keys + 1] = "`" .. k .. "`" end
    table.sort(keys)
    reply(message, embed("FAQ", "Dostępne tematy: " .. table.concat(keys, ", ")
      .. "\nUżycie: `" .. prefix .. "faq <temat>`"))
  end,
}

commands.ping = {
  run = function(message)
    local ms = math.max(0, math.floor((discordia.Date():toSeconds() - message.createdAt) * 1000))
    reply(message, embed("🏓 Pong!", "Opóźnienie: **" .. ms .. " ms**"))
  end,
}

commands.uptime = {
  run = function(message)
    reply(message, embed("⏱️ Uptime", formatDuration(os.time() - startTime)))
  end,
}

commands.serverinfo = {
  run = function(message)
    local g = message.guild
    local e = embed(g.name)
    e.thumbnail = g.iconURL and { url = g.iconURL } or nil
    e.fields = {
      { name = "Członkowie", value = tostring(g.totalMemberCount or g.memberCount), inline = true },
      { name = "Kanały tekstowe", value = tostring(#g.textChannels), inline = true },
      { name = "Role", value = tostring(#g.roles), inline = true },
      { name = "Utworzony", value = discordia.Date.fromSnowflake(g.id):toISO("T", "Z"):sub(1, 10), inline = true },
    }
    reply(message, e)
  end,
}

commands.userinfo = {
  run = function(message, args)
    local id = parseUserId(args[1]) or message.author.id
    local member = message.guild:getMember(id)
    if not member then return reply(message, "Nie znaleziono użytkownika.") end
    local e = embed(member.tag)
    e.thumbnail = { url = member.user:getAvatarURL() }
    e.fields = {
      { name = "ID", value = member.id, inline = true },
      { name = "Konto od", value = discordia.Date.fromSnowflake(member.id):toISO("T", "Z"):sub(1, 10), inline = true },
      { name = "Na serwerze od", value = (member.joinedAt or "?"):sub(1, 10), inline = true },
      { name = "Ostrzeżenia", value = tostring(#getWarns(message.guild.id, member.id)), inline = true },
    }
    reply(message, e)
  end,
}

-- Wspólna część komend moderacyjnych: sprawdza uprawnienia i cel.
local function modTarget(message, args, perm)
  if not isMod(message.member, perm) then
    reply(message, "⛔ Nie masz uprawnień do tej komendy.")
    return nil
  end
  local id = parseUserId(args[1])
  if not id then
    reply(message, "Podaj użytkownika: `@osoba` lub jego ID.")
    return nil
  end
  local target = message.guild:getMember(id)
  if not target then
    reply(message, "Nie znaleziono takiego członka serwera.")
    return nil
  end
  if target.id == message.author.id then
    reply(message, "Nie możesz tego zrobić na sobie.")
    return nil
  end
  if target.id == client.user.id then
    reply(message, "Nie.")
    return nil
  end
  if target.id == message.guild.ownerId then
    reply(message, "Nie możesz ruszyć właściciela serwera.")
    return nil
  end
  local reason = #args > 1 and table.concat(args, " ", 2) or "Brak powodu"
  return target, reason
end

commands.kick = {
  run = function(message, args)
    local target, reason = modTarget(message, args, enums.permission.kickMembers)
    if not target then return end
    local ok, err = target:kick(reason)
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = embed("👢 Kick", target.tag .. " został wyrzucony.", 0xE67E22)
    e.fields = {
      { name = "Powód", value = reason },
      { name = "Moderator", value = message.author.tag },
    }
    reply(message, e)
    logToChannel(message.guild, e)
  end,
}

commands.ban = {
  run = function(message, args)
    local target, reason = modTarget(message, args, enums.permission.banMembers)
    if not target then return end
    local ok, err = target:ban(reason, 0)
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = embed("🔨 Ban", target.tag .. " został zbanowany.", 0xE74C3C)
    e.fields = {
      { name = "Powód", value = reason },
      { name = "Moderator", value = message.author.tag },
    }
    reply(message, e)
    logToChannel(message.guild, e)
  end,
}

commands.warn = {
  run = function(message, args)
    local target, reason = modTarget(message, args, enums.permission.kickMembers)
    if not target then return end
    local list = getWarns(message.guild.id, target.id)
    list[#list + 1] = {
      reason = reason,
      moderator = message.author.id,
      time = os.time(),
    }
    saveWarns()
    local e = embed("⚠️ Ostrzeżenie", target.tag .. " otrzymał ostrzeżenie (łącznie: " .. #list .. ").", 0xF1C40F)
    e.fields = {
      { name = "Powód", value = reason },
      { name = "Moderator", value = message.author.tag },
    }
    reply(message, e)
    logToChannel(message.guild, e)
    -- Próba wysłania DM do ostrzeżonego (może się nie udać, jeśli ma wyłączone DM)
    pcall(function()
      target:send("Otrzymałeś ostrzeżenie na serwerze **" .. message.guild.name .. "**.\nPowód: " .. reason)
    end)
  end,
}

commands.warns = {
  run = function(message, args)
    if not isMod(message.member, enums.permission.kickMembers) then
      return reply(message, "⛔ Nie masz uprawnień do tej komendy.")
    end
    local id = parseUserId(args[1])
    if not id then return reply(message, "Podaj użytkownika: `@osoba` lub jego ID.") end
    local list = getWarns(message.guild.id, id)
    if #list == 0 then return reply(message, "Ta osoba nie ma ostrzeżeń. ✅") end
    local lines = {}
    for i, w in ipairs(list) do
      lines[#lines + 1] = string.format("**%d.** %s – %s (<@%s>)",
        i, os.date("%Y-%m-%d", w.time), w.reason, tostring(w.moderator))
    end
    reply(message, embed("Ostrzeżenia <@" .. id .. ">", table.concat(lines, "\n"), 0xF1C40F))
  end,
}

commands.clearwarns = {
  run = function(message, args)
    if not isMod(message.member, enums.permission.kickMembers) then
      return reply(message, "⛔ Nie masz uprawnień do tej komendy.")
    end
    local id = parseUserId(args[1])
    if not id then return reply(message, "Podaj użytkownika: `@osoba` lub jego ID.") end
    warns[message.guild.id] = warns[message.guild.id] or {}
    warns[message.guild.id][id] = {}
    saveWarns()
    reply(message, "✅ Wyczyszczono ostrzeżenia.")
  end,
}

commands.clear = {
  run = function(message, args)
    if not isMod(message.member, enums.permission.manageMessages) then
      return reply(message, "⛔ Nie masz uprawnień do tej komendy.")
    end
    local n = tonumber(args[1])
    if not n or n < 1 or n > 100 then
      return reply(message, "Podaj liczbę wiadomości od 1 do 100.")
    end
    n = math.floor(n)
    -- +1, bo usuwamy też samą komendę
    -- Discord pozwala pobrać maksymalnie 100 wiadomości naraz
    local msgs = message.channel:getMessages(math.min(n + 1, 100))
    local ok, err = message.channel:bulkDelete(msgs)
    if not ok then
      return reply(message, "❌ Nie udało się (wiadomości starsze niż 14 dni nie mogą być usunięte hurtowo): " .. tostring(err))
    end
    local notice = message.channel:send("🧹 Usunięto " .. n .. " wiadomości.")
    if notice then
      require("timer").sleep(4000)
      notice:delete()
    end
  end,
}

---------------------------------------------------------------------------
-- 5. Zdarzenia
---------------------------------------------------------------------------
client:on("ready", function()
  print(string.format("[OK] Zalogowano jako %s (%s)", client.user.tag, client.user.id))
  client:setGame(config.status)
end)

client:on("messageCreate", function(message)
  if message.author.bot or not message.guild then return end

  local content = message.content
  if content:sub(1, #prefix) ~= prefix then return end

  local args = {}
  for w in content:sub(#prefix + 1):gmatch("%S+") do args[#args + 1] = w end
  local name = table.remove(args, 1)
  if not name then return end

  local cmd = commands[name:lower()]
  if not cmd then return end

  local ok, err = pcall(cmd.run, message, args)
  if not ok then
    print("[BŁĄD] komenda " .. name .. ": " .. tostring(err))
    message:reply("❌ Wystąpił błąd podczas wykonywania komendy.")
  end
end)

client:on("memberJoin", function(member)
  local guild = member.guild

  -- Auto-rola
  local roleId = config.roles.autorole
  if roleId then
    local ok, err = pcall(function() member:addRole(roleId) end)
    if not ok then print("[BŁĄD] autorole: " .. tostring(err)) end
  end

  -- Wiadomość powitalna
  local chId = config.channels.welcome
  if chId then
    local ch = guild:getChannel(chId)
    if ch then
      local desc = "Witaj " .. member.user.mentionString .. " na serwerze **" .. guild.name .. "**! 🐧\n"
        .. config.distro.tagline
      if config.channels.rules then
        desc = desc .. "\n\nPrzeczytaj regulamin: <#" .. config.channels.rules .. ">"
      end
      desc = desc .. "\nPotrzebujesz pomocy? Wpisz `" .. prefix .. "faq`."
      local e = embed("Nowy członek!", desc)
      e.thumbnail = { url = member.user:getAvatarURL() }
      ch:send({ embed = e })
    end
  end

  logToChannel(guild, embed("📥 Dołączył", member.tag .. " (`" .. member.id .. "`)", 0x2ECC71))
end)

client:on("memberLeave", function(member)
  logToChannel(member.guild, embed("📤 Opuścił serwer", member.tag .. " (`" .. member.id .. "`)", 0x95A5A6))
end)

client:run("Bot " .. token)
