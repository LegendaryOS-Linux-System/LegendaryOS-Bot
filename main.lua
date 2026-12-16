local fs = require("fs")
local uv = require("uv")
local timer = require("timer")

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
local store  = require("./lib/store")
local setup  = require("./lib/setup")

local discordia = require("discordia")
local enums = discordia.enums
local perm = enums.permission

local token = os.getenv("DISCORD_TOKEN")
if not token or token == "" then
  print("[BŁĄD] Brak DISCORD_TOKEN. Ustaw go w pliku .env lub w zmiennych środowiskowych.")
  os.exit(1)
end

-- Intenty: guilds(1) + guildMembers(2) + guildModeration(4) + guildMessages(512)
--          + guildMessageReactions(1024) + messageContent(32768)
-- UWAGA: "Server Members Intent" oraz "Message Content Intent" trzeba włączyć
-- w Discord Developer Portal -> Bot -> Privileged Gateway Intents.
local client = discordia.Client({
  gatewayIntents = 1 + 2 + 4 + 512 + 1024 + 32768,
})

setup.init(client, config)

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

-- Logi ważniejsze trafiają do kanału mod-only w kategorii Admin-Only
local function logMod(guild, e) setup.log(guild, e) end

-- Czy autor może używać komend moderacyjnych?
local function isMod(member, p)
  if not member then return false end
  if member:hasPermission(perm.administrator) then return true end
  if member:hasPermission(p) then return true end
  local role = config.roles.moderator
  if role and member:hasRole(role) then return true end
  return false
end

local function isAdmin(member)
  if not member then return false end
  return member:hasPermission(perm.administrator) or member:hasPermission(perm.manageGuild)
end

-- Akcje wykonane przez bota (żeby nie dublować logów ze zdarzeń Discorda)
local recent = {}
local function markRecent(kind, guildId, userId) recent[kind .. ":" .. guildId .. ":" .. userId] = os.time() end
local function wasRecent(kind, guildId, userId)
  local t = recent[kind .. ":" .. guildId .. ":" .. userId]
  return t ~= nil and os.time() - t < 20
end

local function dm(user, text)
  pcall(function() user:send(text) end)
end

local function chanMention(guild, key, fallback)
  local ch = setup.getChannel(guild, key)
  return ch and ("<#" .. ch.id .. ">") or fallback
end

---------------------------------------------------------------------------
-- 3. Ostrzeżenia (warns.json)
---------------------------------------------------------------------------
local WARN_FILE = "warns.json"
local warns = store.load(WARN_FILE)

