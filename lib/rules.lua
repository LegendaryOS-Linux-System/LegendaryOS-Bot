local M = {}

local MAX_EMBEDS_PER_MESSAGE = 10
local MAX_CHARS_PER_MESSAGE  = 5500 -- limit Discorda to 6000 znaków na wiadomość
local MAX_DESC = 4000                -- limit Discorda to 4096

---------------------------------------------------------------------------
-- Pomocnicze
---------------------------------------------------------------------------
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- liczba znaków UTF-8 (nie bajtów)
local function ulen(s)
  if not s then return 0 end
  return select(2, s:gsub("[^\128-\191]", ""))
end
M.ulen = ulen

function M.hash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x:%d", h, #s)
end

local function startsWith(s, p) return s:sub(1, #p) == p end

---------------------------------------------------------------------------
-- Parsowanie
---------------------------------------------------------------------------
function M.parse(text)
  text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
  if text:sub(1, 3) == "\239\187\191" then text = text:sub(4) end -- BOM

  local doc = { header = { title = nil, lines = {} }, langs = {}, footer = { title = nil, lines = {} } }
  local lang, section, mode = nil, nil, "header"

  for raw in (text .. "\n"):gmatch("(.-)\n") do
    local line = trim(raw)
    if line == "---" then
      -- separator, ignorujemy
    elseif startsWith(line, "⬡") then
      if not doc.header.title then
        doc.header.title = line
      else
        mode = "footer"
        doc.footer.title = line
      end
    elseif startsWith(line, "🇵🇱") or startsWith(line, "🇬🇧") then
      lang = { title = line, sections = {} }
      doc.langs[#doc.langs + 1] = lang
      section, mode = nil, "lang"
    elseif startsWith(line, "§") and lang then
      section = { title = line, lines = {} }
      lang.sections[#lang.sections + 1] = section
      mode = "section"
    elseif mode == "header" then
      doc.header.lines[#doc.header.lines + 1] = line
    elseif mode == "footer" then
      doc.footer.lines[#doc.footer.lines + 1] = line
    elseif mode == "section" and section then
      section.lines[#section.lines + 1] = line
    end
  end
  return doc
end

---------------------------------------------------------------------------
-- Formatowanie treści sekcji do markdownu Discorda
---------------------------------------------------------------------------
function M.formatLines(lines)
  local out, inList, lastBlank = {}, false, true
  for _, line in ipairs(lines) do
    if line == "" then
      if not lastBlank then out[#out + 1] = "" end
      lastBlank, inList = true, false
    else
      lastBlank = false
      if line:match("^%d+%.%d+%s") then
        out[#out + 1] = "**" .. line .. "**"
        inList = false
      elseif line:match("^%d+\195\151") or inList then -- "1× ..." albo element listy po "Podaj:"
        out[#out + 1] = "• " .. line
        inList = true -- kolejne linie (np. "Dalsze naruszenia → ban") też są punktami
      else
        out[#out + 1] = line
      end
      if line:sub(-1) == ":" then inList = true end
    end
  end
  while out[#out] == "" do out[#out] = nil end
  local s = table.concat(out, "\n")
  if ulen(s) > MAX_DESC then s = s:sub(1, MAX_DESC - 1) .. "…" end
  return s
end

local function linkify(line)
  -- "GitHub: github.com/x" -> "[GitHub](https://github.com/x)"
  local label, url = line:match("^([^:]+):%s*(%S+)$")
  if label and url and url:find("%.") and not url:find("^%a+://") then
    return "[" .. label .. "](https://" .. url .. ")"
  elseif label and url and url:find("^https?://") then
    return "[" .. label .. "](" .. url .. ")"
  end
  return line
end

---------------------------------------------------------------------------
-- Budowa wiadomości
---------------------------------------------------------------------------
local function embedChars(e)
  return ulen(e.title) + ulen(e.description) + ulen(e.footer and e.footer.text)
end

-- opts: { color = 0x..., colors = { pl = 0x.., en = 0x.. }, footerText = "..." }
-- Zwraca listę payloadów: { { embeds = {...} }, ... }
function M.build(text, opts)
  opts = opts or {}
  local doc = M.parse(text)
  local items = {} -- { embed = {...}, breakBefore = bool }

  local function add(e, brk) items[#items + 1] = { embed = e, breakBefore = brk or false } end

  -- nagłówek
  if doc.header.title then
    local desc = {}
    for i, l in ipairs(doc.header.lines) do
      if l ~= "" then desc[#desc + 1] = (i == 1) and ("**" .. l .. "**") or l end
    end
    add({ title = doc.header.title, description = table.concat(desc, "\n"), color = opts.color })
  end

  -- sekcje językowe
  for li, lang in ipairs(doc.langs) do
    local isPl = startsWith(lang.title, "🇵🇱")
    local color = (opts.colors and opts.colors[isPl and "pl" or "en"]) or opts.color
    add({ title = lang.title, color = color }, li > 1) -- pierwszy język razem z nagłówkiem
    for _, sec in ipairs(lang.sections) do
      add({ title = sec.title, description = M.formatLines(sec.lines), color = color })
    end
  end

  -- stopka
  if doc.footer.title then
    local desc = {}
    for _, l in ipairs(doc.footer.lines) do
      if l ~= "" then desc[#desc + 1] = linkify(l) end
    end
    add({ title = doc.footer.title, description = table.concat(desc, "\n"), color = opts.color })
  end

  -- grupowanie w wiadomości
  local messages, cur, curChars = {}, {}, 0
  local function flush()
    if #cur > 0 then messages[#messages + 1] = { embeds = cur } end
    cur, curChars = {}, 0
  end
  for _, it in ipairs(items) do
    local n = embedChars(it.embed)
    if it.breakBefore or #cur >= MAX_EMBEDS_PER_MESSAGE or curChars + n > MAX_CHARS_PER_MESSAGE then
      flush()
    end
    cur[#cur + 1] = it.embed
    curChars = curChars + n
  end
  flush()

  -- stopka tekstowa tylko na ostatnim embedzie ostatniej wiadomości
  if opts.footerText and #messages > 0 then
    local last = messages[#messages].embeds
    last[#last].footer = { text = opts.footerText }
  end

  return messages, doc
end

return M
