# ath12k / WCN7850 (FastConnect 7800): 5 GHz lost on 6.17+ / 7.x kernels

🌐 **English:** [README.en.md](README.en.md) · **Русский:** [README.ru.md](README.ru.md)

**EN:** Qualcomm WCN7850 / FastConnect 7800 adapters lose the 5 GHz band ~1 minute
after boot on affected kernels (6.17+ / 7.x): an 802.11d regulatory update collapses the
driver's frequency range to 2.4 GHz only. `received scan start failure event` in
dmesg, 5 GHz networks gone. Upstream fix is known and reviewed but not merged yet; this repo
has a build recipe (`rebuild.sh`) for Arch/CachyOS until your distro kernel ships it.

**RU:** Wi-Fi адаптеры Qualcomm WCN7850 / FastConnect 7800 теряют диапазон 5 GHz
через ~минуту после загрузки на ядрах 6.17+ / 7.x (регрессия ath12k): regulatory-событие
11d схлопывает частотный диапазон драйвера до одних 2.4 GHz. В логе —
`received scan start failure event`, 5 GHz сети исчезают. Апстрим-фикс известен и прошёл
ревью, но ещё не влит; здесь — рецепт пересборки модуля (`rebuild.sh`) для Arch/CachyOS,
пока твой дистрибутив его не привёз.
