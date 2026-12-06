# install-strata-qwen4.ps1
# Strata + Qwen4-35B-A3B Uncensored + MTP: установка на любой ПК с видеокартой NVIDIA (Windows).
# Запуск одной строкой (PowerShell или cmd):
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Ramixy/strata-qwen4-uncensored-mtp/main/install-strata-qwen4.ps1 -OutFile ~\install-strata-qwen4.ps1; & ~\install-strata-qwen4.ps1"
# Скрипт можно запускать повторно: готовые шаги он пропускает.

param(
    [string]$Quant   = "",   # Q4_K_M | IQ4_XS | IQ3_XXS | IQ2_M   (пусто = спросить, по умолчанию подбирается под ПК)
    [int]   $Context = 0,    # 0 = подобрать под ОЗУ; иначе 32768 / 65536 / 131072 / 262144
    [string]$Drive   = "",   # диск для моделей, например D:  (пусто = D:, если хватает места, иначе C:)
    [int]   $Port    = 8080,
    [switch]$Yes             # не задавать вопросов, брать рекомендованное
)
$ErrorActionPreference = "Stop"
$env:PYTHONUTF8 = "1"
$FEED = "https://github.com/Niko1221/Strata/releases/latest/download"

function Step($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }
function Fail($t) { Write-Host "`n$t" -ForegroundColor Red; if (-not $Yes) { Read-Host "Нажми Enter, чтобы закрыть" | Out-Null }; exit 1 }
function Run($exe, [string[]]$a) {
    Write-Host "> $(Split-Path $exe -Leaf) $($a -join ' ')" -ForegroundColor DarkGray
    & $exe @a
    if ($LASTEXITCODE -ne 0) { Fail "Шаг завершился с ошибкой (код $LASTEXITCODE). Пришли скриншот этого окна." }
}
function Get-HF($repo, $file, $dest) {
    if (Test-Path $dest) { Write-Host "уже скачан: $dest"; return }
    $url = "https://huggingface.co/$repo/resolve/main/$file"
    Write-Host "Скачиваю $file (докачивается после обрыва; можно закрыть и запустить скрипт снова)..."
    & curl.exe -L --fail --retry 10 --retry-delay 5 -C - -o "$dest.part" $url
    if ($LASTEXITCODE -ne 0) { Fail "Не удалось скачать $url. Проверь интернет и запусти скрипт снова: закачка продолжится." }
    Move-Item "$dest.part" $dest
}

# ---------------------------------------------------------------- кванты
# Все - одна и та же модель OpenUncensored Qwen4-35B-A3B Uncensored. Размер файла включает таблицу PLE (~11 ГБ),
# которая читается с диска; в ОЗУ нужна в основном остальная часть ("ствол").
$QUANTS = [ordered]@{
    "Q4_K_M"  = @{ repo = "OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF";          file = "Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf";                gb = 33.5; ram = 48; note = "лучшее качество; проверено" }
    "IQ4_XS"  = @{ repo = "bartowski/OpenUncensored_Qwen4-35B-A3B-Uncensored-GGUF"; file = "OpenUncensored_Qwen4-35B-A3B-Uncensored-IQ4_XS.gguf";  gb = 30.0; ram = 32; note = "почти как Q4, меньше и быстрее" }
    "IQ3_XXS" = @{ repo = "bartowski/OpenUncensored_Qwen4-35B-A3B-Uncensored-GGUF"; file = "OpenUncensored_Qwen4-35B-A3B-Uncensored-IQ3_XXS.gguf"; gb = 26.0; ram = 24; note = "для слабых ПК, качество чуть ниже" }
    "IQ2_M"   = @{ repo = "bartowski/OpenUncensored_Qwen4-35B-A3B-Uncensored-GGUF"; file = "OpenUncensored_Qwen4-35B-A3B-Uncensored-IQ2_M.gguf";   gb = 23.8; ram = 16; note = "экспериментально: заметно глупее, Strata его не проверяла" }
}

