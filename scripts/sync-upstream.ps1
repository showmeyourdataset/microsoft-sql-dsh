#requires -Version 5.1
<#
.SYNOPSIS
    Готовит отчёт об изменениях microsoft/microsoft-sql для ручного слияния в этот форк.

.DESCRIPTION
    Скрипт ничего не сливает и не коммитит: ни merge, ни cherry-pick, ни commit,
    ни push, и он не правит .dsh-plugin/cordis.patch.yml. Он добавляет remote
    upstream (если его нет), получает изменения, показывает затронутые SKILL.md
    и проверяет, что список корней в .dsh-plugin/cordis.patch.yml всё ещё
    соответствует каталогам plugins/*/skills и frontmatter навыков.

    Код возврата 1 означает, что нужен человек: пропал или появился корень,
    в исключённом плагине возник уникальный навык, обнаружен дубликат или
    битый frontmatter. Изменение только содержимого существующих навыков
    код возврата не меняет.

.PARAMETER UpstreamRemote
    Имя remote upstream. По умолчанию upstream.

.PARAMETER UpstreamUrl
    URL upstream. По умолчанию https://github.com/microsoft/microsoft-sql.git.

.PARAMETER UpstreamBranch
    Ветка upstream. По умолчанию main.

.PARAMETER ExcludedPlugins
    Плагины, которые сознательно не подключены к бандлу.

.PARAMETER ExpectedRoots
    Ожидаемое число корней; расхождение — предупреждение.

.PARAMETER ExpectedSkills
    Ожидаемое число навыков в настроенных корнях; расхождение — предупреждение.

.EXAMPLE
    scripts\sync-upstream.cmd
#>
[CmdletBinding()]
param(
    [string]$UpstreamRemote = 'upstream',
    [string]$UpstreamUrl = 'https://github.com/microsoft/microsoft-sql.git',
    [string]$UpstreamBranch = 'main',
    [string[]]$ExcludedPlugins = @('microsoft-azuresqldb-container', 'microsoft-sql-vscode'),
    [int]$ExpectedRoots = 4,
    [int]$ExpectedSkills = 114
)

$ErrorActionPreference = 'Stop'
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
}
catch {
    # Older hosts may not allow changing the console encoding; output still works.
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$packageDir = Join-Path $repoRoot '.dsh-plugin'
$patchFile = Join-Path $packageDir 'cordis.patch.yml'
$skillSpec = ':(glob)plugins/*/skills/*/SKILL.md'
$skillNamePattern = '^[a-z0-9]+(-[a-z0-9]+)*$'
$problems = New-Object System.Collections.ArrayList
$warnings = New-Object System.Collections.ArrayList

function Write-Head {
    param([string]$Text)
    Write-Host ''
    Write-Host "=== $Text ===" -ForegroundColor Cyan
}

function Add-Problem {
    param([string]$Text)
    [void]$problems.Add($Text)
    Write-Host "  [ОШИБКА] $Text" -ForegroundColor Red
}

function Add-Warning {
    param([string]$Text)
    [void]$warnings.Add($Text)
    Write-Host "  [ВНИМАНИЕ] $Text" -ForegroundColor Yellow
}

function Test-SamePath {
    param([string]$Left, [string]$Right)
    return [string]::Equals($Left.TrimEnd('\'), $Right.TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)
}

function Resolve-RootEntry {
    param([string]$Entry)
    if ([System.IO.Path]::IsPathRooted($Entry)) {
        return [System.IO.Path]::GetFullPath($Entry)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $packageDir $Entry))
}

function Find-ConfiguredRoot {
    param([string]$Path)
    foreach ($candidate in $script:configuredRoots) {
        if (Test-SamePath $candidate.Path $Path) { return $candidate }
    }
    return $null
}

function Read-SkillFrontmatter {
    param([string]$Path)
    $lines = [System.IO.File]::ReadAllLines($Path)
    if ($lines.Count -lt 3 -or $lines[0].Trim() -ne '---') { return $null }
    $end = -1
    for ($i = 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -eq '---') {
            $end = $i
            break
        }
    }
    if ($end -lt 0) { return $null }

    $name = $null
    $hasDescription = $false
    for ($i = 1; $i -lt $end; $i++) {
        $line = $lines[$i]
        if ($line -match '^name:\s*(.*)$') {
            $value = $Matches[1].Trim()
            if ($value.Length -ge 2 -and $value.StartsWith("'") -and $value.EndsWith("'")) {
                $value = $value.Substring(1, $value.Length - 2) -replace "''", "'"
            }
            elseif ($value.Length -ge 2 -and $value.StartsWith('"') -and $value.EndsWith('"')) {
                $value = $value.Substring(1, $value.Length - 2)
            }
            if ($null -eq $name) { $name = $value }
        }
        elseif ($line -match '^description:(.*)$') {
            $inline = $Matches[1].Trim()
            if ($inline -match '^[>|][-+]?$') {
                $j = $i + 1
                while ($j -lt $end) {
                    if ($lines[$j].Trim() -ne '' -and $lines[$j] -notmatch '^\s') { break }
                    if ($lines[$j].Trim() -ne '') { $hasDescription = $true }
                    $j++
                }
            }
            elseif ($inline -ne '') {
                $hasDescription = $true
            }
        }
    }

    return [pscustomobject]@{ Name = $name; HasDescription = $hasDescription }
}

function Get-RootSkills {
    param([string]$Root)
    $items = @()
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return $items }
    foreach ($directory in Get-ChildItem -LiteralPath $Root -Directory) {
        $file = Join-Path $directory.FullName 'SKILL.md'
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        $frontmatter = Read-SkillFrontmatter -Path $file
        $name = $null
        $hasDescription = $false
        if ($null -ne $frontmatter) {
            $name = $frontmatter.Name
            $hasDescription = $frontmatter.HasDescription
        }
        $items += [pscustomobject]@{
            File = $file
            Directory = $directory.FullName
            HasFrontmatter = ($null -ne $frontmatter)
            Name = $name
            HasDescription = $hasDescription
        }
    }
    return $items
}

# --- 1. git ---------------------------------------------------------------
$gitCommand = Get-Command git -ErrorAction SilentlyContinue
if (-not $gitCommand) {
    $candidates = @(
        'C:\Program Files\Git\cmd\git.exe',
        'C:\Program Files (x86)\Git\cmd\git.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd\git.exe')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            $env:PATH = (Split-Path -Path $candidate -Parent) + ';' + $env:PATH
            $gitCommand = Get-Command git -ErrorAction SilentlyContinue
            break
        }
    }
}
if (-not $gitCommand) {
    throw 'git не найден. Установите Git for Windows или добавьте git.exe в PATH.'
}
Write-Host "git: $($gitCommand.Source)"

if (-not (Test-Path -LiteralPath $patchFile)) {
    throw "Не найден $patchFile"
}

Push-Location -LiteralPath $repoRoot
try {
    # --- 2. upstream ------------------------------------------------------
    $remotes = @(& git remote)
    if ($remotes -notcontains $UpstreamRemote) {
        Write-Host "Добавляю remote '$UpstreamRemote' -> $UpstreamUrl"
        & git remote add $UpstreamRemote $UpstreamUrl
        if ($LASTEXITCODE -ne 0) { throw "git remote add завершился с кодом $LASTEXITCODE" }
    }

    Write-Host "Получаю изменения из $UpstreamRemote..."
    # Native stderr becomes an ErrorRecord under $ErrorActionPreference = Stop,
    # which would hide git's exit code and the SEC_E_NO_CREDENTIALS text.
    $savedErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $fetchOutput = & git fetch $UpstreamRemote --prune --quiet 2>&1
        $fetchCode = $LASTEXITCODE
        $fetchText = ($fetchOutput | Out-String)
        if ($fetchCode -ne 0 -and $fetchText -match 'SEC_E_NO_CREDENTIALS') {
            Write-Host 'schannel не получил креды; повторяю fetch с OpenSSL.' -ForegroundColor Yellow
            $fetchOutput = & git -c http.sslBackend=openssl fetch $UpstreamRemote --prune --quiet 2>&1
            $fetchCode = $LASTEXITCODE
            $fetchText = ($fetchOutput | Out-String)
        }
    }
    finally {
        $ErrorActionPreference = $savedErrorActionPreference
    }
    if ($fetchCode -ne 0) {
        throw "git fetch завершился с кодом $fetchCode`n$fetchText"
    }

    $target = "$UpstreamRemote/$UpstreamBranch"
    & git rev-parse --verify --quiet $target | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $savedErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $headRef = & git symbolic-ref --quiet --short "refs/remotes/$UpstreamRemote/HEAD" 2>$null
        }
        finally {
            $ErrorActionPreference = $savedErrorActionPreference
        }
        if ($LASTEXITCODE -eq 0 -and $headRef) {
            $target = $headRef.Trim()
        }
        else {
            throw "Не найдена ветка '$target'. Укажите её: -UpstreamBranch <name>."
        }
    }
    Write-Host "Сравниваю HEAD ($(& git rev-parse --short HEAD)) с $target ($(& git rev-parse --short $target))"

    # --- 3. commits -------------------------------------------------------
    Write-Head "Коммиты в $target, затрагивающие SKILL.md"
    $commits = @(& git log --oneline --no-decorate -n 20 "HEAD..$target" -- $skillSpec)
    if ($commits.Count -eq 0) {
        Write-Host 'Новых коммитов по SKILL.md нет.' -ForegroundColor Green
    }
    else {
        $commits | ForEach-Object { Write-Host "  $_" }
        $commitCount = (& git rev-list --count "HEAD..$target" -- $skillSpec).Trim()
        Write-Host "Всего коммитов: $commitCount (показаны последние 20)"
    }

    # --- 4. changed files -------------------------------------------------
    Write-Head 'Изменённые SKILL.md (по сравнению с текущей веткой)'
    $nameStatus = @(& git diff --name-status HEAD $target -- $skillSpec)
    if ($nameStatus.Count -eq 0) {
        Write-Host 'Файлы SKILL.md не отличаются.' -ForegroundColor Green
    }
    else {
        $nameStatus | ForEach-Object { Write-Host "  $_" }
    }

    Write-Head 'Статистика изменений'
    $stat = @(& git diff --stat HEAD $target -- $skillSpec)
    if ($stat.Count -eq 0) {
        Write-Host 'Изменений нет.' -ForegroundColor Green
    }
    else {
        $stat | ForEach-Object { Write-Host "  $_" }
    }

    # --- 5. skill roots ---------------------------------------------------
    Write-Head 'Проверка корней навыков и .dsh-plugin/cordis.patch.yml'

    $patchText = Get-Content -Raw -LiteralPath $patchFile
    $entries = @(
        [regex]::Matches($patchText, "(?m)^\s*-\s*'([^']+)'\s*$") |
            ForEach-Object { $_.Groups[1].Value }
    )
    if ($entries.Count -eq 0) {
        throw "В $patchFile не найдено ни одного пути roots."
    }

    $script:configuredRoots = @()
    foreach ($entry in $entries) {
        $script:configuredRoots += [pscustomobject]@{
            Entry = $entry
            Path = Resolve-RootEntry -Entry $entry
        }
    }

    $pluginsDir = Join-Path $repoRoot 'plugins'
    $actualRoots = @()
    if (Test-Path -LiteralPath $pluginsDir -PathType Container) {
        foreach ($plugin in Get-ChildItem -LiteralPath $pluginsDir -Directory) {
            $skillsDir = Join-Path $plugin.FullName 'skills'
            if (Test-Path -LiteralPath $skillsDir -PathType Container) {
                $actualRoots += [pscustomobject]@{
                    Plugin = $plugin.Name
                    Path = [System.IO.Path]::GetFullPath($skillsDir)
                }
            }
        }
    }

    Write-Host "Корней в patch: $($script:configuredRoots.Count); каталогов plugins/*/skills: $($actualRoots.Count)"
    Write-Host "Исключённые плагины: $($ExcludedPlugins -join ', ')"

    # 5a. configured roots exist
    $missingRoots = @()
    foreach ($configured in $script:configuredRoots) {
        if (Test-Path -LiteralPath $configured.Path -PathType Container) {
            $count = @(Get-RootSkills -Root $configured.Path).Count
            Write-Host ("  OK  {0}  ({1} навыков)" -f $configured.Entry, $count)
        }
        else {
            $missingRoots += $configured
            Add-Problem ("настроенный корень не существует: {0} -> {1}" -f $configured.Entry, $configured.Path)
        }
    }

    # 5b. no unknown plugins/*/skills outside configured and excluded
    foreach ($actual in $actualRoots) {
        if ($null -ne (Find-ConfiguredRoot -Path $actual.Path)) { continue }
        if ($ExcludedPlugins -contains $actual.Plugin) {
            Write-Host ("  --  {0} (исключён сознательно)" -f $actual.Plugin) -ForegroundColor DarkGray
            continue
        }
        Add-Problem ("новый каталог plugins/{0}/skills не описан в patch и не исключён; добавьте его в roots или в исключения" -f $actual.Plugin)
    }

    # 5c. configured skills: names, duplicates, descriptions
    $configuredSkills = @()
    foreach ($configured in $script:configuredRoots) {
        if (-not (Test-Path -LiteralPath $configured.Path -PathType Container)) { continue }
        $configuredSkills += Get-RootSkills -Root $configured.Path
    }

    $seenNames = @{}
    $noName = 0
    $noDescription = 0
    $badNames = @()
    foreach ($skill in $configuredSkills) {
        if ($null -eq $skill.Name -or $skill.Name -eq '') {
            $noName++
            Add-Problem ("нет name в frontmatter: {0}" -f $skill.File)
            continue
        }
        if ($skill.Name -notmatch $skillNamePattern) {
            $badNames += $skill.Name
            Add-Problem ("неверное имя навыка '{0}' (нужен kebab-case): {1}" -f $skill.Name, $skill.File)
        }
        if ($seenNames.ContainsKey($skill.Name)) {
            Add-Problem ("дубликат name '{0}': {1} и {2}" -f $skill.Name, $seenNames[$skill.Name], $skill.File)
        }
        else {
            $seenNames[$skill.Name] = $skill.File
        }
        if (-not $skill.HasDescription) {
            $noDescription++
            Add-Problem ("нет description в frontmatter: {0}" -f $skill.File)
        }
    }

    Write-Host ("Навыков в настроенных корнях: {0}; уникальных имён: {1}" -f $configuredSkills.Count, $seenNames.Count)
    if ($configuredSkills.Count -eq $seenNames.Count -and $noName -eq 0 -and $noDescription -eq 0) {
        Write-Host 'Дубликатов, навыков без name и description в настроенных корнях нет.' -ForegroundColor Green
    }

    # 5d. excluded plugins: no skill whose name is not configured
    $uniqueExcluded = @()
    foreach ($excludedPlugin in $ExcludedPlugins) {
        $excludedRoot = $actualRoots | Where-Object { $_.Plugin -eq $excludedPlugin }
        if ($null -eq $excludedRoot) {
            Write-Host ("  {0}: каталога plugins/{0}/skills нет" -f $excludedPlugin) -ForegroundColor DarkGray
            continue
        }
        $excludedSkills = Get-RootSkills -Root $excludedRoot.Path
        foreach ($skill in $excludedSkills) {
            if ($null -eq $skill.Name -or $skill.Name -eq '') {
                Add-Warning ("в исключённом плагине {0} нет name: {1}" -f $excludedPlugin, $skill.File)
                continue
            }
            if (-not $seenNames.ContainsKey($skill.Name)) {
                $uniqueExcluded += [pscustomobject]@{ Plugin = $excludedPlugin; Name = $skill.Name; File = $skill.File }
            }
        }
    }
    if ($uniqueExcluded.Count -eq 0) {
        Write-Host 'В исключённых плагинах нет навыков с уникальными именами: все дублируют подключённые.' -ForegroundColor Green
    }
    else {
        foreach ($item in $uniqueExcluded) {
            Add-Problem ("уникальный навык в исключённом плагине {0}: '{1}' ({2}) — решите, подключать ли плагин" -f $item.Plugin, $item.Name, $item.File)
        }
    }

    # 5e. expected counts are a hint, not a hard rule
    if ($script:configuredRoots.Count -ne $ExpectedRoots) {
        Add-Warning ("корней {0}, ожидалось {1}: обновите README и ожидания после решения" -f $script:configuredRoots.Count, $ExpectedRoots)
    }
    if ($configuredSkills.Count -ne $ExpectedSkills) {
        Add-Warning ("навыков {0}, ожидалось {1}: обновите README и ожидания после решения" -f $configuredSkills.Count, $ExpectedSkills)
    }

    # --- 6. working tree --------------------------------------------------
    $dirty = @(& git status --porcelain)
    if ($dirty.Count -gt 0) {
        Write-Host ''
        Write-Host 'Внимание: рабочее дерево не чистое. Закоммитьте или спрячьте изменения перед merge.' -ForegroundColor Yellow
        $dirty | Select-Object -First 10 | ForEach-Object { Write-Host "  $_" }
        if ($dirty.Count -gt 10) { Write-Host "  ... ещё $($dirty.Count - 10)" }
    }

    # --- 7. next steps ----------------------------------------------------
    Write-Head 'Дальнейшие действия (вручную)'
    Write-Host "  git diff HEAD $target -- `"$skillSpec`""
    Write-Host "  git merge $target"
    Write-Host '  или git cherry-pick <sha> для выборочного переноса'
    Write-Host 'После merge перезапустите DSH Desktop, только если менялся cordis.patch.yml или index.js;'
    Write-Host 'изменения существующих SKILL.md подхватываются без перезапуска.'

    if ($problems.Count -gt 0) {
        Write-Host ''
        Write-Host "Нужен человек: $($problems.Count) структурных проблем(ы). Скрипт ничего не менял." -ForegroundColor Red
        exit 1
    }

    Write-Host ''
    if ($warnings.Count -gt 0) {
        Write-Host "Структура корней совпадает со структурой репозитория ($($warnings.Count) предупреждений)." -ForegroundColor Green
    }
    else {
        Write-Host 'Структура корней совпадает со структурой репозитория.' -ForegroundColor Green
    }
    exit 0
}
finally {
    Pop-Location
}
