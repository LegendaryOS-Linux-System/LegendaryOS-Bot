# LegendaryOS-Bot

Bot Discord dla serwera dystrybucji Linuxa **LegendaryOS**, napisany w **Lua**
([Luvit](https://luvit.io) + [Discordia](https://github.com/SinisterRectus/Discordia)).

## Funkcje

- Powitania nowych osób + automatyczna rola
- `help`, `info`, `links`, `download`, `rules`, `faq [temat]`
- `ping`, `uptime`, `serverinfo`, `userinfo`
- Moderacja: `kick`, `ban`, `warn`, `warns`, `clearwarns`, `clear`
- Logi moderacji i wejść/wyjść na wybranym kanale
- Ostrzeżenia zapisywane w `warns.json`

## Instalacja

1. Zainstaluj Luvit i Lit: <https://luvit.io/install.html>
2. W katalogu projektu zainstaluj zależności:
   ```bash
   lit install SinisterRectus/discordia
   ```
3. Utwórz bota w [Discord Developer Portal](https://discord.com/developers/applications),
   w zakładce **Bot** włącz **Server Members Intent** i **Message Content Intent**.
4. Skopiuj `.env.example` do `.env` i uzupełnij token oraz ID kanałów/ról.
5. Edytuj `config.lua` (linki, regulamin, FAQ).
6. Uruchom:
   ```bash
   luvit main.lua
   ```

### Hosting (Wispbyte / Pterodactyl)

Panele takie jak Wispbyte uruchamiają bota poleceniem `./luvit ${LUA_FILE}`
(ustaw `LUA_FILE=main.lua`). W repozytorium jest skrypt `luvit`, który przy
pierwszym starcie sam pobiera Luvit/Lit/Luvi do `.luvit/` oraz instaluje
Discordię do `deps/`. Nie trzeba nic instalować ręcznie – wgraj wszystkie pliki
i ustaw zmienną `DISCORD_TOKEN` w panelu. Jeśli panel zgubi bit wykonywalny
pliku `luvit`, zmień komendę startową na `sh luvit main.lua`.

Zaproś bota z uprawnieniami: *Manage Roles, Kick Members, Ban Members,
Manage Messages, Send Messages, Embed Links, Read Message History*.
Rola bota musi być **wyżej** niż rola nadawana jako autorole i role osób, które ma moderować.

## Licencja

BSD 3-Clause – zobacz `LICENSE`.
