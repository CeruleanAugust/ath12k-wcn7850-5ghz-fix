**English version: [README.en.md](README.en.md)**

# ath12k / WCN7850 (FastConnect 7800): 5 GHz исчезает на ядрах 6.17+ / 7.x

**TL;DR (EN):** On kernels 6.17 and newer (regression introduced by `0d777aa2ca77` and friends),
Qualcomm WCN7850 / NCM8x5 adapters lose the 5 GHz band ~1 minute after boot: firmware
reports its regulatory domain (11d), the driver collapses its frequency range to
2402–2482 MHz, and all 5 GHz channels are dropped from the channel list pushed to
firmware. Symptoms: `received scan start failure event` in dmesg, 5 GHz networks
disappear from scans. Upstream fix exists (see below) but hasn't reached all distro
kernels yet. This repo carries the patched-module build recipe for Arch / CachyOS.

---

## Симптомы

```
kernel: ath12k_wifi7_pci 0000:0b:00.0: received scan start failure event   # повторяется
```

- В сканах видны только 2.4 GHz сети.
- 5 GHz сети видны только первую минуту после загрузки драйвера (или после
  `modprobe -r ath12k_wifi7 ath12k && modprobe ath12k_wifi7`), потом исчезают.
- Явный скан по 5 GHz каналам возвращает пусто, 2.4 GHz скан работает:

```bash
iw dev wlan0 scan freq 5180 5200 5220 5240 | grep -c '^BSS'   # 0
iw dev wlan0 scan freq 2412 2437 2462       | grep -c '^BSS'  # >0
```

## Корень проблемы

`ath12k_regd_update()` вычисляет `ar->freq_range` — диапазон частот, который драйвер
отправляет прошивке вместе со списком каналов. После 11d-события (прошивка сообщает
драйверу regulatory-домен страны, ~7–60 с после загрузки):

1. `reg_freq_{2,5,6}ghz` хранятся в `struct ath12k_base` (на устройство), хотя это
   свойства конкретного радио — их затирают события других радио.
2. 5 GHz ветка пропускается, если радио поддерживает 6 GHz (`ar->supports_6ghz` как
   «прокси»). Для single-pdev устройств (WCN7850: одно радио на 2.4/5/6 GHz) это ложь.

Итог для доменов без 6 GHz правил (BY, EG, CN…): `freq_range` схлопывается в
`2402-2482 MHz`, прошивка перестаёт сканировать 5 GHz, скан-запросы с 5 GHz
отвергаются (`WMI_SCAN_REASON_INTERNAL_FAILURE`).

Затронутые версии: ядра с `0d777aa2ca77` («fix mac pdev frequency range update») —
т.е. ~6.17+ / 7.x (A/B-подтверждения: 6.14 работает, 6.17 и 7.0 — нет).

## Апстрим

- Патч с исправлением: **`wifi: ath12k: fix lost 5 GHz range by tracking reg ranges per radio`**
  (Ahmed Essam, 2026-10-27, `Cc: stable@vger.kernel.org`, Reviewed-by Qualcomm) —
  <https://lore.kernel.org/all/20261027015919.277156-1-mrmrmidoessam@gmail.com/>
- Оригинальный репорт и более простая версия патча:
  <https://lore.kernel.org/all/20260715065218.41232-1-gsh20040816@gmail.com/>
- Дубль-багрепорты: <https://bugzilla.kernel.org/show_bug.cgi?id=220431> (старая
  итерация), <https://bugs.launchpad.net/bugs/2162643>

Когда патч доедет до стабильных ядер и ваших дистрибутивных пакетов — удалите
настроенный ниже override и проблема исчезнет сама.

### Статус апстрима (проверено 2026-12-01)

- Патч **прошёл ревью Qualcomm, но пока не влит**: его нет ни в `torvalds/linux`, ни в
  maintainer-деревьях wireless/ath — то есть ни в одном релизном ядре и ни в одном
  дистрибутивном пакете. Поиск по GitHub находит только архив рассылки
  (`lore-kernel-org-archives/*`), т.е. обсуждение, а не код. После мержа его стоит ждать
  в `-rc`/stable в течение нескольких недель — до этого момента обходной путь ниже единственный.