# ---------------------------------------------------------------- 0. проверка ПК
Step "0. Проверка компьютера"
$cards = (Get-CimInstance Win32_VideoController | ForEach-Object Name) -join ", "
Write-Host "Видеокарты: $cards"
if ($cards -notmatch 'NVIDIA') { Fail "Не найдена видеокарта NVIDIA (есть: $cards). Эта сборка работает только на NVIDIA.`nЕсли NVIDIA стоит, но её нет в списке - поставь драйвер: https://www.nvidia.com/drivers" }
$smi = @((Get-Command nvidia-smi -ErrorAction SilentlyContinue).Source, "$env:SystemRoot\System32\nvidia-smi.exe",
         "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $smi) { Fail "Видеокарта NVIDIA есть, но драйвер не установлен или очень старый.`nПоставь свежий драйвер (https://www.nvidia.com/drivers или NVIDIA App), перезагрузи ПК и запусти команду снова." }
$g = (& $smi --query-gpu=name,memory.total,driver_version --format=csv,noheader,nounits | Select-Object -First 1).Split(',') | ForEach-Object Trim
$gpuName = $g[0]; $vramGB = [math]::Round([double]$g[1] / 1024, 1); $driver = $g[2]
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
Write-Host "GPU: $gpuName, $vramGB ГБ, драйвер $driver"
Write-Host "ОЗУ: $ramGB ГБ"
if ($ramGB -lt 16) { Fail "Оперативной памяти $ramGB ГБ - этой модели нужно минимум 16 ГБ (лучше 32-64)." }
if ($vramGB -lt 4) { Fail "Видеопамяти $vramGB ГБ - нужно минимум 4 ГБ." }

# ---------------------------------------------------------------- выбор кванта
$rec = if ($ramGB -ge 48) { "Q4_K_M" } elseif ($ramGB -ge 32) { "IQ4_XS" } elseif ($ramGB -ge 24) { "IQ3_XXS" } else { "IQ2_M" }
if (-not $Quant) {
    Write-Host "`nКакой квант ставить (меньше - быстрее и легче, но глупее):" -ForegroundColor Cyan
    $i = 1; $keys = @($QUANTS.Keys)
    foreach ($k in $keys) {
        $q = $QUANTS[$k]; $mark = if ($k -eq $rec) { "  <- рекомендую для этого ПК" } else { "" }
        Write-Host ("  {0}) {1,-8} {2,5} ГБ, ОЗУ от {3} ГБ - {4}{5}" -f $i, $k, $q.gb, $q.ram, $q.note, $mark); $i++
    }
    if ($Yes) { $Quant = $rec } else {
        $ans = Read-Host "Номер (Enter = $rec)"
        $Quant = if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $keys.Count) { $keys[[int]$ans - 1] } else { $rec }
    }
}
$Quant = $Quant.ToUpper()
if (-not $QUANTS.Contains($Quant)) { Fail "Неизвестный квант '$Quant'. Можно: $(@($QUANTS.Keys) -join ', ')" }
$Q = $QUANTS[$Quant]
if ($ramGB -lt $Q.ram) { Write-Warning "Для $Quant желательно от $($Q.ram) ГБ ОЗУ, у тебя $ramGB ГБ: будет работать медленно." }
if ($Context -le 0) { $Context = if ($ramGB -ge 48) { 131072 } elseif ($ramGB -ge 32) { 65536 } else { 32768 } }
Write-Host "Квант: $Quant, контекст: $Context" -ForegroundColor Green

