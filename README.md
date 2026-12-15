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

Zaproś bota z uprawnieniami: *Manage Roles, Kick Members, Ban Members,
Manage Messages, Send Messages, Embed Links, Read Message History*.
Rola bota musi być **wyżej** niż rola nadawana jako autorole i role osób, które ma moderować.

## Licencja

BSD 3-Clause – zobacz `LICENSE`.
