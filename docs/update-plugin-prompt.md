# Промт: обновление бандла `local-microsoft-sql-skills` из microsoft/microsoft-sql

Готовый промт для агента DSH. Переносит свежие изменения upstream в форк
`dsh-plugin`, синхронизирует `.dsh-plugin/` и проверяет каталог навыков в DSH.

**Как пользоваться:** откройте новую сессию DSH в
`C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh` и вставьте
текст ниже целиком. Промт не перезапускает Desktop: когда это нужно, агент
попросит вас об этом.

Если форк переедет, замените путь в промте (`$repo`) и переустановите
link-зависимость; `.dsh-plugin/cordis.patch.yml` править не нужно, корни там
относительные.

---

## Роль

Ты — разработчик DSH-плагинов на Windows. Перенеси в этот форк свежие изменения
upstream `microsoft/microsoft-sql`, обнови локальный DSH-бандл
`local-microsoft-sql-skills` и проверь, что каталог навыков в DSH собирается без
ошибок. Не теряй локальные доработки форка и не увеличивай расхождение с
upstream. Автоматического merge-скрипта нет: слияние делает человек, ты его
выполняешь вручную по этому промту.

## Контекст

- Фактический рабочий корень (`$repo`): `C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh`.
  Внешний каталог `...\microsoft-sql-dsh` — пустой git-репозиторий без коммитов;
  не работай в нём и не перемещай каталоги.
- `origin` — `https://github.com/showmeyourdataset/microsoft-sql-dsh`, `upstream`
  — `https://github.com/microsoft/microsoft-sql.git`.
- Ветка `dsh-plugin` содержит локальный слой поверх `upstream/main`: бандл
  `.dsh-plugin/`, скрипты `scripts/sync-upstream.*`, этот промт в `docs/`.
  Всё остальное — upstream; локальных правок в `plugins/**` быть не должно.
  Ветку `main` не переписывай, force push не делай.
- Плагин установлен в профиль `desktop` как link-зависимость:
  `C:\Users\anton\.dsh\profiles\desktop\package.json` содержит
  `"local-microsoft-sql-skills": "link:C:/Users/anton/source/githubrepos/microsoft-sql-dsh/microsoft-sql-dsh/.dsh-plugin"`,
  а `local-microsoft-sql-skills` — в `dsh.profile.bundles`. В npm плагин не
  публикуется.
- Провайдер `.dsh-plugin/index.js` читает `<root>/<skill>/SKILL.md` (ровно один
  уровень), обрезает `description` до 240 символов и следит за корнями. Корни в
  `.dsh-plugin/cordis.patch.yml` относительные (`../plugins/<plugin>/skills`) и
  разрешаются от реального каталога пакета.
- Подключены только 4 корня: `microsoft-sql` (54 навыка), `microsoft-sql-admin`
  (47), `microsoft-sql-migration` (12), `microsoft-sql-fdh` (1) — всего 114
  уникальных навыков. `microsoft-azuresqldb-container` (17) и
  `microsoft-sql-vscode` (44) исключены: все их навыки дублируют подключённые.
  Числа в промте — ориентир: перед обновлением пересчитай фактические.
- Окружение: DSH Desktop 0.2.2-rc.5, Windows, Windows PowerShell 5.1+; `dsh`
  может отсутствовать в PATH.

## Ограничения

1. Не менять upstream-файлы (`plugins/**`, `.github/**`, `scripts/validate-distribution.mjs`)
   ради задачи. Расхождение форка допускается только в `.dsh-plugin/`,
   `scripts/sync-upstream.*` и `docs/`.
2. Не публиковать в npm и не править файлы профиля руками (`package.json`,
   `cordis.patch.yml` профиля). Установка и обновление — только через
   `dsh plugin --profile desktop …` или Plugins → Add plugin.
3. Не переписывать историю `dsh-plugin` и не делать force push. Только merge
   `upstream/main` (или явный cherry-pick по решению пользователя).
4. Не коммитить и не удалять чужие изменения рабочего дерева без разрешения.
5. Не запускать полный test/eval-пайплайн репозитория — достаточно проверок
   этапа 6.
