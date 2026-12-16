local fs = require("fs")
local discordia = require("discordia")
local enums = discordia.enums
local perm = enums.permission

local rules = require("./rules")
local store = require("./store")

local M = {}

local STATE_FILE = "state.json"
local state = store.load(STATE_FILE) -- [guildId] = { rulesHash, rulesMessages, verifyHash, verifyMessage }
local cache = {}                     -- [guildId][key] = channelId

local client, config

function M.init(c, cfg)
  client, config = c, cfg
end

local function saveState() store.save(STATE_FILE, state) end

local function guildState(guildId)
  state[guildId] = state[guildId] or {}
  return state[guildId]
end

---------------------------------------------------------------------------
-- Normalizacja nazw: "📜┃Regulamin", "STRONA GŁÓWNA" -> "regulamin", "stronaglowna"
---------------------------------------------------------------------------
local PL = {
  ["\196\133"] = "a", ["\196\135"] = "c", ["\196\153"] = "e", ["\197\130"] = "l",
  ["\197\132"] = "n", ["\195\179"] = "o", ["\197\155"] = "s", ["\197\186"] = "z", ["\197\188"] = "z",
  ["\196\132"] = "a", ["\196\134"] = "c", ["\196\152"] = "e", ["\197\129"] = "l",
  ["\197\131"] = "n", ["\195\147"] = "o", ["\197\154"] = "s", ["\197\185"] = "z", ["\197\187"] = "z",
}

local function norm(s)
  s = tostring(s or "")
  s = s:gsub("[\195-\197][\128-\191]", function(c) return PL[c] or "" end)
  return (s:lower():gsub("[^a-z0-9]", ""))
end
M.norm = norm

---------------------------------------------------------------------------
-- Szukanie kanałów / kategorii / ról
---------------------------------------------------------------------------
local function findCategory(guild, name)
  local target = norm(name)
  for cat in guild.categories:iter() do
    if norm(cat.name) == target then return cat end
  end
end

local function findChannel(guild, spec)
  if spec.id then
    local ch = guild:getChannel(spec.id)
    if ch then return ch end
  end
  local target = norm(spec.name)
  local wantCat = spec.category and norm(spec.category) or nil
  local exactInCat, exact, contains
  for ch in guild.textChannels:iter() do
    local n = norm(ch.name)
    if n == target then
      local catName = ch.category and norm(ch.category.name) or nil
      if wantCat and catName == wantCat then
        exactInCat = exactInCat or ch
      else
        exact = exact or ch
      end
    elseif not contains and n:find(target, 1, true) then
      contains = ch
    end
  end
  return exactInCat or exact or contains
end

local function findRole(guild, name)
  local target = norm(name)
  for role in guild.roles:iter() do
    if norm(role.name) == target then return role end
  end
end

---------------------------------------------------------------------------
-- Uprawnienia nowo tworzonych kanałów
---------------------------------------------------------------------------
local function lockPrivate(guild, channel)
  local me = guild.me
  if me then
    channel:getPermissionOverwriteFor(me):allowPermissions(
      perm.readMessages, perm.sendMessages, perm.embedLinks, perm.readMessageHistory, perm.manageMessages)
  end
  local modId = config.roles.moderator
  local modRole = modId and guild:getRole(modId)
  if modRole then
    channel:getPermissionOverwriteFor(modRole):allowPermissions(
      perm.readMessages, perm.sendMessages, perm.readMessageHistory)
  end
  channel:getPermissionOverwriteFor(guild.defaultRole):denyPermissions(perm.readMessages)
end

local function lockReadOnly(guild, channel)
  local me = guild.me
  if me then
    channel:getPermissionOverwriteFor(me):allowPermissions(
      perm.readMessages, perm.sendMessages, perm.embedLinks, perm.addReactions, perm.manageMessages)
  end
  channel:getPermissionOverwriteFor(guild.defaultRole):denyPermissions(perm.sendMessages)
end

---------------------------------------------------------------------------
-- Tworzenie brakujących elementów
---------------------------------------------------------------------------
local function ensureCategory(guild, name, private)
  local cat = findCategory(guild, name)
  if cat then return cat, false end
  local created, err = guild:createCategory(name)
  if not created then return nil, err end
  if private then pcall(lockPrivate, guild, created) end
  return created, true
end

