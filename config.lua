local function env(name, default)
  local v = os.getenv(name)
  if v == nil or v == "" then return default end
  return v
end

local function envBool(name, default)
  local v = os.getenv(name)
  if v == nil or v == "" then return default end
  v = v:lower()
  return v == "1" or v == "true" or v == "yes" or v == "tak"
end

return {
  -- Prefiks komend tekstowych, np. !help
  prefix = env("BOT_PREFIX", "!"),

  -- Nazwa dystrybucji i linki
  distro = {
    name     = "LegendaryOS",
    tagline  = "Dystrybucja Linuxa stworzona przez społeczność. / A Linux distro built by the community.",
    slogan   = "Build. Game. Create.",
    website  = env("LOS_WEBSITE",  "https://legendaryos-linux-system.github.io/website/"),
    github   = env("LOS_GITHUB",   "https://github.com/LegendaryOS-Linux-System"),
    docs     = env("LOS_DOCS",     "https://legendaryos-linux-system.github.io/website/"),
    download = env("LOS_DOWNLOAD", "https://legendaryos-linux-system.github.io/website/"),
    color    = 0x7B2FF7, -- kolor embedów
  },

  -----------------------------------------------------------------------
  -- Kanały
  --
  -- Bot szuka kanału po NAZWIE (ignoruje emoji, wielkość liter, polskie
  -- znaki, myślniki i spacje – "📜┃regulamin" też zostanie znaleziony).
  -- Brakujące kanały/kategorie tworzy sam przy starcie (komenda !setup
  -- robi to samo na żądanie).
  --
  -- Zamiast nazw możesz podać ID kanału w zmiennych środowiskowych
  -- CH_RULES / CH_WELCOME / CH_VERIFY / CH_LOGS – ID ma pierwszeństwo.
  --
  --   name     = nazwa kanału
  --   category = nazwa kategorii (nil = kanał bez kategorii)
  --   private  = tylko dla administracji (jeśli bot tworzy kategorię/kanał)
  --   readonly = zwykli użytkownicy nie mogą pisać (jeśli bot tworzy kanał)
  -----------------------------------------------------------------------
  channels = {
    rules   = { id = env("CH_RULES",   nil), name = "regulamin",   category = "Strona Główna", readonly = true },
    welcome = { id = env("CH_WELCOME", nil), name = "powitalnia",  category = nil,             readonly = true },
    verify  = { id = env("CH_VERIFY",  nil), name = "weryfikacja", category = nil,             readonly = true },
    logs    = { id = env("CH_LOGS",    nil), name = "mod-only",    category = "Admin-Only",    private  = true },
  },

  -- Plik z treścią regulaminu (edytuj go – bot sam zaktualizuje wiadomości)
  rulesFile = "regulamin.txt",

  -- Automatycznie twórz brakujące kanały/kategorie/rolę przy starcie bota
  autoSetup = envBool("AUTO_SETUP", true),

  -- Ogranicz bota do jednego serwera (opcjonalnie, ID serwera)
  guildId = env("GUILD_ID", nil),

  -----------------------------------------------------------------------
  -- Role
  -----------------------------------------------------------------------
  roles = {
    autorole  = env("ROLE_AUTO",      nil), -- nadawana każdemu nowemu członkowi (opcjonalnie)
    moderator = env("ROLE_MODERATOR", nil), -- rola, która może używać komend moderacyjnych i widzi Admin-Only
  },

  -----------------------------------------------------------------------
  -- Weryfikacja (reakcja pod wiadomością na kanale weryfikacja)
  -----------------------------------------------------------------------
  verification = {
    enabled   = envBool("VERIFY_ENABLED", true),
    roleId    = env("ROLE_VERIFIED", nil),  -- ID roli (opcjonalnie)
    roleName  = "Zweryfikowany",            -- jeśli brak ID: bot znajdzie/utworzy rolę o tej nazwie
    roleColor = 0x2ECC71,
    emoji     = "✅",
  },

  -----------------------------------------------------------------------
  -- Automatyczne kary wg regulaminu § 3.2
  --   1× ostrzeżenie → upomnienie
  --   2× ostrzeżenie → timeout (24h)
  --   3× ostrzeżenie → kick
  --   4× i więcej    → ban
  -----------------------------------------------------------------------
  autoPunish = {
    enabled        = envBool("AUTO_PUNISH", true),
    timeoutSeconds = 24 * 60 * 60,
  },

  -- Status bota
  status = "LegendaryOS | !help",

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
      text  = "Opisz problem, podaj wersję LegendaryOS, sprzęt (GPU, CPU) oraz odpowiednie logi (`journalctl -b -p err`). Im więcej szczegółów, tym szybsza pomoc. (Zob. regulamin § 2.2)",
    },
    logs = {
      title = "Jak zebrać logi?",
      text  = "`journalctl -b -p err` – błędy z bieżącego uruchomienia\n`dmesg | tail -50` – komunikaty jądra\n`inxi -Fxz` – informacje o sprzęcie (jeśli zainstalowane)",
    },
  },
}
