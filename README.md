# Strata + Qwen4-35B-A3B Uncensored + MTP: установка на любой ПК с NVIDIA (Windows)

Локальная модель без цензуры. Работает без интернета, бесплатно, с ускорителем MTP. Скрипт сам определяет видеокарту и память, предлагает подходящий квант, ставит движок Strata под эту карту, скачивает модель, готовит её и запускает.

## Установка одной командой

1. Поставь свежий драйвер NVIDIA: https://www.nvidia.com/drivers или через NVIDIA App.
2. Открой **PowerShell** (Пуск → напиши `PowerShell` → Enter), вставь строку **целиком** и нажми Enter:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Ramixy/strata-qwen4-uncensored-mtp/main/install-strata-qwen4.ps1 -OutFile ~\install-strata-qwen4.ps1; & ~\install-strata-qwen4.ps1"
```

3. Выбери квант (или нажми Enter, тогда возьмётся рекомендованный) и жди надписи «Готово». Большую часть времени занимает скачивание модели (20–35 ГБ). Если связь оборвётся, запусти команду ещё раз: скачивание продолжится с того же места.
4. Модель запускается ярлыком **Qwen4 Uncensored** на рабочем столе.
5. Через 20–30 минут работы закрой окно сервера и **запусти команду ещё раз**. Скрипт включит набранный профиль экспертов, и модель станет быстрее.

> Адрес репозитория в PowerShell вставлять бесполезно: это страница, а не команда.

## Какой квант выбрать

| Квант | Файл | ОЗУ | Качество |
|---|---|---|---|
| **Q4_K_M** | 33,5 ГБ | от 48 ГБ | лучшее; проверено на RTX 4060 8 ГБ: 60–70 ток/с |
| **IQ4_XS** | 30 ГБ | от 32 ГБ | почти как Q4, меньше и быстрее |
| **IQ3_XXS** | 26 ГБ | от 24 ГБ | для слабых ПК, качество чуть ниже |
| **IQ2_M** | 23,8 ГБ | от 16 ГБ | экспериментально: заметно глупее, Strata его не проверяла |

Все варианты — одна и та же модель OpenUncensored Qwen4-35B-A3B Uncensored. Q4_K_M скачивается из репозитория OpenUncensored, остальные — от bartowski. Около 11 ГБ каждого файла занимает таблица PLE, которая читается с диска. Поэтому оперативной памяти нужно меньше, чем весит файл.

**Минимум:** видеокарта NVIDIA от 4 ГБ (GTX 10xx и новее), 16 ГБ ОЗУ, около 50–65 ГБ на диске.
**Хорошо:** 8 ГБ видеопамяти и больше, 32–64 ГБ ОЗУ, SSD.
Скорость зависит в основном от объёма видеопамяти: чем больше экспертов модели в неё помещается, тем быстрее ответы.

Параметры скрипта (необязательные):

```powershell
& ~\install-strata-qwen4.ps1 -Quant IQ3_XXS -Context 65536 -Drive E: -Yes
```

| Параметр | Что делает |
|---|---|
| `-Quant` | `Q4_K_M` / `IQ4_XS` / `IQ3_XXS` / `IQ2_M`, без вопроса |
| `-Context` | контекст; по умолчанию подбирается под ОЗУ: 32K / 64K / 128K |
| `-Drive` | диск для модели; по умолчанию D:, если на нём хватает места, иначе C: |
| `-Yes` | ничего не спрашивать, брать рекомендованное |

## Подключение к чат-приложению

В конце скрипт пишет адрес сервера, имя модели и значения контекста и выходных токенов. Их нужно ввести в настройках приложения (DeepSeek Harness, Open WebUI, Cline и т.п.). **Контекстное окно в приложении должно совпадать с тем, что выбрал скрипт.** Если указать там меньше, ответы будут обрываться на первом токене.

---
## Ручной путь

### 1. Что нужно

| | Минимум | Как у тебя сейчас |
|---|---|---|
| Видеокарта | NVIDIA с 8 ГБ, свежий драйвер (CUDA 13) | RTX 4060 8 ГБ |
| ОЗУ | 48 ГБ | 64 ГБ |
| Диск | ~65 ГБ свободно, лучше SSD | D: |
| ОС | Windows 10/11 x64 | Windows 11 |

Что будет занимать место на диске:
- исходный GGUF: 33,5 ГБ;
- «ствол» (trunk) модели: 21,9 ГБ;
- pack: 0,8 ГБ;
- MTP: около 3,5 ГБ, включая промежуточные файлы.

Исходный GGUF **удалять нельзя**: сервер читает из него таблицу PLE.

### 2. Strata Terminal

```powershell
irm -TimeoutSec 120 https://github.com/Niko1221/Strata/releases/latest/download/install.ps1 | iex
```

Права администратора не нужны. Потом открой **новое** окно PowerShell и проверь:

```powershell
strata --version
strata doctor
```

### 3. Движок (engine)

```powershell
strata update
Get-ChildItem "$env:LOCALAPPDATA\Strata\components\shapes\q4_lite\engine" -Recurse -Filter strata.exe
```

Нужна папка вида `...\q4_lite\engine\<версия>-windows-x86_64-cuda-cuda13\strata.exe`.

Если после `strata update` её нет, запусти `strata launch` и выбери Qwen4-35B-A3B. Launch скачает движок под твою карту. Официальную модель качать не обязательно: дождись, пока скачается движок, и выйди клавишей `q`.

### 4. Переменные для всех команд ниже

```powershell
$R    = "$env:LOCALAPPDATA\Strata\terminal\current"
$PY   = "$R\python\python.exe"
$SRCD = "D:\ModelsQwen\OpenUncensored\Qwen4-35B-A3B-Uncensored-GGUF"
$SRC  = "$SRCD\Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf"
$W    = "D:\ModelsStrata\custom-qwen4-uncensored"
$env:PYTHONUTF8 = "1"
New-Item -ItemType Directory -Force $SRCD, $W | Out-Null
```

### 5. Скачать модель

Репозиторий: **huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF**. Нужен только `Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf` (33,5 ГБ).

```powershell
curl.exe -L --fail --retry 5 -C - -o "$SRC" "https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/main/Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf"
```

`-C -` докачивает файл после обрыва связи. Можно скачать и через LM Studio или браузер, главное, чтобы файл оказался по пути `$SRC`.

> Q6_K (47,5 ГБ) и Q8_0 (55 ГБ) тоже есть, но для 8 ГБ видеопамяти и 64 ГБ ОЗУ оптимален Q4_K_M.

### 6. Подготовка модели для Strata

**6.1. Ствол из 40 слоёв.** В GGUF 41 блок: 40 слоёв модели и встроенный MTP. Strata нужен только ствол:

```powershell
& $PY "$R\tools\qwen4_split_gguf.py" --gguf $SRC --out "$W\Qwen4-Uncensored-Q4_K_M-trunk40.gguf"
```

**6.2. Pack: плотные веса и токенизатор.**

```powershell
& $PY "$R\tools\iq_pack.py" --gguf "$W\Qwen4-Uncensored-Q4_K_M-trunk40.gguf" --out "$W\pack" --compat-bf16
```

После этого в `$W\pack` должны появиться `dense.bin`, `index.txt`, `native_experts.txt` и папка `tokenizer\`.

### 7. MTP (черновой слой, ускоряет ответы)

MTP предлагает несколько токенов наперёд, а основная модель их проверяет. Ответы от этого **не меняются**, меняется только скорость.

**Вариант А, проверенный: так собрано у тебя сейчас.** Скачиваются только 31 MTP-тензор (1,72 ГБ) из официального чекпойнта, хеши проверяются:

```powershell
$Q = "https://huggingface.co/Qwen/Qwen4-35B-A3B/resolve/849378c8db0d4537b7c6731738147378729d8920/"
& $PY "$R\tools\mtp_fetch.py" fetch  --out "$W\mtp-bf16" --repo $Q
& $PY "$R\tools\mtp_fetch.py" verify --out "$W\mtp-bf16"
& $PY "$R\tools\mtp_pack.py" --src "$W\mtp-bf16" --experts q8_0 --out "$W\mtp-bf16\mtp-q8_0.gguf"
& $PY "$R\tools\mtp_rt.py"   --gguf "$W\mtp-bf16\mtp-q8_0.gguf" --out "$W\mtp-rt"
```

**Вариант Б, экспериментальный.** В том же uncensored-репозитории лежит готовый MTP `mtp-Qwen4-35B-A3B-Uncensored-Q8_0.gguf` (1,88 ГБ):

```powershell
curl.exe -L --fail -C - -o "$W\mtp-uncensored-Q8_0.gguf" "https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF/resolve/main/mtp-Qwen4-35B-A3B-Uncensored-Q8_0.gguf"
& $PY "$R\tools\mtp_qwen4_rt.py" --gguf "$W\mtp-uncensored-Q8_0.gguf" --out "$W\mtp-rt-uncensored"
```

Он обучен вместе с uncensored-моделью и может угадывать чуть лучше, но на этом ПК его не проверяли. Если сервер с ним не стартует или в логе `drafts accepted` стабильно меньше 30%, вернись к варианту А.

### 8. Конфиг, запуск, профиль экспертов

**8.1. Конфиг** `$W\strata-mtp.json`. Подставь свои пути, а `<движок>` замени на папку из шага 3:

```json
{
  "exe": "C:\\Users\\<ты>\\AppData\\Local\\Strata\\components\\shapes\\q4_lite\\engine\\<движок>\\strata.exe",
  "args": [
    "--pack", "D:\\ModelsStrata\\custom-qwen4-uncensored\\pack",
    "--native", "D:\\ModelsStrata\\custom-qwen4-uncensored\\Qwen4-Uncensored-Q4_K_M-trunk40.gguf",
    "--native-dense-gguf", "D:\\ModelsStrata\\custom-qwen4-uncensored\\Qwen4-Uncensored-Q4_K_M-trunk40.gguf",
    "--ple-gguf", "D:\\ModelsQwen\\OpenUncensored\\Qwen4-35B-A3B-Uncensored-GGUF\\Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf",
    "--expert-profile-save", "D:\\ModelsStrata\\custom-qwen4-uncensored\\expert-profile-40x256.bin",
    "--expert-cache", "auto",
    "--prefill", "4096",
    "--vram-reserve-mib", "1024",
    "--kv", "int8",
    "--max-context", "131072",
    "--mtp", "D:\\ModelsStrata\\custom-qwen4-uncensored\\mtp-rt",
    "--spec", "3",
    "--spec-min-p", "0.5",
    "--kv-resident", "16384"
  ],
  "cwd": "C:\\Users\\<ты>\\AppData\\Local\\Strata\\terminal\\current",
  "tokenizer": "D:\\ModelsStrata\\custom-qwen4-uncensored\\pack\\tokenizer",
  "model_name": "qwen4-35b-a3b-ud-q4_k_xl",
  "arch": "qwen4exp_q4_lite",
  "log": "D:\\ModelsStrata\\custom-qwen4-uncensored\\engine.log",
  "lib_dirs": ["C:\\Users\\<ты>\\AppData\\Local\\Strata\\components\\shapes\\q4_lite\\engine\\<движок>"],
  "port": 8080,
  "host": "127.0.0.1",
  "effort": "off",
  "thinking": "off",
  "open_browser": false
}
```

Что означают флаги:

| Флаг | Значение |
|---|---|
| `--max-context` | Сколько токенов помещается в диалог. 131072 подходит для 8 ГБ видеопамяти и 64 ГБ ОЗУ. Модель обучена на 262144: так можно, но понадобится больше ОЗУ и ответы будут медленнее |
| `--kv int8` | Формат памяти диалога. `q4_0` занимает вдвое меньше, но точность чуть хуже |
| `--kv-resident 16384` | Сколько последних токенов диалога держать в видеопамяти, остальное лежит в ОЗУ |
| `--mtp`, `--spec 3` | Включает MTP; модель угадывает по 3 токена наперёд |
| `--spec-min-p 0.5` | Отбрасывает неуверенные догадки |
| `--expert-cache auto` | Самые нужные эксперты держатся в видеопамяти |
| `--vram-reserve-mib 1024` | Оставляет 1 ГБ видеопамяти свободным для Windows и браузера |

**8.2. Ярлык запуска** `$W\start-qwen4-mtp.bat`:

```bat
@echo off
title Strata Qwen4 Uncensored MTP
set PYTHONUTF8=1
cd /d "%LOCALAPPDATA%\Strata\terminal\current"
"python\python.exe" "serve\server.py" --engine strata --config "D:\ModelsStrata\custom-qwen4-uncensored\strata-mtp.json" --port 8080
if errorlevel 1 pause
```

**8.3. Профиль экспертов.** Первые запуски идут с `--expert-profile-save`: сервер запоминает, каких экспертов модель зовёт чаще. Поработай 10–20 минут и закрой сервер. Потом замени в конфиге `--expert-profile-save` на `--expert-profile`, путь к файлу оставь тот же.

### 9. Проверка

```powershell
irm http://127.0.0.1:8080/health
irm http://127.0.0.1:8080/v1/status | Select-Object -Expand last_timings
```

Признаки, что всё работает:
- `/health` показывает `loaded: true`;
- в `last_timings` `draft_n_accepted > 0`, значит, MTP работает;
- в логе (`engine.log`) в строке `drafts accepted N of M` принято примерно 50–70%.

---

## Настройка чат-приложения (обязательно)

| Поле | Значение |
|---|---|
| Адрес (Base URL) | `http://127.0.0.1:8080/v1` (OpenAI); `http://127.0.0.1:8080` для Anthropic `/v1/messages` |
| Модель | `qwen4-35b-a3b-ud-q4_k_xl` |
| API-ключ | не нужен (если поле обязательное, впиши любой текст) |
| **Контекстное окно** | **ровно как `--max-context`** (131072 или 262144) |
| Максимум выходных токенов | 32768 |
| Поиск / веб-поиск | выключи или выбери источник без ключа. **Не DeepSeek**, если у тебя нет его ключа |