# ---------------------------------------------------------------- диск
$needGB = [math]::Ceiling($Q.gb * 1.75 + 6)   # исходник + ствол + pack + MTP
if (-not $Drive) {
    $d = Get-PSDrive D -ErrorAction SilentlyContinue
    $Drive = if ($d -and $d.Free -gt ($needGB * 1GB)) { "D:" } else { "C:" }
}
$Drive = $Drive.TrimEnd('\').TrimEnd(':') + ":"
$free = [math]::Round((Get-PSDrive $Drive.TrimEnd(':')).Free / 1GB)
Write-Host "Диск $Drive : свободно $free ГБ, нужно ~$needGB ГБ"
if ($free -lt $needGB) { Fail "Не хватает места на $Drive. Освободи место или запусти с другим диском:  ... -Drive E:" }
$ModelsDir = "$Drive\ModelsQwen\$($Q.repo -replace '/', '\')"
$WorkDir   = "$Drive\ModelsStrata\qwen4-uncensored-$($Quant.ToLower())"
New-Item -ItemType Directory -Force $ModelsDir, $WorkDir | Out-Null

# ---------------------------------------------------------------- 1. Strata Terminal
Step "1. Strata Terminal"
$R = "$env:LOCALAPPDATA\Strata\terminal\current"
if (-not (Test-Path "$R\python\python.exe")) {
    Write-Host "Ставлю Strata Terminal..."
    Invoke-Expression (Invoke-RestMethod -TimeoutSec 120 "$FEED/install.ps1")
}
$PY = "$R\python\python.exe"
if (-not (Test-Path $PY)) { Fail "Strata Terminal не установился (нет $PY). Пришли скриншот." }
Write-Host "Strata: $R"

# ---------------------------------------------------------------- 2. движок
Step "2. Движок Strata под эту видеокарту"
# Strata сама выбирает сборку под карту: CUDA 13 для новых, CUDA 12 для старых (GTX 10xx), и проверяет подпись.
$ensure = "import sys; sys.path.insert(0, r'$R'); from strata_control import shape_engine as s; p = s.ensure('q4_lite', '$FEED'); print('ENGINE=' + str(p or ''))"
Push-Location $R
$out = & $PY -c $ensure 2>&1 | ForEach-Object { "$_" }
Pop-Location
$out | Where-Object { $_ -notmatch '^ENGINE=' } | ForEach-Object { Write-Host $_ }
$ENGINE = ($out | Where-Object { $_ -match '^ENGINE=' } | Select-Object -Last 1) -replace '^ENGINE=', ''
if (-not $ENGINE -or -not (Test-Path $ENGINE)) {
    $e = Get-ChildItem "$env:LOCALAPPDATA\Strata\components\shapes\q4_lite" -Recurse -Filter strata.exe -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($e) { $ENGINE = $e.FullName } else { Fail "Движок не установился. Обнови драйвер NVIDIA и запусти скрипт снова; если не поможет - пришли скриншот." }
}
$ENGDIR = Split-Path $ENGINE
Write-Host "Движок: $ENGINE" -ForegroundColor Green

# ---------------------------------------------------------------- 3. модель
Step "3. Скачивание модели $Quant (~$($Q.gb) ГБ)"
$SRC = Join-Path $ModelsDir $Q.file
Get-HF $Q.repo $Q.file $SRC

# ---------------------------------------------------------------- 4. ствол
Step "4. Отделяю 40 слоёв модели"
$TRUNK = Join-Path $WorkDir "trunk40.gguf"
if (-not (Test-Path $TRUNK)) {
    Run $PY @("$R\tools\qwen4_split_gguf.py", "--gguf", $SRC, "--out", "$TRUNK.part")
    Move-Item "$TRUNK.part" $TRUNK
} else { Write-Host "уже есть" }

# ---------------------------------------------------------------- 5. pack
Step "5. Pack (плотные веса и токенизатор)"
$PACK = Join-Path $WorkDir "pack"
if (-not (Test-Path "$PACK\tokenizer\vocab.json")) {
    if (Test-Path $PACK) { Remove-Item $PACK -Recurse -Force }
    Run $PY @("$R\tools\iq_pack.py", "--gguf", $TRUNK, "--out", $PACK, "--compat-bf16")
} else { Write-Host "уже есть" }

# ---------------------------------------------------------------- 6. MTP
Step "6. MTP (ускоритель, ~1.7 ГБ)"
$MTPRT = Join-Path $WorkDir "mtp-rt"
if (-not (Test-Path "$MTPRT\experts.bin")) {
    $MTPSRC = Join-Path $WorkDir "mtp-bf16"
    $QREPO = "https://huggingface.co/Qwen/Qwen4-35B-A3B/resolve/849378c8db0d4537b7c6731738147378729d8920/"
    Run $PY @("$R\tools\mtp_fetch.py", "fetch", "--out", $MTPSRC, "--repo", $QREPO)
    Run $PY @("$R\tools\mtp_fetch.py", "verify", "--out", $MTPSRC)
    Run $PY @("$R\tools\mtp_pack.py", "--src", $MTPSRC, "--experts", "q8_0", "--out", "$MTPSRC\mtp-q8_0.gguf")
    Run $PY @("$R\tools\mtp_rt.py", "--gguf", "$MTPSRC\mtp-q8_0.gguf", "--out", $MTPRT)
    Remove-Item "$MTPSRC\tensors" -Recurse -Force -ErrorAction SilentlyContinue   # 1.7 ГБ промежуточных файлов
} else { Write-Host "уже есть" }

# ---------------------------------------------------------------- 7. конфиг
Step "7. Конфиг под эту видеокарту"
$PROFILE_BIN = Join-Path $WorkDir "expert-profile.bin"
$profileFlag = if (Test-Path $PROFILE_BIN) { "--expert-profile" } else { "--expert-profile-save" }
$reserve = if ($vramGB -le 4.5) { 512 } elseif ($vramGB -le 8.5) { 1024 } else { 1536 }
$prefill = if ($vramGB -le 6) { 1024 } elseif ($vramGB -le 8.5) { 4096 } else { "auto" }
$spec    = if ($vramGB -le 6) { 3 } else { 4 }
$a = @(
    "--pack", $PACK, "--native", $TRUNK, "--native-dense-gguf", $TRUNK, "--ple-gguf", $SRC,
    $profileFlag, $PROFILE_BIN, "--expert-cache", "auto", "--prefill", "$prefill",
    "--vram-reserve-mib", "$reserve", "--kv", "k8v4", "--max-context", "$Context",
    "--mtp", $MTPRT, "--spec", "$spec", "--spec-min-p", "0.5"
)
if ($Context -gt 20480) { $a += @("--kv-resident", "20480", "--kv-grow") }
$cfgPath = Join-Path $WorkDir "strata-run.json"
$cfg = [ordered]@{
    exe = $ENGINE; args = $a; cwd = $R; tokenizer = "$PACK\tokenizer"
    model_name = "qwen4-35b-a3b-uncensored-$($Quant.ToLower())"; arch = "qwen4exp_q4_lite"
    log = (Join-Path $WorkDir "engine.log"); lib_dirs = @($ENGDIR)
    port = $Port; host = "127.0.0.1"; effort = "off"; thinking = "off"; open_browser = $false
}
[IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
Write-Host "Записан $cfgPath  (резерв VRAM $reserve МБ, prefill $prefill, spec $spec, $profileFlag)"

# ---------------------------------------------------------------- 8. ярлыки
Step "8. Ярлыки запуска"
$bat = Join-Path $WorkDir "start-qwen4.bat"
@"
@echo off
title Strata Qwen4 Uncensored $Quant
set PYTHONUTF8=1
cd /d "$R"
"python\python.exe" "serve\server.py" --engine strata --config "$cfgPath" --port $Port
if errorlevel 1 pause
"@ | Set-Content -Encoding ASCII $bat
try {
    $ws = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut([IO.Path]::Combine([Environment]::GetFolderPath('Desktop'), "Qwen4 Uncensored.lnk"))
    $lnk.TargetPath = $bat; $lnk.WorkingDirectory = $WorkDir; $lnk.Save()
    Write-Host "Ярлык на рабочем столе: Qwen4 Uncensored"
} catch { Write-Host "Ярлык не создался, запускай $bat" }

# ---------------------------------------------------------------- 9. запуск и проверка
Step "9. Первый запуск"
Start-Process $bat -WorkingDirectory $WorkDir
Write-Host "Жду загрузку модели (1-5 минут)..."
$ok = $false
for ($i = 0; $i -lt 90; $i++) { Start-Sleep 5; try { if ((Invoke-RestMethod "http://127.0.0.1:$Port/health" -TimeoutSec 3).loaded) { $ok = $true; break } } catch {} }
if ($ok) {
    $body = @{ model = $cfg.model_name; max_tokens = 60; messages = @(@{ role = 'user'; content = 'Say hello in one short sentence.' }) } | ConvertTo-Json -Depth 4
    try {
        $r = Invoke-RestMethod "http://127.0.0.1:$Port/v1/chat/completions" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 300
        Write-Host ("Модель ответила: {0}  ({1:N0} ток/с)" -f $r.choices[0].message.content, $r.timings.predicted_per_second) -ForegroundColor Green
    } catch { Write-Warning "Сервер запущен, но тестовый запрос не прошёл: $($_.Exception.Message)" }
} else {
    Write-Warning "Модель не загрузилась за 7 минут. Посмотри окно сервера и лог: $(Join-Path $WorkDir 'engine.log')"
}

Step "Готово"
Write-Host @"
Сервер:   http://127.0.0.1:$Port/v1   (Anthropic-формат: http://127.0.0.1:$Port)
Модель:   $($cfg.model_name)
Запуск:   ярлык "Qwen4 Uncensored" на рабочем столе (или $bat)

В чат-приложении поставь:
  контекстное окно = $Context
  максимум выходных токенов = $([math]::Min(32768, [int]($Context / 4)))
  API-ключ не нужен (если поле обязательное - любой текст)

Через 20-30 минут работы закрой окно сервера и запусти этот скрипт ещё раз:
он включит набранный профиль экспертов, и модель станет быстрее.
"@ -ForegroundColor Green
Start-Process explorer.exe $WorkDir
if (-not $Yes) { Read-Host "Нажми Enter, чтобы закрыть" | Out-Null }