-- Zwraca: kanał, czy_utworzony  |  nil, błąd
local function ensureChannel(guild, spec)
  local ch = findChannel(guild, spec)
  if ch then return ch, false end

  local cat
  if spec.category then
    local err
    cat, err = ensureCategory(guild, spec.category, spec.private)
    if not cat then return nil, "kategoria " .. spec.category .. ": " .. tostring(err) end
  end

  local created, err
  if cat then created, err = cat:createTextChannel(spec.name)
  else created, err = guild:createTextChannel(spec.name) end
  if not created then return nil, tostring(err) end

  if spec.private then pcall(lockPrivate, guild, created)
  elseif spec.readonly then pcall(lockReadOnly, guild, created) end
  return created, true
end

local function ensureVerifiedRole(guild)
  local v = config.verification
  if v.roleId then
    local r = guild:getRole(v.roleId)
    if r then return r, false end
  end
  local r = findRole(guild, v.roleName)
  if r then return r, false end
  local created, err = guild:createRole(v.roleName)
  if not created then return nil, tostring(err) end
  pcall(function() created:setColor(v.roleColor) end)
  return created, true
end

---------------------------------------------------------------------------
-- Publiczne gettery (bez tworzenia) – używane przez logi, powitania itd.
---------------------------------------------------------------------------
function M.getChannel(guild, key)
  if not guild then return nil end
  cache[guild.id] = cache[guild.id] or {}
  local id = cache[guild.id][key]
  if id then
    local ch = guild:getChannel(id)
    if ch then return ch end
    cache[guild.id][key] = nil
  end
  local spec = config.channels[key]
  if not spec then return nil end
  local ch = findChannel(guild, spec)
  if ch then cache[guild.id][key] = ch.id end
  return ch
end

function M.getVerifiedRole(guild)
  local v = config.verification
  if v.roleId then
    local r = guild:getRole(v.roleId)
    if r then return r end
  end
  return findRole(guild, v.roleName)
end

-- Wysyła log do kanału mod-only (kategoria Admin-Only)
function M.log(guild, embed)
  local ch = M.getChannel(guild, "logs")
  if not ch then
    print("[LOG] brak kanału logów: " .. tostring(embed.title))
    return
  end
  local ok, err = pcall(function() return ch:send({ embed = embed }) end)
  if not ok then print("[BŁĄD] log: " .. tostring(err)) end
end

---------------------------------------------------------------------------
-- Regulamin -> kanał "regulamin" (kategoria "Strona Główna")
---------------------------------------------------------------------------
local function readRulesText()
  local ok, data = pcall(fs.readFileSync, config.rulesFile)
  if ok and data and #data > 0 then return data end
  return nil, "nie można odczytać pliku " .. config.rulesFile
end