---

## Если что-то не так

| Что видишь | Причина и что делать |
|---|---|
| «Достигнут предел выходных токенов», ответ из 1 токена (`<tool_call>`, `X`) | В приложении контекстное окно меньше, чем у сервера (например, 32768). Поставь как `--max-context` и начни новый чат |
| `/compact` пишет «could not produce a useful summary» | Та же причина: на пересказ не осталось места. Новый чат |
| `DeepSeek API error (HTTP 401)` | В приложении поиск настроен через DeepSeek без ключа. Смени источник поиска или выключи поиск |
| Сервер падает на старте, нехватка VRAM | Увеличь `--vram-reserve-mib` до 1536 или уменьши `--kv-resident` до 8192 |
| Нехватка ОЗУ, всё тормозит | Уменьши `--max-context` (65536) или поставь `--kv q4_0`; закрой браузер |
| `drafts accepted 0` | MTP не тот или битый: перепроверь `mtp_fetch.py verify`, пересобери `mtp-rt` |
| Очень медленно (~5 ток/с) | Скачался движок CUDA 12 вместо CUDA 13: обнови драйвер и выполни `strata update` |

---

## Промпт для ИИ-агента (Claude Code и подобные)

Скопируй целиком. Пути в первых строках поменяй, если нужно.

```text
Разверни на этом Windows-ПК с NVIDIA локальный LLM-сервер Strata с моделью Qwen4-35B-A3B Uncensored
(GGUF Q4_K_M) и MTP-ускорением. API на 127.0.0.1:8080 (OpenAI /v1/chat/completions и Anthropic /v1/messages).

Пути:
- Модель:        D:\ModelsQwen\OpenUncensored\Qwen4-35B-A3B-Uncensored-GGUF\Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf
- Рабочая папка: D:\ModelsStrata\custom-qwen4-uncensored
- Strata:        %LOCALAPPDATA%\Strata\terminal\current (python\python.exe, tools\, serve\server.py)

Правила: перед каждым скачиванием назови файл, источник и размер и дождись моего «да».
Не вводи за меня ключи и пароли. Ничего не удаляй без вопроса. Перед первым запуском
каждого tools\*.py прочитай его --help. Если шаг падает, покажи ошибку и предложи исправление,
а не обходи его молча. Работай идемпотентно: готовые файлы пропускай.

Шаги:
0. Проверь nvidia-smi (драйвер с CUDA 13), ОЗУ (>=48 ГБ), свободное место на диске рабочей папки (>=65 ГБ).
1. Если Strata Terminal нет: irm -TimeoutSec 120 https://github.com/Niko1221/Strata/releases/latest/download/install.ps1 | iex
   Затем strata doctor.
2. Движок: strata update; найди strata.exe в %LOCALAPPDATA%\Strata\components\shapes\q4_lite\engine\*cuda*\.
   Если его нет, попроси меня один раз пройти strata launch с Qwen4-35B-A3B до загрузки движка.
3. Скачай Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf (33,5 ГБ) из huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF
   через curl.exe -L --fail --retry 5 -C - (в фоне, с докачкой).
4. tools\qwen4_split_gguf.py --gguf <модель> --out <рабочая>\Qwen4-Uncensored-Q4_K_M-trunk40.gguf
5. tools\iq_pack.py --gguf <trunk40> --out <рабочая>\pack --compat-bf16  (проверь, что есть pack\tokenizer\vocab.json)
6. MTP:
   tools\mtp_fetch.py fetch --out <рабочая>\mtp-bf16 --repo https://huggingface.co/Qwen/Qwen4-35B-A3B/resolve/849378c8db0d4537b7c6731738147378729d8920/
   tools\mtp_fetch.py verify --out <рабочая>\mtp-bf16
   tools\mtp_pack.py --src <рабочая>\mtp-bf16 --experts q8_0 --out <рабочая>\mtp-bf16\mtp-q8_0.gguf
   tools\mtp_rt.py --gguf <рабочая>\mtp-bf16\mtp-q8_0.gguf --out <рабочая>\mtp-rt
7. Создай <рабочая>\strata-mtp.json (UTF-8 без BOM):
   exe=<strata.exe>, lib_dirs=[<папка движка>], cwd=<Strata terminal current>, tokenizer=<рабочая>\pack\tokenizer,
   model_name=qwen4-35b-a3b-ud-q4_k_xl, arch=qwen4exp_q4_lite, log=<рабочая>\engine.log, port=8080, host=127.0.0.1,
   effort=off, thinking=off, open_browser=false, args:
   --pack <pack> --native <trunk40> --native-dense-gguf <trunk40> --ple-gguf <исходный GGUF>
   --expert-profile-save <рабочая>\expert-profile-40x256.bin --expert-cache auto --prefill 4096 --vram-reserve-mib 1024
   --kv int8 --max-context 131072 --mtp <рабочая>\mtp-rt --spec 3 --spec-min-p 0.5 --kv-resident 16384
8. Создай <рабочая>\start-qwen4-mtp.bat:
   set PYTHONUTF8=1; cd /d в Strata terminal current; python\python.exe serve\server.py --engine strata --config <json> --port 8080
   Запусти сервер в фоне и дождись /health loaded=true.
9. Проверь: обычный запрос в /v1/chat/completions; запрос с инструментом в /v1/messages (должен прийти tool_use);
   в /v1/status.last_timings draft_n_accepted > 0.
10. Скажи мне, что поставить в чат-приложении: адрес http://127.0.0.1:8080/v1, модель qwen4-35b-a3b-ud-q4_k_xl,
    контекстное окно = 131072 (как --max-context), максимум выходных токенов 32768, поиск не через DeepSeek.
11. Напомни: после 10–20 минут работы заменить --expert-profile-save на --expert-profile в конфиге.
```