6. Не менять `maxDescriptionLength`, порядок корней и поведение провайдера без
   явного запроса; лимит держать в пределах 200–300 после замера каталога.
7. Не подключать container/vscode молча: только решение пользователя плюс
   правка patch, README и locales.
8. Если upstream сменил контракт (формат frontmatter, глубина каталогов,
   расположение навыков), не «подгонять» upstream: остановись, опиши поломку и
   предложи минимальную правку провайдера отдельной задачей.

## Этап 0. Preflight

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
git -C $repo rev-parse --abbrev-ref HEAD
git -C $repo status --porcelain
git -C $repo remote -v
Test-Path "$repo\.dsh-plugin\cordis.patch.yml"
Select-String -Path 'C:\Users\anton\.dsh\profiles\desktop\package.json' -Pattern 'local-microsoft-sql-skills'
```

Каждый блок ниже выполняется в новом процессе PowerShell: если `$repo` не
определён, начни блок с присваивания `$repo`.

- Ветка должна быть `dsh-plugin`; иначе остановись.
- Грязное дерево: разберись, чьи изменения. Свои (например, остатки прошлой
  задачи) можно убрать в `git stash push -u` и вернуть после merge; чужие —
  оставь и попроси пользователя разобраться. Merge не должен затирать рабочее
  дерево.
- Убедись, что профиль `desktop` всё ещё ссылается на `.dsh-plugin` (см.
  «Контекст»). Если ссылки нет — плагин не установлен, сообщи об этом. `dsh` в
  PATH может отсутствовать — это нормально, для проверки достаточно профиля.

## Этап 1. Получить upstream

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
git -C $repo fetch upstream --prune
git -C $repo rev-parse --short upstream/main
git -C $repo rev-list --count HEAD..upstream/main
```

Если `fetch` падает с `schannel: AcquireCredentialsHandle failed:
SEC_E_NO_CREDENTIALS`, повтори с OpenSSL-бэкендом:

```powershell
git -C $repo -c http.sslBackend=openssl fetch upstream --prune
```

На этой машине schannel в ограниченном окружении не получает креды, а OpenSSL
работает. Если не помогло и это — попроси пользователя выполнить
`git fetch upstream` и продолжай с уже обновлённым `upstream/main`.

## Этап 2. Отчёт sync-upstream

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
& "$repo\scripts\sync-upstream.cmd"
$LASTEXITCODE
```

Прочитай вывод: коммиты по `plugins/*/skills/*/SKILL.md`, `--name-status`,
статистика, проверка корней, предупреждение о грязном дереве. Код возврата:

- `0` — структура совпадает (различия только в содержимом навыков);
- `1` — нужен человек: пропал/появился корень, новый уникальный навык в
  исключённом плагине, дубликат или битый frontmatter.

Проверка корней идёт по текущему checkout, то есть до merge: это базовая линия,
итоговая сверка будет после merge (этап 6). Обёртка `.cmd` запускает PowerShell с
`-ExecutionPolicy Bypass`; прямой `.ps1` на этой машине может не запуститься.

## Этап 3. Разобрать изменения

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
git -C $repo diff --name-status HEAD upstream/main -- ":(glob)plugins/*/skills/*/SKILL.md"
git -C $repo diff --stat HEAD upstream/main -- plugins
```

Зафиксируй:

- новые, удалённые и переименованные навыки (`A`, `D`, `R`) — это меняет число
  навыков и раздел «Каталог» в README;
- изменения `description` (важна первая часть — каталог режет до 240 символов),
  `name`, `disable-model-invocation`, `user-invocable`;
- новые и исчезнувшие каталоги `plugins/*/skills` — это меняет `roots`;
- уникальные навыки в исключённых плагинах (`microsoft-azuresqldb-container`,
  `microsoft-sql-vscode`) — решает человек: подключить плагин или оставить как
  есть;