local function saveWarns() store.save(WARN_FILE, warns) end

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
  run = function(message)
    local e = embed(config.distro.name .. " – pomoc / help",
      "Prefiks komend / prefix: `" .. prefix .. "`")
    e.fields = {
      { name = "Ogólne / General", inline = false, value = table.concat({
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
        "`ban @osoba [powód]` / `unban <ID> [powód]`",
        "`warn @osoba [powód]` – ostrzeżenie + automatyczna kara (§ 3.2)",
        "`warns @osoba` / `clearwarns @osoba`",
        "`timeout @osoba <minuty> [powód]` / `untimeout @osoba`",
        "`clear <1-100>` – usuwa wiadomości",
      }, "\n") },
      { name = "Administracja", inline = false, value = table.concat({
        "`setup` – tworzy brakujące kanały/rolę i wysyła regulamin + weryfikację",
        "`setup force` / `postrules` – wysyła regulamin od nowa",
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
      "Najnowszy obraz systemu znajdziesz tutaj / Get the latest image here:\n" .. config.distro.download))
  end,
}

commands.rules = {
  run = function(message)
    local g = message.guild
    reply(message, embed("📜 Regulamin / Rules",
      "🇵🇱 Pełny regulamin znajdziesz na kanale " .. chanMention(g, "rules", "#regulamin") .. ".\n"
      .. "🇬🇧 The full rules are in " .. chanMention(g, "rules", "#regulamin") .. "."))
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
    local verified = setup.getVerifiedRole(message.guild)
    e.fields = {
      { name = "ID", value = member.id, inline = true },
      { name = "Konto od", value = discordia.Date.fromSnowflake(member.id):toISO("T", "Z"):sub(1, 10), inline = true },
      { name = "Na serwerze od", value = (member.joinedAt or "?"):sub(1, 10), inline = true },
      { name = "Ostrzeżenia", value = tostring(#getWarns(message.guild.id, member.id)), inline = true },
      { name = "Zweryfikowany", value = (verified and member:hasRole(verified.id)) and "tak" or "nie", inline = true },
    }
    reply(message, e)
  end,
}

-- Wspólna część komend moderacyjnych: sprawdza uprawnienia i cel.
-- reasonFrom = indeks argumentu, od którego zaczyna się powód (domyślnie 2).
local function modTarget(message, args, p, reasonFrom)
  reasonFrom = reasonFrom or 2
  if not isMod(message.member, p) then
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
  local reason = #args >= reasonFrom and table.concat(args, " ", reasonFrom) or "Brak powodu"
  return target, reason
end

local function modEmbed(title, text, color, reason, message)
  local e = embed(title, text, color)
  e.fields = {
    { name = "Powód / Reason", value = reason },
    { name = "Moderator", value = message.author.tag },
  }
  return e
end

commands.kick = {
  run = function(message, args)
    local target, reason = modTarget(message, args, perm.kickMembers)
    if not target then return end
    dm(target.user, "Zostałeś wyrzucony z serwera / You were kicked from **" .. message.guild.name .. "**.\nPowód / Reason: " .. reason)
    markRecent("leave", message.guild.id, target.id)
    local ok, err = target:kick(reason)
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = modEmbed("👢 Kick", target.tag .. " został wyrzucony.", 0xE67E22, reason, message)
    reply(message, e)
    logMod(message.guild, e)
  end,
}

commands.ban = {
  run = function(message, args)
    local target, reason = modTarget(message, args, perm.banMembers)
    if not target then return end
    dm(target.user, "Zostałeś zbanowany na serwerze / You were banned from **" .. message.guild.name .. "**.\nPowód / Reason: " .. reason)
    markRecent("ban", message.guild.id, target.id)
    markRecent("leave", message.guild.id, target.id)
    local ok, err = target:ban(reason, 0)
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = modEmbed("🔨 Ban", target.tag .. " został zbanowany.", 0xE74C3C, reason, message)
    reply(message, e)
    logMod(message.guild, e)
  end,
}

commands.unban = {
  run = function(message, args)
    if not isMod(message.member, perm.banMembers) then
      return reply(message, "⛔ Nie masz uprawnień do tej komendy.")
    end
    local id = parseUserId(args[1])
    if not id then return reply(message, "Podaj ID użytkownika: `" .. prefix .. "unban <ID> [powód]`") end
    local reason = #args >= 2 and table.concat(args, " ", 2) or "Brak powodu"
    markRecent("unban", message.guild.id, id)
    local ok, err = message.guild:unbanUser(id, reason)
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = modEmbed("♻️ Unban", "<@" .. id .. "> (`" .. id .. "`) został odbanowany.", 0x2ECC71, reason, message)
    reply(message, e)
    logMod(message.guild, e)
  end,
}

commands.timeout = {
  run = function(message, args)
    local target, reason = modTarget(message, args, perm.kickMembers, 3)
    if not target then return end
    local minutes = tonumber(args[2])
    if not minutes or minutes < 1 or minutes > 40320 then
      return reply(message, "Podaj czas w minutach (1–40320): `" .. prefix .. "timeout @osoba <minuty> [powód]`")
    end
    minutes = math.floor(minutes)
    local ok, err = target:timeoutFor(minutes * 60)
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = modEmbed("🔇 Timeout", target.tag .. " – timeout na **" .. minutes .. " min**.", 0xE67E22, reason, message)
    reply(message, e)
    logMod(message.guild, e)
    dm(target.user, "Otrzymałeś timeout (" .. minutes .. " min) na serwerze **" .. message.guild.name .. "**.\nPowód / Reason: " .. reason)
  end,
}

commands.untimeout = {
  run = function(message, args)
    local target = modTarget(message, args, perm.kickMembers)
    if not target then return end
    local ok, err = target:removeTimeout()
    if not ok then return reply(message, "❌ Nie udało się: " .. tostring(err)) end
    local e = modEmbed("🔊 Koniec timeoutu", target.tag .. " – timeout zdjęty.", 0x2ECC71, "—", message)
    reply(message, e)
    logMod(message.guild, e)
  end,
}

-- Automatyczne kary wg regulaminu § 3.2. Zwraca opis wykonanej kary.
local function autoPunish(message, target, count, reason)
  local ap = config.autoPunish
  if not ap.enabled then return nil end
  local guild = message.guild

  if count <= 1 then
    return "upomnienie / verbal warning"
  elseif count == 2 then
    local ok, err = target:timeoutFor(ap.timeoutSeconds)
    if ok then return "timeout (24h)" end
    return "❌ timeout nieudany: " .. tostring(err)
  elseif count == 3 then
    dm(target.user, "Przekroczyłeś limit ostrzeżeń na serwerze / Warn limit reached on **" .. guild.name .. "** – kick.\nPowód / Reason: " .. reason)
    markRecent("leave", guild.id, target.id)
    local ok, err = target:kick("3 ostrzeżenia / 3 warnings: " .. reason)
    if ok then return "kick" end
    return "❌ kick nieudany: " .. tostring(err)
  else
    dm(target.user, "Przekroczyłeś limit ostrzeżeń na serwerze / Warn limit exceeded on **" .. guild.name .. "** – ban.\nPowód / Reason: " .. reason)
    markRecent("ban", guild.id, target.id)
    markRecent("leave", guild.id, target.id)
    local ok, err = target:ban("Kolejne naruszenia / further violations: " .. reason, 0)
    if ok then return "ban" end
    return "❌ ban nieudany: " .. tostring(err)
  end
end

commands.warn = {
  run = function(message, args)
    local target, reason = modTarget(message, args, perm.kickMembers)
    if not target then return end
    local list = getWarns(message.guild.id, target.id)
    list[#list + 1] = {
      reason = reason,
      moderator = message.author.id,
      time = os.time(),
    }
    saveWarns()
    local count = #list

    -- DM przed ewentualną karą (po kicku/banie nie da się już napisać)
    dm(target.user, "Otrzymałeś ostrzeżenie (" .. count .. ") na serwerze / You were warned on **" .. message.guild.name .. "**.\nPowód / Reason: " .. reason)

    local e = modEmbed("⚠️ Ostrzeżenie", target.tag .. " otrzymał ostrzeżenie (łącznie: " .. count .. ").", 0xF1C40F, reason, message)
    local punishment = autoPunish(message, target, count, reason)
    if punishment then
      e.fields[#e.fields + 1] = { name = "Kara (§ 3.2)", value = punishment }
    end
    reply(message, e)
    logMod(message.guild, e)
  end,
}

commands.warns = {
  run = function(message, args)
    if not isMod(message.member, perm.kickMembers) then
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
    reply(message, embed("Ostrzeżenia – " .. "<@" .. id .. ">", table.concat(lines, "\n"), 0xF1C40F))
  end,
}

commands.clearwarns = {
  run = function(message, args)
    if not isMod(message.member, perm.kickMembers) then
      return reply(message, "⛔ Nie masz uprawnień do tej komendy.")
    end
    local id = parseUserId(args[1])
    if not id then return reply(message, "Podaj użytkownika: `@osoba` lub jego ID.") end
    warns[message.guild.id] = warns[message.guild.id] or {}
    warns[message.guild.id][id] = {}
    saveWarns()
    reply(message, "✅ Wyczyszczono ostrzeżenia.")
    logMod(message.guild, modEmbed("🧽 Wyczyszczono ostrzeżenia", "<@" .. id .. ">", 0x95A5A6, "—", message))
  end,
}

commands.clear = {
  run = function(message, args)
    if not isMod(message.member, perm.manageMessages) then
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
    logMod(message.guild, modEmbed("🧹 Clear", "Usunięto " .. n .. " wiadomości na <#" .. message.channel.id .. ">.", 0x95A5A6, "—", message))
    local notice = message.channel:send("🧹 Usunięto " .. n .. " wiadomości.")
    if notice then
      timer.sleep(4000)
      notice:delete()
    end
  end,
}

-- Tworzy brakujące kanały/rolę i wysyła regulamin + wiadomość weryfikacyjną
commands.setup = {
  run = function(message, args)
    if not isAdmin(message.member) then
      return reply(message, "⛔ Ta komenda jest tylko dla administratorów.")
    end
    local force = args[1] and args[1]:lower() == "force"
    local report = setup.run(message.guild, { create = true, force = force })
    local e = embed("⚙️ Setup serwera", table.concat(report, "\n"))
    reply(message, e)
    logMod(message.guild, modEmbed("⚙️ Setup serwera", table.concat(report, "\n"), config.distro.color, force and "force" or "—", message))
  end,
}

commands.postrules = {
  run = function(message)
    if not isAdmin(message.member) then
      return reply(message, "⛔ Ta komenda jest tylko dla administratorów.")
    end
    local ok, msg = setup.postRules(message.guild, true)
    reply(message, ok and ("📜 Regulamin: " .. tostring(msg)) or ("❌ " .. tostring(msg)))
    if ok then
      logMod(message.guild, modEmbed("📜 Regulamin wysłany ponownie", tostring(msg), config.distro.color, "—", message))
    end
  end,
}

---------------------------------------------------------------------------
-- 5. Zdarzenia
---------------------------------------------------------------------------
local function runSetupForGuild(guild, label)
  if config.guildId and guild.id ~= config.guildId then return end
  local ok, report = pcall(setup.run, guild, { create = config.autoSetup, force = false })
  if not ok then
    print("[BŁĄD] setup " .. guild.name .. ": " .. tostring(report))
    return
  end
  print("[SETUP] " .. guild.name .. " (" .. label .. ")")
  for _, line in ipairs(report) do print("   " .. line) end
  logMod(guild, embed("🟢 Bot uruchomiony / " .. label, table.concat(report, "\n"), 0x2ECC71))
end

client:on("ready", function()
  print(string.format("[OK] Zalogowano jako %s (%s)", client.user.tag, client.user.id))
  client:setGame(config.status)
  for guild in client.guilds:iter() do
    runSetupForGuild(guild, "start")
  end
end)

client:on("guildCreate", function(guild)
  -- Bot dodany na nowy serwer (przy starcie obsługuje to zdarzenie "ready")
  if not client.user then return end
  runSetupForGuild(guild, "nowy serwer")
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
    logMod(message.guild, embed("⚠️ Błąd komendy `" .. name .. "`", "```\n" .. tostring(err):sub(1, 1500) .. "\n```", 0xE74C3C))
  end
end)

-- Powitanie na kanale "powitalnia" + auto-rola + log
client:on("memberJoin", function(member)
  local guild = member.guild

  -- Auto-rola
  local roleId = config.roles.autorole
  if roleId then
    local ok, err = pcall(function() member:addRole(roleId) end)
    if not ok then print("[BŁĄD] autorole: " .. tostring(err)) end
  end

  -- Wiadomość powitalna
  local ch = setup.getChannel(guild, "welcome")
  if ch then
    local mention = member.user.mentionString
    local lines = {
      "🇵🇱 Witaj " .. mention .. " na serwerze **" .. guild.name .. "**! 🐧",
      "🇬🇧 Welcome " .. mention .. " to the **" .. guild.name .. "** server!",
      "",
      "📜 Regulamin / Rules: " .. chanMention(guild, "rules", "#regulamin"),
    }
    if config.verification.enabled then
      lines[#lines + 1] = "✅ Weryfikacja / Verification: " .. chanMention(guild, "verify", "#weryfikacja")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Potrzebujesz pomocy? / Need help? `" .. prefix .. "faq`"

    local e = embed("👋 Witaj / Welcome!", table.concat(lines, "\n"), 0x2ECC71)
    e.thumbnail = { url = member.user:getAvatarURL() }
    e.footer = { text = config.distro.name .. " — członek / member #" .. tostring(guild.totalMemberCount or guild.memberCount or "?") }
    local ok, err = pcall(function() return ch:send({ content = mention, embed = e }) end)
    if not ok then print("[BŁĄD] powitanie: " .. tostring(err)) end
  end

  local created = discordia.Date.fromSnowflake(member.id):toISO("T", "Z"):sub(1, 10)
  logMod(guild, embed("📥 Dołączył", member.tag .. " (`" .. member.id .. "`)\nKonto utworzone: " .. created, 0x2ECC71))
end)

-- Pożegnanie na kanale "powitalnia" + log
client:on("memberLeave", function(member)
  local guild = member.guild
  local tag = member.tag or "?"

  -- Przy kicku/banie z bota nie wysyłamy publicznego pożegnania
  if not wasRecent("leave", guild.id, member.id) then
    local ch = setup.getChannel(guild, "welcome")
    if ch then
      local e = embed("😢 Do zobaczenia / Goodbye",
        "🇵🇱 **" .. tag .. "** opuścił(a) serwer. Do zobaczenia!\n"
        .. "🇬🇧 **" .. tag .. "** has left the server. See you!", 0x95A5A6)
      local ok, err = pcall(function() return ch:send({ embed = e }) end)
      if not ok then print("[BŁĄD] pożegnanie: " .. tostring(err)) end
    end
  end

  logMod(guild, embed("📤 Opuścił serwer", tag .. " (`" .. member.id .. "`)", 0x95A5A6))
end)

-- Bany/unbany wykonane poza botem (np. z panelu Discorda)
client:on("userBan", function(user, guild)
  if wasRecent("ban", guild.id, user.id) then return end
  logMod(guild, embed("🔨 Ban (poza botem)", user.tag .. " (`" .. user.id .. "`)", 0xE74C3C))
end)

client:on("userUnban", function(user, guild)
  if wasRecent("unban", guild.id, user.id) then return end
  logMod(guild, embed("♻️ Unban (poza botem)", user.tag .. " (`" .. user.id .. "`)", 0x2ECC71))
end)

---------------------------------------------------------------------------
-- 6. Weryfikacja – reakcja pod wiadomością na kanale "weryfikacja"
---------------------------------------------------------------------------
local seenReactions = {}

local function stripVS(s) return (tostring(s):gsub("\239\184\143", "")) end

local function handleVerifyReaction(channel, messageId, hash, userId)
  if not config.verification.enabled then return end
  if not client.user or userId == client.user.id then return end
  if not channel or not channel.guild then return end
  local guild = channel.guild

  if messageId ~= setup.verifyMessageId(guild) then return end
  if stripVS(hash) ~= stripVS(config.verification.emoji) then return end

  -- Discordia potrafi wywołać kilka zdarzeń reakcji naraz – zabezpieczenie przed duplikatami
  local key = messageId .. ":" .. userId
  local now = os.time()
  if seenReactions[key] and now - seenReactions[key] < 5 then return end
  seenReactions[key] = now

  local member = guild:getMember(userId)
  if not member or member.user.bot then return end

  local role = setup.getVerifiedRole(guild)
  if not role then
    logMod(guild, embed("⚠️ Weryfikacja nie działa",
      "Brak roli **" .. config.verification.roleName .. "**. Użyj `" .. prefix .. "setup`.", 0xE74C3C))
    return
  end

  if not member:hasRole(role.id) then
    local ok, err = member:addRole(role.id)
    if ok then
      logMod(guild, embed("✅ Zweryfikowano", member.tag .. " (`" .. member.id .. "`)", 0x2ECC71))
      dm(member.user, "✅ Zweryfikowano na serwerze / Verified on **" .. guild.name .. "**. Witaj! / Welcome!")
    else
      logMod(guild, embed("⚠️ Weryfikacja nieudana",
        member.tag .. ": " .. tostring(err) .. "\nRola bota musi być wyżej niż rola **" .. role.name .. "**.", 0xE74C3C))
    end
  end

  -- Sprzątanie: usuń reakcję użytkownika, żeby licznik pod wiadomością był czysty
  pcall(function()
    local m = channel:getMessage(messageId)
    if m then m:removeReaction(config.verification.emoji, userId) end
  end)
end

-- Zależnie od wersji Discordii emitowane są różne zdarzenia – obsługujemy wszystkie.
client:on("reactionAddAny", function(channel, messageId, hash, userId)
  handleVerifyReaction(channel, messageId, hash, userId)
end)
client:on("reactionAddUncached", function(channel, messageId, hash, userId)
  handleVerifyReaction(channel, messageId, hash, userId)
end)
client:on("reactionAdd", function(reaction, userId)
  local msg = reaction.message
  handleVerifyReaction(msg.channel, msg.id, reaction.emojiId or reaction.emojiName, userId)
end)

client:run("Bot " .. token)
