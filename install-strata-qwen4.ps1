# install-strata-qwen4.ps1
# Strata + Qwen4-35B-A3B Uncensored (Q4_K_M) + MTP: полная установка на Windows с NVIDIA.
# Запуск:  powershell -ExecutionPolicy Bypass -File .\install-strata-qwen4.ps1
# Скрипт можно запускать повторно: готовые шаги он пропускает.

param(
    [string]$ModelsDir = "",        # куда качать GGUF (по умолчанию <диск>:\ModelsQwen\...)
    [string]$WorkDir   = "",        # файлы Strata (по умолчанию <диск>:\ModelsStrata\...)
    [int]   $Context   = 131072,    # 131072 или 262144
    [int]   $Port      = 8080
)
$ErrorActionPreference = "Stop"
# Диск по умолчанию: D:, если он есть и на нём хватает места, иначе C:
$base = "C:"
$d = Get-PSDrive D -ErrorAction SilentlyContinue
if ($d -and $d.Free -gt 65GB) { $base = "D:" }
if (-not $ModelsDir) { $ModelsDir = "$base\ModelsQwen\OpenUncensored\Qwen4-35B-A3B-Uncensored-GGUF" }
if (-not $WorkDir)   { $WorkDir   = "$base\ModelsStrata\custom-qwen4-uncensored" }
Write-Host "Модель:  $ModelsDir`nStrata:  $WorkDir"
$env:PYTHONUTF8 = "1"

function Step($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }
function Run($exe, [string[]]$a) {
    Write-Host "> $exe $($a -join ' ')" -ForegroundColor DarkGray
    & $exe @a
    if ($LASTEXITCODE -ne 0) { throw "Команда завершилась с кодом $LASTEXITCODE" }
}
function Get-HF($repo, $file, $dest) {
    if (Test-Path $dest) { Write-Host "уже есть: $dest"; return }
    $url = "https://huggingface.co/$repo/resolve/main/$file"
    Write-Host "Скачиваю $file ..."
    # -C - докачивает файл после обрыва связи, --retry повторяет запрос
    & curl.exe -L --fail --retry 5 -C - -o "$dest.part" $url
    if ($LASTEXITCODE -ne 0) { throw "Не удалось скачать $url" }
    Move-Item "$dest.part" $dest
}

# ---------- 0. Проверки ----------
Step "0. Проверка системы"
$cards = (Get-CimInstance Win32_VideoController | ForEach-Object Name) -join ", "
Write-Host "Видеокарты: $cards"
$smi = @((Get-Command nvidia-smi -ErrorAction SilentlyContinue).Source,
         "$env:SystemRoot\System32\nvidia-smi.exe",
         "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") |
       Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if ($cards -notmatch 'NVIDIA') {
    Write-Host "`nНе найдена видеокарта NVIDIA (есть: $cards). Strata для этой модели работает только на NVIDIA." -ForegroundColor Red
    Write-Host "Если NVIDIA в компьютере есть, но тут её нет - поставь драйвер: https://www.nvidia.com/drivers" -ForegroundColor Yellow
    exit 1
}
if (-not $smi) {
    Write-Host "`nВидеокарта NVIDIA есть, но драйвер не установлен или очень старый." -ForegroundColor Red
    Write-Host "Поставь свежий драйвер (https://www.nvidia.com/drivers или NVIDIA App), перезагрузи ПК и запусти команду снова." -ForegroundColor Yellow
    exit 1
}
$gpu = & $smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
Write-Host "GPU: $gpu"
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
Write-Host "RAM: $ramGB GB"; if ($ramGB -lt 48) { Write-Warning "Меньше 48 ГБ ОЗУ: будет тесно, ставь контекст 32768-65536." }
$drive = (Split-Path $WorkDir -Qualifier).TrimEnd(':')
$free = [math]::Round((Get-PSDrive $drive).Free / 1GB)
Write-Host "Свободно на ${drive}: $free GB (нужно ~65 GB)"; if ($free -lt 65) { Write-Warning "Может не хватить места." }