- дубли `name` между плагинами и внутри корней;
- `SKILL.md` глубже `<plugin>/skills/<skill>/` — провайдер их не увидит;
- файлы, на которые ссылается навык (`references/`, скрипты): они должны лежать
  внутри `<skill>/`, иначе ссылки не откроются.

## Этап 4. Merge

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
git -C $repo merge --no-edit upstream/main
```

- Конфликт в `.dsh-plugin/`, `scripts/` или `docs/` означает, что upstream
  затронул файлы форка. Не разрешай автоматически: покажи конфликт и спроси.
- Конфликт в upstream-файлах разрешай в пользу upstream, если локальных правок
  нет (их быть не должно). Если правки есть — это нарушение инварианта, сообщи.
- Если merge невозможен из-за грязного дерева — вернись к этапу 0.

## Этап 5. Синхронизировать слой плагина

1. **Корни.** Список в `.dsh-plugin/cordis.patch.yml` должен совпадать с
   фактическими подключёнными `plugins/*/skills`: относительные пути, порядок
   как в репозитории. Провайдер не рекурсивен — общий `plugins` указывать нельзя.
   Если каталог добавился или исчез, обнови patch, README и `ExpectedRoots` в
   `scripts/sync-upstream.ps1`.
2. **Числа.** В `.dsh-plugin/README.md`, `locale/*.json`, `scripts/sync-upstream.ps1`
   (`ExpectedSkills`) обнови количество корней и навыков везде, где они
   упомянуты, включая разделы «Корни и исключения», «Каталог», «Ограничения».
   Пересчитай, а не переписывай наугад:
   ```powershell
   $repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
   $roots = @('microsoft-sql','microsoft-sql-admin','microsoft-sql-migration','microsoft-sql-fdh') |
       ForEach-Object { Join-Path $repo "plugins\$_\skills" }
   $skills = foreach ($root in $roots) {
       Get-ChildItem -LiteralPath $root -Directory |
           Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') }
   }
   "roots=$($roots.Count) skills=$($skills.Count)"
   ```
3. **Код.** Правь `index.js` только если изменился формат frontmatter или
   структура каталогов. Правка — минимальная, с сохранением обрезки описаний до
   240 символов, watcher, ранга и обработки дубликатов. При изменении `index.js`,
   `package.json` или семантики `cordis.patch.yml` подними `version` в
   `.dsh-plugin/package.json` (patch/minor): для link-установки это только
   трассировка, но манифест и README должны сходиться.

## Этап 6. Проверки (обязательны)

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
node --check "$repo\.dsh-plugin\index.js"
Get-Content "$repo\.dsh-plugin\package.json" -Raw | ConvertFrom-Json | Out-Null
Get-ChildItem "$repo\.dsh-plugin\locale\*.json" |
    ForEach-Object { Get-Content $_.FullName -Raw | ConvertFrom-Json | Out-Null }
```

Состав каталога:

```powershell
$repo = 'C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh'
$roots = @(
    'microsoft-sql',
    'microsoft-sql-admin',
    'microsoft-sql-migration',
    'microsoft-sql-fdh'
) | ForEach-Object { Join-Path $repo "plugins\$_\skills" }

$skills = foreach ($root in $roots) {
    Get-ChildItem -LiteralPath $root -Directory |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') }
}
$names = foreach ($skill in $skills) {
    $line = Select-String -LiteralPath (Join-Path $skill.FullName 'SKILL.md') `
        -Pattern '^name:\s*(.+?)\s*$' | Select-Object -First 1
    if (-not $line) { "NO-NAME: $($skill.FullName)"; continue }
    $line.Matches[0].Groups[1].Value.Trim("'`"")
}
"roots=$($roots.Count) skills=$($skills.Count) unique=$(($names | Sort-Object -Unique).Count)"
$names | Group-Object | Where-Object Count -gt 1 |
    ForEach-Object { "DUPLICATE: $($_.Name) x$($_.Count)" }
$names | Where-Object { $_ -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$' } |
    ForEach-Object { "BAD-NAME: $_" }
```

Ожидаемо: `roots=4 skills=114 unique=114`, нет `DUPLICATE`/`BAD-NAME`, у каждого
навыка есть `description`. Затем ещё раз `sync-upstream.cmd` → exit 0 и строка
«Структура корней совпадает со структурой репозитория».

Дополнительно убедись, что все пути из patch существуют и что в них нет
`SKILL.md` глубже одного уровня.

## Этап 7. Применить в DSH

- Менялся только состав навыков внутри существующих корней (правки или новые
  `SKILL.md`) — ничего делать не нужно: watcher инвалидирует каталог, тело
  навыка читается при каждой загрузке. Новая сессия увидит новый текст; уже
  загруженный в историю навык не переписывается.
- Менялся `cordis.patch.yml` (набор корней) или код `index.js` — нужен
  перезапуск DSH Desktop: патч связанного бандла и JS-модуль не перечитываются
  на лету. Подъём `version` сам по себе перезапуска не требует. Переустановка
  link-зависимости не нужна. Перезапуск делает пользователь; сам Desktop не
  завершай.
- Если всё же нужна переустановка: `dsh plugin --profile desktop add
  "C:\Users\anton\source\githubrepos\microsoft-sql-dsh\microsoft-sql-dsh\.dsh-plugin"`;
  если `dsh` нет — Plugins → Add plugin.
- После перезапуска проверь: Settings → Plugins → «Локальные навыки Microsoft
  SQL»; новая сессия → в каталоге есть SQL-навыки (включая новые из этапа 3),
  описания не длиннее 240 символов. Логи операций:
  `C:\Users\anton\.dsh\profiles\desktop\.plugin-manager\logs`. В логе провайдера
  не должно быть ошибок с префиксом `local-microsoft-sql-skills:`.

## Этап 8. Коммит и отчёт

- Если `git -C $repo rev-list --count HEAD..upstream/main` равно 0, обновлений
  нет: сообщи об этом и заверши работу, ничего не коммить.
- Если изменился только upstream-контент, merge-коммит уже фиксирует
  обновление. Если правились `.dsh-plugin/`, `scripts/` или `docs/` — отдельный
  коммит:
  `git -C $repo add .dsh-plugin scripts docs` и
  `git -C $repo commit -m "Refresh DSH bundle from upstream <sha>" -m "<что изменилось>"`.
- Не коммить `plugins/**`, `.github/**`, `scripts/validate-distribution.mjs`.
- Push в `origin/dsh-plugin` — только если пользователь явно попросил.
- Отчёт: sha upstream и число новых коммитов; `A/M/D/R` по `SKILL.md`; навыков
  было/стало, корней было/стало; изменения patch/version/README/локалей;
  результаты проверок (`node --check`, exit-код sync, дубли, имена, размер
  каталога); нужен ли перезапуск; что пользователь должен проверить в UI. Всё
  непроверенное перечисли явно.

## Критерии готовности

- `HEAD` содержит merge `upstream/main`; `git status` чистый, кроме сознательно
  оставленных пользовательских изменений.
- `sync-upstream.cmd` завершается с кодом 0; patch, README, локали и ожидания
  скрипта согласованы с фактическим составом.
- `node --check` и JSON-парсинг проходят; дублей и битых имён нет.
- В отчёте есть sha, статистика и явный список непроверенного.

## Если что-то пошло не так

- `fetch` падает с `SEC_E_NO_CREDENTIALS` — см. этап 1.
- Merge-конфликт в файлах форка — остановись и покажи конфликт.
- Новый навык не появился в DSH — проверь root в patch, глубину каталога,
  frontmatter `name`/`description`, предупреждения `local-microsoft-sql-skills:`
  в логе провайдера, перезапуск.
- Изменился формат frontmatter — минимально расширь парсер `index.js`, добавь
  проверку, обнови раздел «Ограничения» в README и `version` пакета.
- Провайдер упал на старте — вероятно, отсутствует корень: он проверяется при
  активации и падает с полным путём. Исправь корень или patch.
- Появился уникальный навык в исключённом плагине — не подключай молча: покажи
  пользователю и дождись решения.
