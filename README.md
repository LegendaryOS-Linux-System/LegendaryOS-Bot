# LegendaryOS-Bot

Bot Discord dla serwera dystrybucji Linuxa **LegendaryOS**, napisany w **Lua**
([Luvit](https://luvit.io) + [Discordia](https://github.com/SinisterRectus/Discordia)).

## Funkcje

- **Regulamin PL/EN** wysyłany automatycznie na kanał `regulamin` w kategorii **Strona Główna**
  (treść w pliku `regulamin.txt` – po edycji bot sam podmieni wiadomości przy następnym starcie)
- **Powitania i pożegnania** na kanale `powitalnia` (bez kategorii)
- **Weryfikacja** na kanale `weryfikacja` – reakcja ✅ nadaje rolę `Zweryfikowany`
- **Logi** (moderacja, wejścia/wyjścia, weryfikacje, bany z panelu, błędy) na prywatny
  kanał `mod-only` w kategorii **Admin-Only**
- **Automatyczne kary wg § 3.2 regulaminu**: 1× ostrzeżenie → upomnienie,
  2× → timeout 24h, 3× → kick, 4× i więcej → ban
- Komendy: `help`, `info`, `links`, `download`, `rules`, `faq`, `ping`, `uptime`,
  `serverinfo`, `userinfo`
- Moderacja: `kick`, `ban`, `unban`, `warn`, `warns`, `clearwarns`, `timeout`,
  `untimeout`, `clear`
- Administracja: `setup`, `setup force`, `postrules`

### Jak bot znajduje kanały

Po **nazwie** – ignoruje emoji, wielkość liter, polskie znaki i myślniki, więc
`📜┃regulamin` czy `STRONA GŁÓWNA` zostaną rozpoznane. **Brakujące kanały i kategorie
bot tworzy sam** przy starcie (lub po komendzie `!setup`):

| Kanał         | Kategoria      | Uwagi                                            |
|---------------|----------------|--------------------------------------------------|
| `regulamin`   | Strona Główna  | tylko do odczytu                                 |
| `powitalnia`  | *(brak)*       | tylko do odczytu                                 |
| `weryfikacja` | *(brak)*       | tylko do odczytu, reakcja ✅ pod wiadomością     |
| `mod-only`    | Admin-Only     | prywatny: widzi go bot, admini i `ROLE_MODERATOR`|

Istniejących kanałów bot **nie rusza** (nie zmienia im uprawnień ani miejsca).
Nazwy zmienisz w `config.lua` w sekcji `channels`. Możesz też podać ID kanałów
w `.env` (`CH_RULES`, `CH_WELCOME`, `CH_VERIFY`, `CH_LOGS`).

### Weryfikacja – ważne

Bot nadaje rolę `Zweryfikowany`, ale **to Ty decydujesz, co ta rola odblokowuje**.
Żeby weryfikacja faktycznie coś zmieniała, ustaw uprawnienia kanałów/kategorii:
`@everyone` – bez wglądu w kanały publiczne, `Zweryfikowany` – z wglądem; a kanały
`regulamin`, `powitalnia` i `weryfikacja` zostaw widoczne dla `@everyone`.
Bot celowo nie zmienia uprawnień istniejących kanałów.

## Instalacja

1. Zainstaluj Luvit i Lit: <https://luvit.io/install.html>
2. W katalogu projektu zainstaluj zależności:
   ```bash
   lit install SinisterRectus/discordia
   ```
3. Utwórz bota w [Discord Developer Portal](https://discord.com/developers/applications),
   w zakładce **Bot** włącz **Server Members Intent** i **Message Content Intent**.
4. Skopiuj `.env.example` do `.env` i uzupełnij token (reszta jest opcjonalna).
5. Uruchom:
   ```bash
   luvit main.lua
   ```

### Hosting (Wispbyte / Pterodactyl)

Panele takie jak Wispbyte uruchamiają bota poleceniem `./luvit ${LUA_FILE}`
(ustaw `LUA_FILE=main.lua`). W repozytorium jest skrypt `luvit`, który przy
pierwszym starcie sam pobiera Luvit/Lit/Luvi do `.luvit/` oraz instaluje
Discordię do `deps/`. Nie trzeba nic instalować ręcznie – wgraj wszystkie pliki
(razem z `lib/` i `regulamin.txt`) i ustaw zmienną `DISCORD_TOKEN` w panelu.
Jeśli panel zgubi bit wykonywalny pliku `luvit`, zmień komendę startową na
`sh luvit main.lua`.

### Uprawnienia bota

Najprościej nadać **Administrator**. Minimalny zestaw: *Manage Channels, Manage Roles,
Kick Members, Ban Members, Moderate Members (timeout), Manage Messages, View Channels,
Send Messages, Embed Links, Add Reactions, Read Message History*.

Rola bota musi być **wyżej** niż role `Zweryfikowany`, autorole i role osób,
które ma moderować (inaczej Discord odrzuci nadawanie ról, kicki i bany).

## Regulamin

Edytuj `regulamin.txt`. Format: `§ N — Tytuł` otwiera sekcję (osobny embed),
`N.M Tytuł` to pogrubiony punkt, `🇵🇱` / `🇬🇧` rozpoczynają wersję językową,
`---` jest ignorowane. Po restarcie bot sam zauważy zmianę i podmieni wiadomości
na kanale; natychmiast: `!postrules`.

## Pliki danych

- `warns.json` – ostrzeżenia użytkowników
- `state.json` – ID wiadomości regulaminu/weryfikacji (żeby ich nie dublować)

Oba są w `.gitignore`. Nie kasuj `state.json`, bo bot wyśle regulamin drugi raz
(stare wiadomości zostaną wtedy na kanale).

## Struktura

```
main.lua          – komendy, zdarzenia, weryfikacja, kary
config.lua        – nazwy kanałów, linki, FAQ, ustawienia
regulamin.txt     – treść regulaminu PL/EN
lib/setup.lua     – tworzenie kanałów/roli, wysyłka regulaminu i weryfikacji, logi
lib/rules.lua     – parser regulaminu -> embedy Discorda
lib/store.lua     – zapis JSON
luvit             – launcher dla hostingów
```

## Licencja

BSD 3-Clause – zobacz `LICENSE`.