- Важно при чтении чужих багрепортов: в Launchpad 2162643 описан *тот же симптом*, но там
  причина — старый firmware-блок WCN7850 (`HMT.1.1.c5`, 2025-05-17) в Ubuntu 24.04. Это другой
  случай. Если у тебя уже `HMT.1.1.c7-00108` (сборка 2026-03-06) — см. `fw_build_id` в
  `journalctl -k` — а 5 GHz всё равно умирает через минуту после загрузки драйвера, обновление
  прошивки не поможет: это регрессия ядра, которую лечит патч выше.

## Обходной путь: патченный модуль (Arch / CachyOS)

Скрипт `rebuild.sh` в этом репозитории:

1. скачивает исходники ядра вашей версии с kernel.org;
2. накладывает `fix-5ghz.patch` (копия апстрим-патча, `fix-5ghz.patch` в этом репо)
   на `drivers/net/wireless/ath/ath12k/`;
3. собирает `ath12k.ko` и `ath12k_wifi7.ko` против заголовков вашего дистрибутивного
   ядра (важно: компилировать тем же компилятором, что и ядро — для CachyOS это
   `CC=clang LD=ld.lld`, версия clang должна совпасть с `CONFIG_CC_VERSION_TEXT`);
4. кладёт их в `/usr/lib/modules/<ver>/updates/` — этот каталог имеет приоритет над
   `kernel/...` (внимание: в arch-сборке `kmod` builtin path = только `updates`,
   каталог `extra/` игнорируется);
5. `depmod -a`, после чего `modprobe` подхватит патченную версию.

```bash
git clone https://github.com/CeruleanAugust/ath12k-wcn7850-5ghz-fix && cd ath12k-wcn7850-5ghz-fix
sudo ./rebuild.sh
# затем перезагрузка либо:
sudo modprobe -r ath12k_wifi7 ath12k && sudo modprobe ath12k_wifi7
```

Проверка:

```bash
iw dev wlan0 scan freq 5180 5200 5220 5240 | grep -c '^BSS'   # должно быть >0
journalctl -k --since "-2 min" | grep 'scan start failure'    # должно быть пусто
```

Как посмотреть реальные решения драйвера по частотному диапазону (нужен `CONFIG_ATH12K_DEBUG`,
после `modprobe ath12k`):

```bash
sudo sh -c 'echo 0x10 > /sys/module/ath12k/parameters/debug_mask'   # ATH12K_DBG_MAC
journalctl -k -f | grep 'freq limit updated'
# обычно после 11d: 2402->2482 МГц *и* 2402->5710 МГц (BY) / 2402->5330 МГц (EG)
# сломано: только 2402->2482 МГц
```

### Важно

- Override живёт **на конкретную версию ядра**. После каждого обновления ядра
  пересобирайте (`sudo ./rebuild.sh`), либо проверяйте, не приехал ли фикс апстримом.
- Откат: удалить `updates/ath12k.ko` и `updates/ath12k_wifi7.ko`, `depmod -a`.
- Сопутствующие мелочи, которые помогают, но не лечат: `iw dev wlan0 set power_save off`.

## Тестировано на

| | |
|---|---|
| Железо | MSI + Foxconn TCM-CN7850 (FastConnect 7800, `17cb:1107`, subsystem `105b:e0f7`) |
| Ядро | linux-cachyos 7.3.6-3 (clang 23.1.5, LTO/Propeller) |
| Прошивка | WLAN.HMT.1.1.c7-00108 (linux-firmware 20261019) |
| Домен | BY |

Результат после фикса: полные сканы продолжают находить 5 GHz после 11d-обновления (2 из 12
в этом окружении); с `ATH12K_DBG_MAC` (`debug_mask=0x10`) диапазон после 11d — `2402->2482 МГц`
**и** `2402->5710 МГц`, вместо схлопывания в одни 2.4 GHz; подключение к 5 GHz AP работает
(канал 44, 160 МГц, HE 2x2, 576 Мбит/с); `scan start failure` — 0.

## Лицензия

Текст и скрипты — MIT. Патч ядра — GPL-2.0 (как ядро), автор патча — Ahmed Essam,
см. Signed-off в `fix-5ghz.patch`.