# ---------- 1. Strata Terminal ----------
Step "1. Strata Terminal"
$R  = "$env:LOCALAPPDATA\Strata\terminal\current"
if (-not (Test-Path "$R\python\python.exe")) {
    Write-Host "Ставлю Strata Terminal..."
    Invoke-Expression (Invoke-RestMethod -TimeoutSec 120 https://github.com/Niko1221/Strata/releases/latest/download/install.ps1)
}
$PY = "$R\python\python.exe"
if (-not (Test-Path $PY)) { throw "Strata Terminal не найден в $R" }
$STRATA = "$R\bin\strata.cmd"

# ---------- 2. Движок (engine) ----------
Step "2. Движок Strata для Qwen4 (CUDA)"
function Find-Engine { Get-ChildItem "$env:LOCALAPPDATA\Strata\components\shapes\q4_lite\engine" -Recurse -Filter strata.exe -ErrorAction SilentlyContinue |
    Where-Object FullName -match 'cuda' | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }
$eng = Find-Engine
if (-not $eng) { & $STRATA update; $eng = Find-Engine }
if (-not $eng) {
    throw ("Движок q4_lite не скачался. Запусти 'strata launch', выбери Qwen4-35B-A3B: launch скачает движок под твою карту. " +
           "Модель официальную можно не дожидаться: закрой launch после загрузки движка и перезапусти этот скрипт.")
}
$ENGINE = $eng.FullName; $ENGDIR = $eng.DirectoryName
Write-Host "Движок: $ENGINE"

# ---------- 3. Модель ----------
Step "3. Скачивание модели (~33.5 GB)"
New-Item -ItemType Directory -Force $ModelsDir, $WorkDir | Out-Null
$REPO = "OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF"
$SRC  = Join-Path $ModelsDir "Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf"
Get-HF $REPO "Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf" $SRC

# ---------- 4. Ствол на 40 слоёв ----------
Step "4. Отделяю 40 слоёв модели от MTP-блока (~22 GB)"
$TRUNK = Join-Path $WorkDir "Qwen4-Uncensored-Q4_K_M-trunk40.gguf"
if (-not (Test-Path $TRUNK)) { Run $PY @("$R\tools\qwen4_split_gguf.py", "--gguf", $SRC, "--out", $TRUNK) } else { Write-Host "уже есть" }

# ---------- 5. Pack ----------
Step "5. Pack (плотные веса + токенизатор)"
$PACK = Join-Path $WorkDir "pack"
if (-not (Test-Path "$PACK\native_experts.txt")) { Run $PY @("$R\tools\iq_pack.py", "--gguf", $TRUNK, "--out", $PACK, "--compat-bf16") } else { Write-Host "уже есть" }
if (-not (Test-Path "$PACK\tokenizer\vocab.json")) { throw "В pack нет tokenizer\ - iq_pack отработал не полностью." }

# ---------- 6. MTP ----------
Step "6. MTP-слой (черновик, ускоряет генерацию)"
$MTPRT = Join-Path $WorkDir "mtp-rt"
if (-not (Test-Path "$MTPRT\experts.bin")) {
    $MTPSRC = Join-Path $WorkDir "mtp-bf16"
    # 31 тензор MTP (1.72 GB) из официального BF16-чекпойнта Qwen4-35B-A3B, закреплённая ревизия (хеши проверяются)
    $QREPO = "https://huggingface.co/Qwen/Qwen4-35B-A3B/resolve/849378c8db0d4537b7c6731738147378729d8920/"
    Run $PY @("$R\tools\mtp_fetch.py", "fetch", "--out", $MTPSRC, "--repo", $QREPO)
    Run $PY @("$R\tools\mtp_fetch.py", "verify", "--out", $MTPSRC)
    Run $PY @("$R\tools\mtp_pack.py", "--src", $MTPSRC, "--experts", "q8_0", "--out", "$MTPSRC\mtp-q8_0.gguf")
    Run $PY @("$R\tools\mtp_rt.py", "--gguf", "$MTPSRC\mtp-q8_0.gguf", "--out", $MTPRT)
} else { Write-Host "уже есть" }

# ---------- 7. Конфиг ----------
Step "7. Конфиг запуска"
$PROFILE_BIN = Join-Path $WorkDir "expert-profile-40x256.bin"
$profileFlag = if (Test-Path $PROFILE_BIN) { "--expert-profile" } else { "--expert-profile-save" }   # первый запуск набирает профиль
$cfgPath = Join-Path $WorkDir "strata-mtp.json"
$cfg = [ordered]@{
    exe       = $ENGINE
    args      = @(
        "--pack", $PACK,
        "--native", $TRUNK,
        "--native-dense-gguf", $TRUNK,
        "--ple-gguf", $SRC,
        $profileFlag, $PROFILE_BIN,
        "--expert-cache", "auto",
        "--prefill", "4096",
        "--vram-reserve-mib", "1024",
        "--kv", "int8",
        "--max-context", "$Context",
        "--mtp", $MTPRT,
        "--spec", "3",
        "--spec-min-p", "0.5",
        "--kv-resident", "16384"
    )
    cwd          = $R
    tokenizer    = "$PACK\tokenizer"
    model_name   = "qwen4-35b-a3b-ud-q4_k_xl"
    arch         = "qwen4exp_q4_lite"
    log          = (Join-Path $WorkDir "engine.log")
    lib_dirs     = @($ENGDIR)
    port         = $Port
    host         = "127.0.0.1"
    effort       = "off"
    thinking     = "off"
    open_browser = $false
}
[IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
Write-Host "Записан $cfgPath ($profileFlag)"

# ---------- 8. Bat-файл ----------
Step "8. Ярлык запуска"
$bat = Join-Path $WorkDir "start-qwen4-mtp.bat"
@"
@echo off
title Strata Qwen4 Uncensored MTP
set PYTHONUTF8=1
cd /d "$R"
"python\python.exe" "serve\server.py" --engine strata --config "$cfgPath" --port $Port
if errorlevel 1 pause
"@ | Set-Content -Encoding ASCII $bat
Write-Host "Запуск сервера: $bat"

Start-Process explorer.exe $WorkDir
Step "Готово"
Write-Host @"
1. Запусти $bat и дождись в окне строки о загрузке модели (1-3 минуты).
2. Проверка:  irm http://127.0.0.1:$Port/health
3. В чат-приложении: адрес http://127.0.0.1:$Port/v1, модель qwen4-35b-a3b-ud-q4_k_xl, без ключа,
   контекстное окно = $Context, максимум выходных токенов = 32768.
4. Поработай 10-20 минут, закрой сервер и снова запусти этот скрипт: он сам переключит конфиг
   с --expert-profile-save на --expert-profile, и модель будет стартовать и отвечать быстрее.
"@ -ForegroundColor Green
