local function env(name, default)
  local v = os.getenv(name)
  if v == nil or v == "" then return default end
  return v
end

return {
  -- Prefiks komend tekstowych, np. !help
  prefix = env("BOT_PREFIX", "!"),

  -- Nazwa dystrybucji i linki (ZMIEŃ na prawdziwe!)
  distro = {
    name        = "LegendaryOS",
    tagline     = "Dystrybucja Linuxa stworzona przez społeczność.",
    website     = env("LOS_WEBSITE",  "https://example.com"),
    github      = env("LOS_GITHUB",   "https://github.com/LegendaryOS-Linux-System"),
    docs        = env("LOS_DOCS",     "https://example.com/docs"),
    download    = env("LOS_DOWNLOAD", "https://example.com/download"),
    color       = 0x7B2FF7, -- kolor embedów
  },

  -- Kanały (ID jako string)
  channels = {
    welcome = env("CH_WELCOME", nil), -- powitania nowych osób
    logs    = env("CH_LOGS",    nil), -- logi moderacji
    rules   = env("CH_RULES",   nil), -- kanał z regulaminem (tylko wzmianka w powitaniu)
  },

  -- Role (ID jako string)
  roles = {
    autorole  = env("ROLE_AUTO",      nil), -- nadawana każdemu nowemu członkowi
    moderator = env("ROLE_MODERATOR", nil), -- opcjonalnie: rola, która może używać komend moderacyjnych
  },

  -- Status bota
  status = "LegendaryOS | !help",

  -- Regulamin serwera (edytuj do woli)
  rules = {
    "Szanuj innych użytkowników – zero wyzwisk i hejtu.",
    "Pisz na właściwych kanałach, bez spamu i floodu.",
    "Zakaz reklam i linków zapraszających bez zgody administracji.",
    "Zakaz piractwa i dzielenia się nielegalnym oprogramowaniem.",
    "Pytając o pomoc, podaj wersję systemu, logi i opis problemu.",
    "Słuchaj decyzji moderatorów.",
  },

  -- FAQ: !faq <klucz>
  faq = {
    install = {
      title = "Jak zainstalować LegendaryOS?",
      text  = "1. Pobierz obraz ISO ze strony projektu.\n2. Nagraj go na pendrive (Ventoy / dd / Balena Etcher).\n3. Uruchom komputer z USB i postępuj zgodnie z instalatorem.",
    },
    update = {
      title = "Jak zaktualizować system?",
      text  = "Użyj menedżera pakietów swojej dystrybucji w terminalu (aktualizacja systemu) i zrestartuj komputer. Szczegóły znajdziesz w dokumentacji.",
    },
    help = {
      title = "Jak poprosić o pomoc?",
      text  = "Opisz problem, podaj wersję systemu (`uname -a`), sprzęt oraz odpowiednie logi (`journalctl -b -p err`). Im więcej szczegółów, tym szybsza pomoc.",
    },
    logs = {
      title = "Jak zebrać logi?",
      text  = "`journalctl -b -p err` – błędy z bieżącego uruchomienia\n`dmesg | tail -50` – komunikaty jądra\n`inxi -Fxz` – informacje o sprzęcie (jeśli zainstalowane)",
    },
  },
}