function M.postRules(guild, force)
  local ch = M.getChannel(guild, "rules")
  if not ch then return false, "brak kanału #" .. config.channels.rules.name end
  local text, err = readRulesText()
  if not text then return false, err end

  local sig = rules.hash(text .. string.format("%x", config.distro.color))
  local gs = guildState(guild.id)

  if not force and gs.rulesHash == sig and type(gs.rulesMessages) == "table" and #gs.rulesMessages > 0 then
    local intact = true
    for _, id in ipairs(gs.rulesMessages) do
      if not ch:getMessage(id) then intact = false break end
    end
    if intact then return true, "bez zmian" end
  end

  -- usuń stare wiadomości regulaminu
  for _, id in ipairs(gs.rulesMessages or {}) do
    local m = ch:getMessage(id)
    if m then pcall(function() m:delete() end) end
  end

  local messages = rules.build(text, {
    color = config.distro.color,
    colors = { pl = 0xE74C3C, en = 0x3498DB },
    footerText = "Ostatnia aktualizacja / Last updated: " .. os.date("!%Y-%m-%d"),
  })

  local ids = {}
  for _, payload in ipairs(messages) do
    local m, sendErr = ch:send(payload)
    if not m then
      gs.rulesMessages, gs.rulesHash = ids, nil
      saveState()
      return false, "wysyłanie: " .. tostring(sendErr)
    end
    ids[#ids + 1] = m.id
  end

  gs.rulesMessages, gs.rulesHash = ids, sig
  saveState()
  return true, "wysłano " .. #ids .. " wiad."
end

---------------------------------------------------------------------------
-- Wiadomość weryfikacyjna -> kanał "weryfikacja"
---------------------------------------------------------------------------
local function verifyEmbed(guild)
  local rulesCh = M.getChannel(guild, "rules")
  local rulesMention = rulesCh and ("<#" .. rulesCh.id .. ">") or "#regulamin"
  local emoji = config.verification.emoji
  return {
    title = "✅ Weryfikacja / Verification",
    color = 0x2ECC71,
    description = table.concat({
      "🇵🇱 **Aby uzyskać dostęp do serwera:**",
      "1. Przeczytaj regulamin: " .. rulesMention,
      "2. Kliknij reakcję " .. emoji .. " pod tą wiadomością.",
      "Klikając, akceptujesz regulamin (§ 6).",
      "",
      "🇬🇧 **To get access to the server:**",
      "1. Read the rules: " .. rulesMention,
      "2. Click the " .. emoji .. " reaction below this message.",
      "By reacting, you accept the rules (§ 6).",
    }, "\n"),
    footer = { text = config.distro.name .. " — " .. config.distro.slogan },
  }
end

function M.postVerification(guild, force)
  if not config.verification.enabled then return true, "wyłączona" end
  local ch = M.getChannel(guild, "verify")
  if not ch then return false, "brak kanału #" .. config.channels.verify.name end

  local e = verifyEmbed(guild)
  local sig = rules.hash(e.description .. config.verification.emoji)
  local gs = guildState(guild.id)

  if not force and gs.verifyHash == sig and gs.verifyMessage then
    local m = ch:getMessage(gs.verifyMessage)
    if m then return true, "bez zmian" end
  end

  if gs.verifyMessage then
    local old = ch:getMessage(gs.verifyMessage)
    if old then pcall(function() old:delete() end) end
  end

  local m, err = ch:send({ embed = e })
  if not m then return false, "wysyłanie: " .. tostring(err) end
  local ok, rErr = pcall(function() return m:addReaction(config.verification.emoji) end)
  if not ok then print("[BŁĄD] reakcja weryfikacji: " .. tostring(rErr)) end

  gs.verifyMessage, gs.verifyHash = m.id, sig
  saveState()
  return true, "wysłano"
end

function M.verifyMessageId(guild)
  return guildState(guild.id).verifyMessage
end

---------------------------------------------------------------------------
-- Pełny setup serwera. Zwraca listę linii raportu.
--   opts.create – czy tworzyć brakujące kanały/kategorie/rolę
--   opts.force  – czy wysłać regulamin i weryfikację od nowa
---------------------------------------------------------------------------
function M.run(guild, opts)
  opts = opts or {}
  local report = {}
  local function add(icon, text) report[#report + 1] = icon .. " " .. text end

  local order = { "rules", "welcome", "verify", "logs" }
  for _, key in ipairs(order) do
    local spec = config.channels[key]
    local ok, ch, created = pcall(function()
      if opts.create then return ensureChannel(guild, spec) end
      return findChannel(guild, spec)
    end)
    if not ok then
      add("❌", "#" .. spec.name .. ": " .. tostring(ch))
    else
      -- ensureChannel zwraca (kanał, czy_utworzony) albo (nil, błąd)
      if ch then
        cache[guild.id] = cache[guild.id] or {}
        cache[guild.id][key] = ch.id
        add(created == true and "🆕" or "✅", "<#" .. ch.id .. ">" .. (created == true and " – utworzono" or " – znaleziono"))
      else
        add("❌", "#" .. spec.name .. ": " .. (created and tostring(created) or "nie znaleziono"))
      end
    end
  end

  if config.verification.enabled then
    local ok, role, created = pcall(function()
      if opts.create then return ensureVerifiedRole(guild) end
      return M.getVerifiedRole(guild)
    end)
    if ok and role and type(role) == "table" then
      add(created == true and "🆕" or "✅", "rola **" .. role.name .. "**" .. (created == true and " – utworzona" or ""))
    else
      add("❌", "rola " .. config.verification.roleName .. ": " .. tostring(role or created or "brak"))
    end
  end

  local ok, res, msg = pcall(M.postRules, guild, opts.force)
  if ok then add(res and "📜" or "❌", "regulamin: " .. tostring(msg)) else add("❌", "regulamin: " .. tostring(res)) end

  ok, res, msg = pcall(M.postVerification, guild, opts.force)
  if ok then add(res and "🛡️" or "❌", "weryfikacja: " .. tostring(msg)) else add("❌", "weryfikacja: " .. tostring(res)) end

  return report
end

return M
