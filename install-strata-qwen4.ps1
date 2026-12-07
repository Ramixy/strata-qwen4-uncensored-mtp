# install-strata-qwen4.ps1
# Strata + Qwen4-35B-A3B Uncensored (AtomicChat / OpenUncensored) + MTP + Loop: установка в одну команду на любой ПК с NVIDIA или AMD Radeon (Windows).
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Ramixy/strata-qwen4-uncensored-mtp/main/install-strata-qwen4.ps1 -OutFile ~\install-strata-qwen4.ps1; & ~\install-strata-qwen4.ps1"
# Скрипт спрашивает: квант модели, MTP, Loop, контекст, мышление, диск. Enter везде = рекомендованное для этого ПК.
# Можно запускать повторно (другой квант, включить Loop и т.п.): готовые шаги пропускаются, закачки докачиваются.

param(
    [Alias("Quant")]
    [string]$Model    = "",   # AD-IQ2_XXS | AD-IQ2_XS | AD-IQ3_S | AD-IQ4_XS | AD-Q4_K_M | AD-Q5_K_M | AD-Q6_K | Q8_0 | OU-Q4_K_M
    [string]$Mtp      = "",   # q4 | q8 | off   (на движке Vulkan: on | off)
    [string]$Loop     = "",   # on | off
    [string]$Thinking = "",   # off | on
    [int]   $Context  = 0,    # 32768 | 65536 | 131072 | 262144
    [string]$Drive    = "",   # например D:  (пусто = спросить)
    [string]$Dir      = "",   # своя папка, например E:\AI  (пусто = спросить; Enter = корень выбранного диска)
    [string]$Source   = "",   # путь к уже скачанному .gguf (шард 1), чтобы не качать заново
    [string]$Engine   = "",   # strata | vulkan  (пусто = по видеокарте: Strata на NVIDIA и AMD RX 6600+, llama.cpp Vulkan на остальных - RX 580, RX 5700, Vega, Intel Arc)
    [int]   $Port     = 8080,
    [switch]$Yes              # без вопросов: всё рекомендованное
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$env:PYTHONUTF8 = "1"
$FEED = "https://github.com/Niko1221/Strata/releases/latest/download"
$RAW  = "https://raw.githubusercontent.com/Ramixy/strata-qwen4-uncensored-mtp/main"
$QWEN_REV = "https://huggingface.co/Qwen/Qwen4-35B-A3B/resolve/849378c8db0d4537b7c6731738147378729d8920/"
$LOOP_URL = "https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata/resolve/main/Qwen4-35B-A3B-Loop.safetensors"
$LOOP_SHA = "072faae7c344eaa807fa19c0e6c2a1d87bec7503452f5403be75d05e2210b7f2"
$LOOP_SIZE = 147355424

function Step($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }
function Fail($t) { Write-Host "`n$t" -ForegroundColor Red; if (-not $Yes) { Read-Host "Нажми Enter, чтобы закрыть" | Out-Null }; exit 1 }
function Run($exe, [string[]]$a) {
    Write-Host "> $(Split-Path $exe -Leaf) $($a -join ' ')" -ForegroundColor DarkGray
    & $exe @a
    if ($LASTEXITCODE -ne 0) { Fail "Шаг завершился с ошибкой (код $LASTEXITCODE). Пришли скриншот этого окна." }
}
function Menu($title, $items, $default) {
    # $items: упорядоченный словарь ключ -> текст; возвращает ключ
    $keys = @($items.Keys)
    Write-Host "`n$title" -ForegroundColor Cyan
    for ($i = 0; $i -lt $keys.Count; $i++) {
        $mark = if ($keys[$i] -eq $default) { "  <- рекомендую" } else { "" }
        Write-Host ("  {0}) {1}{2}" -f ($i + 1), $items[$keys[$i]], $mark) -ForegroundColor $(if ($mark) { "Green" } else { "Gray" })
    }
    if ($Yes) { return $default }
    $ans = Read-Host "Номер (Enter = $([array]::IndexOf($keys, $default) + 1))"
    if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $keys.Count) { return $keys[[int]$ans - 1] }
    return $default
}
function Show-Bar([double]$pct, [string]$text) {
    $w = 30; $pct = [math]::Max(0, [math]::Min(100, $pct)); $n = [int]($w * $pct / 100)
    Write-Host -NoNewline ("`r  [{0}{1}] {2,5:N1}%  {3}      " -f ([string][char]0x2588 * $n), ([string][char]0x2591 * ($w - $n)), $pct, $text)
}
function Invoke-Curl($url, $part, [long]$size) {
    # curl качает в фоне (тихо), а здесь рисуется полоска: сколько скачано, скорость, сколько осталось
    $p = Start-Process curl.exe -ArgumentList @("-L", "--fail", "--retry", "10", "--retry-delay", "5", "-C", "-", "-s", "-S", "-o", "`"$part`"", "`"$url`"") -NoNewWindow -PassThru
    $null = $p.Handle                                                   # иначе ExitCode потом пустой
    $hist = New-Object System.Collections.Generic.Queue[object]
    while (-not $p.HasExited) {
        Start-Sleep -Milliseconds 700
        $cur = if (Test-Path $part) { (Get-Item $part).Length } else { 0 }
        $now = Get-Date; $hist.Enqueue(@($now, $cur)); while ($hist.Count -gt 15) { [void]$hist.Dequeue() }
        $first = $hist.Peek(); $dt = ($now - $first[0]).TotalSeconds
        $speed = if ($dt -gt 0) { ($cur - $first[1]) / $dt } else { 0 }
        $sp = "{0:N1} МБ/с" -f ($speed / 1MB)
        if ($size -gt 0) {
            $left = if ($speed -gt 0) { [TimeSpan]::FromSeconds(($size - $cur) / $speed) } else { $null }
            $eta = if ($left) { if ($left.TotalHours -ge 1) { "{0}ч {1:D2}м" -f [int][math]::Floor($left.TotalHours), $left.Minutes } else { "{0}м {1:D2}с" -f $left.Minutes, $left.Seconds } } else { "..." }
            Show-Bar (100.0 * $cur / $size) ("{0:N2} / {1:N2} ГБ   {2}   осталось {3}" -f ($cur / 1e9), ($size / 1e9), $sp, $eta)
        } else {
            Write-Host -NoNewline ("`r  скачано {0:N2} ГБ   {1}      " -f ($cur / 1e9), $sp)
        }
    }
    Write-Host ""
    return $p.ExitCode
}
function Get-File($url, $dest, [long]$size = 0, [string]$sha = "") {
    $ok = "$dest.ok"
    if ((Test-Path $dest) -and (Test-Path $ok)) { Write-Host "уже есть: $(Split-Path $dest -Leaf)"; return }
    $name = Split-Path $dest -Leaf
    $dl = Join-Path ([Environment]::GetFolderPath('UserProfile')) "Downloads\$name"     # скачал браузером - заберём из Загрузок
    if (-not (Test-Path $dest) -and (Test-Path $dl) -and ($size -eq 0 -or (Get-Item $dl).Length -eq $size)) {
        Write-Host "нашёл в Загрузках, переношу: $name"; Move-Item $dl $dest
    }
    if (-not (Test-Path $dest) -or ($size -gt 0 -and (Get-Item $dest).Length -ne $size)) {
        if ((Test-Path $dest) -and -not (Test-Path "$dest.part")) { Move-Item $dest "$dest.part" }
        Write-Host "Скачиваю $name$(if ($size -ge 1e9) { ' ({0:N1} ГБ)' -f ($size / 1e9) } elseif ($size) { ' ({0:N0} МБ)' -f ($size / 1e6) }) - обрыв не страшен, запусти скрипт снова и закачка продолжится"
        for ($t = 1; $t -le 20; $t++) {
            $code = Invoke-Curl $url "$dest.part" $size
            if ($code -eq 0) { break }
            if ($code -eq 33 -or $code -eq 22 -or ($size -gt 0 -and (Test-Path "$dest.part") -and (Get-Item "$dest.part").Length -eq $size)) { break }    # уже докачано / сервер не отдаёт диапазон
            Write-Host "обрыв (код $code), продолжаю с того же места... ($t/20)" -ForegroundColor Yellow; Start-Sleep 5
        }
        if (-not (Test-Path "$dest.part")) { Fail "Не удалось скачать $url. Проверь интернет и запусти скрипт снова." }
        Move-Item "$dest.part" $dest -Force
    }
    if ($size -gt 0 -and (Get-Item $dest).Length -ne $size -and -not $sha) { Fail "Файл $name скачан не полностью. Запусти скрипт снова." }   # с sha256 решает контрольная сумма
    if ($sha) {
        Write-Host "Проверяю контрольную сумму $name (1-3 минуты)..."
        $got = (Get-FileHash $dest -Algorithm SHA256).Hash.ToLower()
        if ($got -ne $sha) { Remove-Item $dest -Force; Fail "Файл $name повреждён (sha256 не совпал) и удалён. Запусти скрипт снова." }
    }
    Set-Content $ok "ok"
}

# ================================================================ модели
# AtomicChat: файлы "AD" сделаны их собственным квантованием; top1/KLD - их же замеры против BF16 (больше top1 = ближе к оригиналу).
# ple = тип таблицы PLE (Q4_1 Strata не читает -> скрипт без потерь переводит её в Q5_1).
$AC = "AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF"; $ACP = "Qwen4-35B-A3B-Uncensored"
$MODELS = [ordered]@{
    "AD-IQ2_XXS" = @{ repo = $AC; files = @(,@("$ACP-AD-IQ2_XXS.gguf", 23139428640, "9ace77da00c20fcd78bb4b3cb5e7d5d71b5c97566e5dbaf878fcdc6108301b1b")); ple = "Q4_0"; ram = 16; top1 = 76.8; note = "самый лёгкий, заметно глупее; идёт через llama.cpp" }
    "AD-IQ2_XS"  = @{ repo = $AC; files = @(,@("$ACP-AD-IQ2_XS.gguf",  24229947680, "ba60e8649bc513ef28d8da0b2bd9ed647cfc1dc841cf50ccd442f483f8ea6e54")); ple = "Q4_0"; ram = 24; top1 = 79.8; note = "для 24 ГБ ОЗУ; идёт через llama.cpp" }
    "AD-IQ3_S"   = @{ repo = $AC; files = @(,@("$ACP-AD-IQ3_S.gguf",    31088349472, "1c18a64d3ed618692cd98a254294b570e67575808a6ccba82ec774bde3cb96b5")); ple = "Q4_0"; ram = 32; top1 = 86.5; note = "для 32 ГБ ОЗУ, почти как 4 бита" }
    "AD-IQ4_XS"  = @{ repo = $AC; files = @(,@("$ACP-AD-IQ4_XS.gguf",   35430220064, "b67d10ea4ec58280bf634092cd95f41dd3ae76c2cafde725998525240286f30b")); ple = "Q4_1"; ram = 48; top1 = 88.0; note = "самый быстрый при почти полном качестве; проверен: 74 ток/с на RTX 4060 8 ГБ" }
    "AD-Q4_K_M"  = @{ repo = $AC; files = @(,@("$ACP-AD-Q4_K_M.gguf",   38576714016, "3081f7e216cc65e1d07073a7df90917a175cc1d36a00b6f2aac5676d2d3ec683")); ple = "Q5_0"; ram = 48; top1 = 88.8; note = "чуть точнее IQ4_XS, но медленнее (~50 ток/с); проверен" }
    "AD-Q5_K_M"  = @{ repo = $AC; files = @(,@("$ACP-AD-Q5_K_M.gguf",   43652587808, "670b00a7c5c21cba17dbc4c19433ef99078ee30d9a67d9a31389e79e512d5e63")); ple = "Q5_1"; ram = 64; top1 = 89.7; note = "для 64 ГБ ОЗУ и 12+ ГБ VRAM" }
    "AD-Q6_K"    = @{ repo = $AC; files = @(@("$ACP-AD-Q6_K-00001-of-00002.gguf", 44791266816, "0de606d6c622fb7ebc0b4e74eb2c399a9906a186cf9937c1cdd440a0b19d5a25"), @("$ACP-AD-Q6_K-00002-of-00002.gguf", 9350910976, "b0506541f9047ddbf5ab21ee180814ddbe436e052317e28b19ec96930757e5de")); ple = "Q8_0"; ram = 96; top1 = 0; note = "2 файла, для 96+ ГБ ОЗУ; не проверялся" }
    "Q8_0"       = @{ repo = $AC; files = @(@("$ACP-Q8_0-00001-of-00002.gguf",    44911526656, "bd743b3b5e435820f241c6e7cfe049d4e0af2f297e3051c02c1ffb7fa442def3"), @("$ACP-Q8_0-00002-of-00002.gguf",    15081705184, "09fdad04ff92f07e5acac8cdf9824e214c79d14ec5c2467419ee0df0cc12cfb8")); ple = "Q8_0"; ram = 128; top1 = 0; note = "2 файла, почти без потерь, для 128 ГБ ОЗУ; не проверялся" }
    "OU-Q4_K_M"  = @{ repo = "OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF"; files = @(,@("Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf", 36007915296, "15de1f950864ffa55ab2dcfe1da06addb69cff87e83538afed2165024d329e05")); ple = "Q4_K"; ram = 48; top1 = 0; note = "прошлая модель (OpenUncensored), в тестах так же умна, 62 ток/с" }
}
$PLE_GB = @{ "Q4_0" = 11.5; "Q4_1" = 12.8; "Q5_0" = 14.1; "Q5_1" = 15.4; "Q8_0" = 21.8; "Q4_K" = 11.5 }

# ================================================================ 0. проверка ПК
Step "0. Проверка компьютера"
$vc = @(Get-CimInstance Win32_VideoController | ForEach-Object Name)
Write-Host "Видеокарты: $($vc -join ', ')"
$AMD_OK = 'RX\s*6[6-9]\d\d|RX\s*7\d{3}|RX\s*9\d{3}|Radeon.*(8060S|8050S)|Radeon\s+(PRO\s+)?(W7\d{3}|W9\d{3}|R9\d{3}|AI PRO)'   # RDNA2 (RX 6600+), RDNA3, RDNA4, Strix Halo
if (($vc -join ' ') -match 'NVIDIA') {
    $GPU = "nvidia"
    $smi = @((Get-Command nvidia-smi -ErrorAction SilentlyContinue).Source, "$env:SystemRoot\System32\nvidia-smi.exe",
             "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (-not $smi) { Fail "Видеокарта NVIDIA есть, но драйвер не установлен или очень старый.`nПоставь свежий драйвер (https://www.nvidia.com/drivers или NVIDIA App), перезагрузи ПК и запусти команду снова." }
    $g = (& $smi --query-gpu=name,memory.total,driver_version --format=csv,noheader,nounits | Select-Object -First 1).Split(',') | ForEach-Object Trim
    $gpuName = $g[0]; $vramGB = [math]::Round([double]$g[1] / 1024, 1); $driver = $g[2]
} elseif (($vc -join ' ') -match 'Radeon|Arc') {
    $GPU = if (($vc -join ' ') -match 'Radeon') { "amd" } else { "intel" }
    # объём VRAM у AMD честно пишет только реестр (Win32_VideoController упирается в 4 ГБ); берём карту с самой большой памятью
    $cls = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
    $cards = Get-ChildItem $cls -ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue } |
        Where-Object { $_.DriverDesc -match $(if ($GPU -eq "amd") { 'Radeon' } else { 'Arc' }) } | ForEach-Object {
            $mem = $_.'HardwareInformation.qwMemorySize'; if (-not $mem) { $mem = $_.'HardwareInformation.MemorySize' }
            if ($mem -is [byte[]]) { $mem = if ($mem.Length -ge 8) { [BitConverter]::ToInt64($mem, 0) } else { [BitConverter]::ToInt32($mem, 0) } }
            [pscustomobject]@{ name = $_.DriverDesc; mem = [double]$mem; driver = $_.DriverVersion } } | Sort-Object mem -Descending
    $card = $cards | Select-Object -First 1
    if (-not $card) { Fail "Видеокарта есть, но драйвер не установлен. Поставь драйвер ($(if ($GPU -eq 'amd') { 'AMD Software: Adrenalin Edition, https://www.amd.com/support' } else { 'Intel Arc, https://www.intel.com/content/www/us/en/download-center/home.html' })), перезагрузи ПК и запусти команду снова." }
    $gpuName = $card.name; $vramGB = [math]::Round($card.mem / 1GB, 1); $driver = $card.driver
    if ($GPU -eq "intel" -or $gpuName -notmatch $AMD_OK) {
        if (-not $Engine) { $Engine = "vulkan" }
        if ($Engine -eq "vulkan") { Write-Host "$gpuName Strata не поддерживает - ставлю движок llama.cpp (Vulkan): работает на любой карте с Vulkan, MTP тоже есть." -ForegroundColor Yellow }
    }
    if ($gpuName -match '8060S|8050S') { $vramGB = [math]::Max($vramGB, 16) }   # Strix Halo: общая память, отдаётся видеокарте по мере надобности
} else {
    Fail "Не найдена видеокарта NVIDIA или AMD Radeon (есть: $($vc -join ', ')).`nЕсли карта стоит, но её нет в списке - поставь драйвер: https://www.nvidia.com/drivers или https://www.amd.com/support"
}
if (-not $Engine) { $Engine = "strata" }
$Engine = $Engine.ToLower(); if ($Engine -notin "strata", "vulkan") { Fail "-Engine: strata или vulkan" }
$VK = $Engine -eq "vulkan"
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$igpu = $vc | Where-Object { $_ -match 'Intel.*(UHD|Iris|Graphics)|AMD Radeon\(TM\) Graphics|^Radeon Graphics|AMD Radeon\(TM\) \d{3}M' -and $_ -ne $gpuName } | Select-Object -First 1
Write-Host "GPU: $gpuName ($(if ($VK) { 'движок llama.cpp Vulkan' } elseif ($GPU -eq 'amd') { 'AMD, движок Strata ROCm/HIP' } else { 'NVIDIA, движок Strata CUDA' })), $vramGB ГБ, драйвер $driver"
Write-Host "ОЗУ: $ramGB ГБ"
if ($ramGB -lt 14) { Fail "Оперативной памяти $ramGB ГБ - этой модели нужно минимум 16 ГБ (лучше 48-64)." }
if ($vramGB -lt 4) { Fail "Видеопамяти $vramGB ГБ - нужно минимум 4 ГБ." }

# ================================================================ продолжение прошлой установки
$STATE = "$env:LOCALAPPDATA\Strata\qwen4-installer-state.json"
if ((Test-Path $STATE) -and -not $Model -and -not $Dir -and -not $Drive) {
    try { $st = Get-Content $STATE -Raw | ConvertFrom-Json } catch { $st = $null }
    if ($st -and $st.Model) {
        Write-Host "`nНайдена прошлая установка: модель $($st.Model), MTP $($st.Mtp), Loop $($st.Loop), контекст $($st.Context), мышление $($st.Thinking), папка $($st.Base)" -ForegroundColor Cyan
        $ans = if ($Yes) { "" } else { Read-Host "Продолжить с того места, где остановилась? (Enter = да, n = выбрать всё заново)" }
        if ($ans -notmatch '^[nNтТ]') {
            $Model = $st.Model; $Mtp = $st.Mtp; $Loop = $st.Loop; $Context = [int]$st.Context; $Thinking = $st.Thinking; $Dir = $st.Base
            if ($st.Engine) { $Engine = $st.Engine; $VK = $Engine -eq "vulkan" }
            if ($st.Source -and (Test-Path $st.Source)) { $Source = $st.Source }
            $Port = [int]$st.Port; $resume = $true
        }
    }
}

# ================================================================ меню
$rec = if ($ramGB -ge 48) { "AD-IQ4_XS" } elseif ($ramGB -ge 32) { "AD-IQ3_S" } elseif ($ramGB -ge 24) { "AD-IQ2_XS" } else { "AD-IQ2_XXS" }
if (-not $Model) {
    $items = [ordered]@{}
    foreach ($k in $MODELS.Keys) {
        $m = $MODELS[$k]; $gb = (($m.files | ForEach-Object { $_[1] }) | Measure-Object -Sum).Sum / 1e9
        $sz = "{0,5:N1} ГБ" -f $gb
        $q = if ($m.top1) { ", точность {0}%" -f $m.top1 } else { "" }
        $items[$k] = "{0,-10} {1}, ОЗУ от {2} ГБ{3} - {4}" -f $k, $sz, $m.ram, $q, $m.note
    }
    $Model = Menu "Модель / квант (меньше = легче и быстрее, но глупее; точность - совпадение с оригиналом BF16):" $items $rec
}
$Model = $Model.ToUpper()
if (-not $MODELS.Contains($Model)) { Fail "Неизвестная модель '$Model'. Можно: $(@($MODELS.Keys) -join ', ')" }
$M = $MODELS[$Model]
if ($ramGB -lt $M.ram) { Write-Warning "Для $Model желательно от $($M.ram) ГБ ОЗУ, у тебя $ramGB ГБ: будет медленнее." }
if (-not $VK -and $Model -match 'IQ2') {     # у AD-IQ2_XXS / AD-IQ2_XS часть экспертов IQ2_XS / IQ2_XXS - для них у движка Strata нет GPU-ядер
    Write-Host "`n$Model движок Strata не запускает (нет ядер для IQ2_XS/IQ2_XXS) - ставлю для него llama.cpp (Vulkan): работает на любой видеокарте, MTP есть." -ForegroundColor Yellow
    $Engine = "vulkan"; $VK = $true
}

if ($VK) {
    if (-not $Mtp) {
        $Mtp = Menu "MTP (ускоритель: модель угадывает несколько слов вперёд и проверяет за один проход; ответы те же):" ([ordered]@{
            "on"  = "вкл - MTP-слой уже внутри файла модели, ничего докачивать не надо"
            "off" = "выкл - только если с MTP что-то не так" }) "on"
    }
    $Mtp = $Mtp.ToLower(); if ($Mtp -in "q4", "q8") { $Mtp = "on" }; if ($Mtp -notin "on", "off") { Fail "-Mtp: on или off" }
}
$mtpRec = if ($vramGB -le 12.5) { "q4" } else { "q8" }
if (-not $VK -and -not $Mtp) {
    $Mtp = Menu "MTP (ускоритель: модель угадывает несколько слов вперёд, +40-60% скорости, ответы те же):" ([ordered]@{
        "q4"  = "MTP 4 бита  (~0.5 ГБ VRAM) - больше места экспертам, лучше для карт до 12 ГБ"
        "q8"  = "MTP 8 бит   (~0.9 ГБ VRAM) - чуть больше угаданных слов, для карт 16+ ГБ"
        "off" = "без MTP     - медленнее, только если с MTP что-то не так" }) $mtpRec
}
if (-not $VK) { $Mtp = $Mtp.ToLower(); if ($Mtp -notin "q4", "q8", "off") { Fail "-Mtp: q4, q8 или off" } }

if ($VK -and $Loop -ne "off") {
    Write-Host "`nLoop: это адаптер Strata, на движке llama.cpp его нет - пропускаю." -ForegroundColor Yellow; $Loop = "off"
} elseif ($GPU -eq "amd" -and $Loop -ne "off") {
    Write-Host "`nLoop: на картах AMD Strata его пока не поддерживает - пропускаю (MTP работает)." -ForegroundColor Yellow; $Loop = "off"
}
if (-not $Loop) {
    $Loop = Menu "Loop (адаптер Strata: модель 'думает' каждое слово дважды - ответы чуть умнее, скорость ~30-40% ниже, MTP в этом режиме выключен):" ([ordered]@{
        "off" = "не ставить"
        "on"  = "поставить (147 МБ) - появится второй ярлык 'Qwen4 Uncensored LOOP', переключаться можно в любой момент" }) "off"
}
$Loop = $Loop.ToLower(); if ($Loop -notin "on", "off") { Fail "-Loop: on или off" }

if ($Context -le 0) {
    $ctxRec = if ($VK) { if ($vramGB -ge 12) { 65536 } else { 32768 } } elseif ($ramGB -ge 32) { 262144 } else { 131072 }   # на Vulkan память под контекст отнимается у экспертов в VRAM
    $Context = [int](Menu "Контекст (сколько текста модель держит в голове; больше контекст = меньше места экспертам в видеопамяти на llama.cpp):" ([ordered]@{
        "32768" = "32K"; "65536" = "64K"; "131072" = "128K"; "262144" = "256K (максимум)" }) "$ctxRec")
}
if (-not $Thinking) {
    $Thinking = Menu "Мышление (thinking) в обычном режиме:" ([ordered]@{
        "off" = "выкл - отвечает сразу, быстро"
        "on"  = "вкл - сначала рассуждает (умнее на задачах, но дольше)" }) "off"
}
$Thinking = $Thinking.ToLower(); if ($Thinking -notin "on", "off") { Fail "-Thinking: on или off" }

# ================================================================ диск
$srcGB  = (($M.files | ForEach-Object { $_[1] }) | Measure-Object -Sum).Sum / 1e9
$trunkGB = $srcGB - $PLE_GB[$M.ple]
$needGB = if ($VK) { [math]::Ceiling($srcGB + 1) } else { [math]::Ceiling($srcGB + $trunkGB + 4 + $(if ($M.ple -eq "Q4_1") { 15.4 } else { 0 })) }
if ($Source) { $needGB = [math]::Ceiling($needGB - $srcGB) }
function Test-Writable([string[]]$dirs) {
    try {
        foreach ($p in $dirs) {
            New-Item -ItemType Directory -Force $p -ErrorAction Stop | Out-Null
            $t = Join-Path $p ".write-test"; Set-Content $t "x" -ErrorAction Stop; Remove-Item $t -Force -ErrorAction Stop
        }
        return $true
    } catch { return $false }
}
$Base = $Dir
while ($true) {
    if (-not $Base) {
        if (-not $Drive) {
            $drives = @(Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Root -match '^[A-Z]:\\$' -and $_.Free -gt 0 })
            $items = [ordered]@{}
            foreach ($d in $drives) {
                $fr = [math]::Round($d.Free / 1GB)
                $items["$($d.Name):"] = "{0}:  свободно {1} ГБ{2}" -f $d.Name, $fr, $(if ($fr -lt $needGB) { "  - мало места" } else { "" })
            }
            $fit = @($drives | Where-Object { $_.Free -gt $needGB * 1GB })
            $def = if ($fit | Where-Object Name -eq 'D') { "D:" } elseif ($fit) { ($fit | Where-Object Name -ne 'C' | Sort-Object Free -Descending | Select-Object -First 1 | ForEach-Object { "$($_.Name):" }) } else { $null }
            if (-not $def) { $def = if ($fit) { "C:" } else { "$(($drives | Sort-Object Free -Descending | Select-Object -First 1).Name):" } }
            $Drive = Menu "Диск для модели (нужно ~$needGB ГБ свободного места):" $items $def
        }
        $Drive = $Drive.TrimEnd('\').TrimEnd(':') + ":"
        $defDir = "$Drive\"
        if ($Yes) { $Base = $defDir } else {
            Write-Host "Папка: Enter = прямо на диске $Drive (создадутся папки ModelsQwen и ModelsStrata), или впиши свою, например $Drive\AI" -ForegroundColor Cyan
            $ans = Read-Host "Папка"
            $Base = if ($ans.Trim()) { $ans.Trim().Trim('"') } else { $defDir }
        }
    }
    if ($Base -match '^[A-Za-z]:$') { $Base += '\' }
    $retry = { param($why) Write-Host $why -ForegroundColor Yellow; if ($Yes) { Fail $why }; $script:Base = $null; $script:Drive = $null }
    $root = try { [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Base)) } catch { "" }
    if (-not $root -or -not (Test-Path $root)) { & $retry "Нет такого диска или пути: $Base. Выбери другой."; continue }
    $free = [math]::Round((Get-PSDrive $root.Substring(0, 1)).Free / 1GB)
    Write-Host "`nПапка $Base : на диске свободно $free ГБ, нужно ~$needGB ГБ"
    if ($free -lt $needGB) { & $retry "На диске $($root.Substring(0, 2)) не хватает места ($free из ~$needGB ГБ). Выбери другой диск или освободи место."; continue }
    $ModelsDir = Join-Path $Base "ModelsQwen\$($M.repo -replace '/', '\')"
    $WorkDir   = Join-Path $Base "ModelsStrata\qwen4-uncensored-$($Model.ToLower())"
    $SharedDir = Join-Path $Base "ModelsStrata\qwen4-shared"
    if (Test-Writable @($ModelsDir, $WorkDir, $SharedDir)) { break }
    & $retry "Windows не даёт писать в $Base (нет доступа). Выбери другую папку, например $env:USERPROFILE\Qwen4 или $($root.Substring(0, 2))\AI"
}

Write-Host "`nИтого: модель $Model, MTP $Mtp, Loop $Loop, контекст $Context, мышление $Thinking, папка $WorkDir" -ForegroundColor Green
if (-not $Yes -and -not $resume) { $go = Read-Host "Начинаем? (Enter = да, n = выйти)"; if ($go -match '^[nNтТ]') { exit 0 } }
[IO.File]::WriteAllText($STATE, ([ordered]@{ Model = $Model; Mtp = $Mtp; Loop = $Loop; Context = $Context; Thinking = $Thinking; Base = $Base; Engine = $Engine; Source = $Source; Port = $Port } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
Write-Host "(выбор запомнен: если установка прервётся, запусти команду снова - продолжится с незаконченного шага)" -ForegroundColor DarkGray

# ================================================================ 1-2. движок
if ($VK) {
Step "1. Движок llama.cpp (Vulkan)"
$LDIR = Join-Path $SharedDir "llama-vulkan"
$LS = Get-ChildItem $LDIR -Recurse -Filter llama-server.exe -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $LS) {
    $rels = Invoke-RestMethod "https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=15" -TimeoutSec 60
    $asset = $rels | ForEach-Object { $_.assets } | Where-Object { $_.name -match '^llama-b\d+-bin-win-vulkan-x64\.zip$' } | Select-Object -First 1
    if (-not $asset) { Fail "Не нашёл сборку llama.cpp для Vulkan на GitHub. Запусти скрипт позже." }
    New-Item -ItemType Directory -Force $LDIR | Out-Null
    $zip = Join-Path $LDIR $asset.name
    Get-File $asset.browser_download_url $zip ([long]$asset.size) ""
    Expand-Archive $zip (Join-Path $LDIR ($asset.name -replace '\.zip$', '')) -Force
    $LS = Get-ChildItem $LDIR -Recurse -Filter llama-server.exe | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $LS) { Fail "llama-server.exe не нашёлся в архиве $zip. Пришли скриншот." }
}
$LS = $LS.FullName
Write-Host "Движок: $LS" -ForegroundColor Green
} else {
# ================================================================ 1. Strata Terminal
Step "1. Strata Terminal"
$R = "$env:LOCALAPPDATA\Strata\terminal\current"
if (-not (Test-Path "$R\python\python.exe")) {
    Write-Host "Ставлю Strata Terminal..."
    Invoke-Expression (Invoke-RestMethod -TimeoutSec 120 "$FEED/install.ps1")
}
$PY = "$R\python\python.exe"
if (-not (Test-Path $PY)) { Fail "Strata Terminal не установился (нет $PY). Пришли скриншот." }
Write-Host "Strata: $R"

# ================================================================ 2. движок
Step "2. Движок Strata под эту видеокарту"
$ensure = "import sys; sys.path.insert(0, r'$R'); from strata_control import shape_engine as s; p = s.ensure('q4_lite', '$FEED', progress=lambda pc: print('@@P ' + str(pc), flush=True)); print('ENGINE=' + str(p or ''))"
Write-Host "Проверяю движок; если его нет или он старый - качаю (~600 МБ, 1-15 минут в зависимости от интернета, окно не закрывай)..." -ForegroundColor Yellow
Push-Location $R
$ENGINE = ""; $barOn = $false
$eap = $ErrorActionPreference; $ErrorActionPreference = "Continue"     # строки stderr питона - не ошибка скрипта
& $PY -u -c $ensure 2>&1 | ForEach-Object {                           # -u: строки видны сразу, а не в конце
    $l = "$_"
    if ($l -match '^ENGINE=') { $ENGINE = $l -replace '^ENGINE=', '' }
    elseif ($l -match '^@@P (\d+)') { $barOn = $true; Show-Bar ([int]$Matches[1]) "движок Strata (~600 МБ)" }
    else { if ($barOn) { Write-Host ""; $barOn = $false }; Write-Host $l }
}
if ($barOn) { Write-Host "" }
$ErrorActionPreference = $eap
Pop-Location
if (-not $ENGINE -or -not (Test-Path $ENGINE)) {
    $e = Get-ChildItem "$env:LOCALAPPDATA\Strata\components\shapes\q4_lite" -Recurse -Filter strata.exe -ErrorAction SilentlyContinue | Where-Object { ($_.DirectoryName -match '-hip-') -eq ($GPU -eq 'amd') } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($e) { $ENGINE = $e.FullName } else { Fail "Движок не установился. Обнови драйвер видеокарты ($(if ($GPU -eq 'amd') { 'AMD Adrenalin' } else { 'NVIDIA' })) и запусти скрипт снова; если не поможет - пришли скриншот." }
}
$ENGDIR = Split-Path $ENGINE
Write-Host "Движок: $ENGINE" -ForegroundColor Green
}

# ================================================================ 3. модель
Step ("3. Модель {0} (~{1:N1} ГБ)" -f $Model, $srcGB)
if ($Source) {
    if (-not (Test-Path $Source)) { Fail "Нет файла $Source" }
    $SRC = (Resolve-Path $Source).Path; Write-Host "беру готовый файл: $SRC"
} else {
    foreach ($f in $M.files) {
        Get-File "https://huggingface.co/$($M.repo)/resolve/main/$($f[0])" (Join-Path $ModelsDir $f[0]) $f[1] $f[2]
    }
    $SRC = Join-Path $ModelsDir $M.files[0][0]      # шард 1: в нём таблица PLE, остальные шарды Strata находит рядом
}

if (-not $VK) {
# ================================================================ 4. ствол + pack
Step "4. Готовлю модель для Strata (ствол из 40 слоёв + pack) - 5-15 минут"
$TRUNK = Join-Path $WorkDir "trunk40.gguf"
if (-not (Test-Path $TRUNK)) {
    Run $PY @("$R\tools\qwen4_split_gguf.py", "--gguf", $SRC, "--out", "$TRUNK.part")
    Move-Item "$TRUNK.part" $TRUNK
} else { Write-Host "ствол уже есть" }
$PACK = Join-Path $WorkDir "pack"
if (-not (Test-Path "$PACK\tokenizer\vocab.json")) {
    if (Test-Path $PACK) { Remove-Item $PACK -Recurse -Force }
    Run $PY @("$R\tools\iq_pack.py", "--gguf", $TRUNK, "--out", $PACK, "--compat-bf16")
} else { Write-Host "pack уже есть" }

# таблица PLE: Q4_1 (AD-IQ4_XS) Strata не читает -> без потерь в Q5_1
$PLE = $SRC
if ($M.ple -eq "Q4_1") {
    $PLE = Join-Path $WorkDir "ple-q5_1.gguf"
    if (-not (Test-Path "$PLE.ok")) {
        $tool = Join-Path $WorkDir "ple_to_q5_1.py"
        Invoke-WebRequest "$RAW/tools/ple_to_q5_1.py" -OutFile $tool -UseBasicParsing
        Run $PY @($tool, "--gguf", $SRC, "--out", "$PLE.part")
        Move-Item "$PLE.part" $PLE -Force; Set-Content "$PLE.ok" "ok"
    } else { Write-Host "PLE Q5_1 уже есть" }
}

# ================================================================ 5. MTP
$MTPRT = $null
if ($Mtp -ne "off") {
    Step "5. MTP $Mtp (официальные веса Qwen, ~1.7 ГБ закачки)"
    $qt = if ($Mtp -eq "q4") { "q4_0" } else { "q8_0" }
    $MTPRT = Join-Path $SharedDir "mtp-rt-$Mtp"
    $BUILTIN = Join-Path $WorkDir "mtp-rt-builtin"
    if (Test-Path "$MTPRT\experts.bin") { Write-Host "MTP уже есть" }
    elseif (Test-Path "$BUILTIN\experts.bin") { $MTPRT = $BUILTIN; Write-Host "MTP (встроенный в модель) уже есть" }
    else {
        $MTPSRC = Join-Path $SharedDir "mtp-bf16"
        $okQ = Test-Path "$MTPSRC\mtp-$qt.gguf"
        for ($try = 1; $try -le 3 -and -not $okQ; $try++) {        # fetch сам докачивает недостающее и перекачивает испорченные куски
            Write-Host "> mtp_fetch (попытка $try из 3)" -ForegroundColor DarkGray
            & $PY "$R\tools\mtp_fetch.py" fetch --out $MTPSRC --repo $QWEN_REV
            & $PY "$R\tools\mtp_fetch.py" verify --out $MTPSRC
            if ($LASTEXITCODE -eq 0) {
                Run $PY @("$R\tools\mtp_pack.py", "--src", $MTPSRC, "--experts", $qt, "--out", "$MTPSRC\mtp-$qt.gguf"); $okQ = $true
            } else { Write-Host "MTP-веса пришли с ошибками - докачиваю ещё раз..." -ForegroundColor Yellow; Start-Sleep 5 }
        }
        if ($okQ) {
            Run $PY @("$R\tools\mtp_rt.py", "--gguf", "$MTPSRC\mtp-$qt.gguf", "--out", $MTPRT)
        } else {
            # официальные веса Qwen не скачались (часто VPN/прокси ломает докачку кусками) - берём MTP-слой, встроенный в файл модели (без интернета)
            Write-Host "Официальные MTP-веса Qwen не скачались по кускам (часто мешает VPN или прокси). Качаю готовый MTP Q8_0 одним файлом (2 ГБ, unsloth)..." -ForegroundColor Yellow
            $SIDE = Join-Path $SharedDir "mtp-Qwen4-35B-A3B-Q8_0.gguf"
            Get-File "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf" $SIDE 2006805984 "09ee7bbed8eb6e8108c4d5eadbfb34f24e899a74ebae65a6675e7b0d660d7cf6"
            & $PY "$R\tools\mtp_qwen4_rt.py" --gguf $SIDE --out $BUILTIN
            if ($LASTEXITCODE -eq 0 -and (Test-Path "$BUILTIN\experts.bin")) { $MTPRT = $BUILTIN }
            else { Write-Warning "MTP собрать не удалось - ставлю без него (модель будет работать, но медленнее). Пришли скриншот, если хочешь MTP."; $MTPRT = $null; $Mtp = "off" }
        }
    }
    if ($MTPRT -and $MTPRT -eq $BUILTIN) { $Mtp = "q8" }                     # встроенный MTP - 8-битный: флаг --mtp-q4 к нему не нужен
}

# ================================================================ 6. Loop
$LOOPF = $null
if ($Loop -eq "on") {
    Step "6. Loop-адаптер Strata (147 МБ)"
    $LOOPF = Join-Path $SharedDir "Qwen4-35B-A3B-Loop.safetensors"
    Get-File $LOOP_URL $LOOPF $LOOP_SIZE $LOOP_SHA
}

# ================================================================ 7. конфиги
Step "7. Конфиги под эту видеокарту"
$PROF = Join-Path $WorkDir "expert-profile.bin"
if (-not (Test-Path $PROF)) {      # стартовый профиль экспертов (какие эксперты нужны чаще); дальше сервер доучивает его сам
    try { Invoke-WebRequest "$RAW/profiles/expert-profile-qwen4-40x256.bin" -OutFile $PROF -UseBasicParsing } catch { Write-Host "стартовый профиль не скачался - сервер наберёт свой" }
}
$reserve = if ($vramGB -le 8.5) { 512 } elseif ($vramGB -le 12.5) { 768 } else { 1024 }
$prefill = if ($vramGB -le 6) { 1024 } else { 4096 }
$spec    = if ($vramGB -le 6) { 3 } else { 4 }

function Write-Cfg($path, [bool]$withLoop) {
    $a = @("--pack", $PACK, "--native", $TRUNK, "--native-dense-gguf", $TRUNK, "--ple-gguf", $PLE)
    if (Test-Path $PROF) { $a += @("--expert-profile", $PROF) }
    $a += @("--expert-cache", "auto", "--prefill", "$prefill", "--vram-reserve-mib", "$reserve", "--kv", "k8v4", "--max-context", "$Context")
    if ($MTPRT -and -not $withLoop) {
        $a += @("--mtp", $MTPRT, "--spec", "$spec", "--spec-min-p", "0.5")
        if ($Mtp -eq "q4") { $a += @("--mtp-q4", "proj") }
    } else { $a += @("--spec", "2") }
    if ($Context -gt 20480) { $a += @("--kv-resident", "20480", "--kv-grow") }
    $c = [ordered]@{
        exe = $ENGINE; args = $a; cwd = $R; tokenizer = "$PACK\tokenizer"
        model_name = "qwen4-35b-a3b-ud-q4_k_xl"; arch = "qwen4exp_q4_lite"     # это имя Strata знает: так включаются её правила для Qwen4 (MTP, Loop)
        log = (Join-Path $WorkDir $(if ($withLoop) { "engine-loop.log" } else { "engine.log" })); lib_dirs = $(if ($GPU -eq "amd") { @($ENGDIR, (Join-Path $ENGDIR "rocm\bin")) } else { @($ENGDIR) })
        backend = $(if ($GPU -eq "amd") { "hip" } else { "cuda" })
        port = $Port; host = "127.0.0.1"; open_browser = $false
        effort = $(if ($withLoop) { "low" } elseif ($Thinking -eq "on") { "medium" } else { "off" })
        thinking = $(if ($withLoop -or $Thinking -eq "on") { "on" } else { "off" })
        expert_profile_save = (Join-Path $WorkDir "expert-profile-learned.bin"); expert_profile_save_every = 10
    }
    if ($withLoop) { $c["qwen4_loop"] = $LOOPF; $c["loop_direct_t1"] = $true }   # сервер сам добавит --loop-adapter / --loop-passes 2 / --loop-coda
    [IO.File]::WriteAllText($path, ($c | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
    Write-Host "записан $path"
}
Write-Cfg (Join-Path $WorkDir "strata-run.json") $false
if ($LOOPF) { Write-Cfg (Join-Path $WorkDir "strata-run-loop.json") $true }
Write-Host "резерв VRAM $reserve МБ, prefill $prefill, spec $spec, kv k8v4"
} else {
# ================================================================ 4. конфиг llama.cpp: самые быстрые настройки
Step "4. Настройки llama.cpp под эту видеокарту"
$cores = (Get-CimInstance Win32_Processor | Measure-Object NumberOfCores -Sum).Sum; if (-not $cores) { $cores = 4 }
# --fit (по умолчанию в llama.cpp) сам кладёт в видеопамять столько слоёв и экспертов, сколько влезает, остальное - в ОЗУ;
# поэтому -ngl / --n-cpu-moe НЕ задаём (иначе подбор выключается). Запас 512 МБ вместо 1 ГБ = больше экспертов в VRAM.
$LA = @("-m", $SRC, "--alias", "qwen4-35b-a3b-ud-q4_k_xl", "--host", "127.0.0.1", "--port", "$Port",
        "-c", "$Context", "-fa", "auto", "--fit", "on", "--fit-target", "512", "--jinja", "-t", "$cores", "--parallel", "1")
if ($Mtp -eq "on") { $LA += @("--spec-type", "draft-mtp", "--spec-draft-n-max", $(if ($vramGB -ge 12) { "4" } else { "3" }), "--spec-draft-p-min", "0.5") }
if ($Thinking -eq "off") { $LA += @("--reasoning-budget", "0") }
[IO.File]::WriteAllText((Join-Path $WorkDir "llama-args.json"), (ConvertTo-Json @($LA)), (New-Object Text.UTF8Encoding $false))
Write-Host "записан $(Join-Path $WorkDir 'llama-args.json'): $($LA -join ' ')"
}

# ================================================================ 8. запуск и ярлыки
Step "8. Ярлыки запуска"
$starter = @'
# Запуск Qwen4 Uncensored. -Loop = режим Loop. Сначала закрывает уже запущенную копию этой модели (любой режим).
param([switch]$Loop)
$W = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfg = if ($Loop) { "$W\strata-run-loop.json" } else { "$W\strata-run.json" }
Get-CimInstance Win32_Process | Where-Object { $_.Name -in 'python.exe', 'strata.exe' -and $_.CommandLine -and $_.CommandLine.Contains($W) } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$Host.UI.RawUI.WindowTitle = "Qwen4 Uncensored $(if ($Loop) { 'LOOP' } else { 'MTP' }) - закрой окно, чтобы выключить"
$env:PYTHONUTF8 = "1"
Set-Location "__R__"
& "__R__\python\python.exe" "serve\server.py" --engine strata --config $cfg --port __PORT__
if ($LASTEXITCODE) { Read-Host "Сервер остановился с ошибкой. Enter - закрыть" }
'@
if ($VK) {
$starter = @'
# Запуск Qwen4 Uncensored на llama.cpp (Vulkan). Сначала закрывает уже запущенную копию на этом порту.
$W = Split-Path -Parent $MyInvocation.MyCommand.Path
Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'llama-server.exe' -and $_.CommandLine -and $_.CommandLine.Contains('--port __PORT__') } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$Host.UI.RawUI.WindowTitle = "Qwen4 Uncensored (llama.cpp Vulkan) - закрой окно, чтобы выключить"
$a = @(Get-Content "$W\llama-args.json" -Raw | ConvertFrom-Json)
& "__LS__" @a
if ($LASTEXITCODE) { Read-Host "Сервер остановился с ошибкой. Enter - закрыть" }
'@
$starter = $starter.Replace("__LS__", $LS).Replace("__PORT__", "$Port")
} else {
$starter = $starter.Replace("__R__", $R).Replace("__PORT__", "$Port")
}
[IO.File]::WriteAllText((Join-Path $WorkDir "start-qwen4.ps1"), $starter, (New-Object Text.UTF8Encoding $true))
$bat = Join-Path $WorkDir "start-qwen4.bat"
"@powershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0start-qwen4.ps1`"" | Set-Content -Encoding ASCII $bat
$batLoop = Join-Path $WorkDir "start-qwen4-loop.bat"
if ($LOOPF) { "@powershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0start-qwen4.ps1`" -Loop" | Set-Content -Encoding ASCII $batLoop }
try {
    $ws = New-Object -ComObject WScript.Shell
    $desk = [Environment]::GetFolderPath('Desktop')
    $lnk = $ws.CreateShortcut("$desk\Qwen4 Uncensored.lnk"); $lnk.TargetPath = $bat; $lnk.WorkingDirectory = $WorkDir; $lnk.WindowStyle = 7; $lnk.Save()
    Write-Host "Ярлык: Qwen4 Uncensored (быстрый режим, MTP)"
    if ($LOOPF) {
        $lnk = $ws.CreateShortcut("$desk\Qwen4 Uncensored LOOP.lnk"); $lnk.TargetPath = $batLoop; $lnk.WorkingDirectory = $WorkDir; $lnk.WindowStyle = 7; $lnk.Save()
        Write-Host "Ярлык: Qwen4 Uncensored LOOP (режим Loop; запуск одного ярлыка закрывает другой)"
    }
} catch { Write-Host "Ярлыки не создались, запускай $bat" }

Step "9. Первый запуск"
Start-Process $bat -WorkingDirectory $WorkDir -WindowStyle Minimized
Write-Host $(if ($VK) { "Жду загрузку модели (1-5 минут)..." } else { "Жду загрузку модели (первый раз 3-8 минут: таблица PLE кладётся в ОЗУ)..." })
$ok = $false
for ($i = 0; $i -lt 150; $i++) { Start-Sleep 5; try { $h = Invoke-RestMethod "http://127.0.0.1:$Port/health" -TimeoutSec 3; if ($h.loaded -or $h.status -eq "ok") { $ok = $true; break } } catch {} }
if ($ok) {
    $body = @{ model = "qwen4-35b-a3b-ud-q4_k_xl"; max_tokens = 200; messages = @(@{ role = 'user'; content = 'Write two sentences about the sea.' }) } | ConvertTo-Json -Depth 4
    try {
        $r = Invoke-RestMethod "http://127.0.0.1:$Port/v1/chat/completions" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 300
        Write-Host ("Модель ответила: {0}" -f $r.choices[0].message.content) -ForegroundColor Green
        if ($r.timings.predicted_per_second) { Write-Host ("Скорость: {0:N0} ток/с{1}" -f $r.timings.predicted_per_second, $(if ($VK) { "" } else { " (через 10-20 минут работы станет выше - сервер учит, какие эксперты держать в VRAM)" })) -ForegroundColor Green }
    } catch { Write-Warning "Сервер запущен, но тестовый запрос не прошёл: $($_.Exception.Message)" }
} else {
    Write-Warning "Модель не загрузилась за 12 минут. Открой окно сервера (в панели задач)$(if (-not $VK) { ' и лог: ' + (Join-Path $WorkDir 'engine.log') })"
}

Step "Готово"
Write-Host @"
Сервер:   http://127.0.0.1:$Port/v1   (OpenAI)   и   http://127.0.0.1:$Port   (Anthropic, для Claude Code)
Модель:   qwen4-35b-a3b-ud-q4_k_xl   ($Model)
Чат в браузере: http://127.0.0.1:$Port/
Запуск:   ярлык "Qwen4 Uncensored"$(if ($LOOPF) { ' или "Qwen4 Uncensored LOOP"' })   (выключить - закрыть окно сервера)

В чат-приложении поставь:
  контекстное окно = $Context
  максимум выходных токенов = $([math]::Min(65536, [int]($Context / 4)))
  API-ключ не нужен (если поле обязательное - любой текст)
"@ -ForegroundColor Green
if ($igpu) {
    Write-Host @"
Совет на +20-50% скорости: у тебя есть встроенная графика ($igpu).
Подключи монитор к разъёму на МАТЕРИНСКОЙ плате, а не к видеокарте, и перезагрузись:
Windows перестанет занимать видеопамять основной видеокарты, и туда влезет больше экспертов модели.
"@ -ForegroundColor Yellow
} else {
    Write-Host "Совет: закрой браузер/Discord/игры, пока работает модель - каждые свободные 500 МБ видеопамяти дают +5-10% скорости." -ForegroundColor Yellow
}
Start-Process explorer.exe $WorkDir
if (-not $Yes) { Read-Host "Нажми Enter, чтобы закрыть" | Out-Null }
