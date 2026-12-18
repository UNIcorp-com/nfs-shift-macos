# Need for Speed: SHIFT — macOS Apple Silicon Wrapper

Нативная `.app`-обёртка и рантайм-интерпозер (`libmetal_shader_fix.dylib`) для запуска **Need for Speed: SHIFT (2009)** на macOS Apple Silicon (M1/M2/M3/M4) без фризов, с полным экраном поверх полосы челки, рабочими тенями и ускоренной x87→SSE2 математикой под Rosetta 2.

> Файлы игры (`SHIFT.exe`, ресурсы) и сохранения не входят в репозиторий и не модифицируются на диске — все патчи применяются в памяти по точным сигнатурам.

## Быстрая установка (GitHub)

```bash
curl -fsSL https://raw.githubusercontent.com/UNIcorp-com/nfs-shift-macos/main/install.sh | bash
```

С параметрами (например, указать путь к игре и синхронизировать оба каталога `/Applications` и `~/Applications`):

```bash
curl -fsSL https://raw.githubusercontent.com/UNIcorp-com/nfs-shift-macos/main/install.sh | bash -s -- \
  --game-dir "$HOME/Games/NFS Shift/Need for Speed SHIFT" \
  --both \
  --shadows 2
```

Или локально из клона:

```bash
git clone https://github.com/UNIcorp-com/nfs-shift-macos.git
cd nfs-shift-macos
bash install.sh --both
```

## Требования

- macOS 12+ на Apple Silicon (M1–M4)
- Xcode Command Line Tools (`xcode-select --install`)
- Rosetta 2 (`softwareupdate --install-rosetta --agree-to-license`)
- Любой 32-bit/WoW64 Wine: GameMac Wine (`10000073`), CrossOver, Whisky, Kegworks или Wine Staging/Crossover
- Установленная копия `Need for Speed SHIFT` (`SHIFT.exe`, `d3dx9_41.dll`, `PhysX*.dll`)

`libMoltenVK.dylib` и `DXVK 1.10.3 (d3d9.dll)` подхватываются локально либо автоматически скачиваются с официальных GitHub-релизов при отсутствии. Иконка `.icns` извлекается напрямую из `SHIFT.exe`.

## Что делает `libmetal_shader_fix.dylib`

1. **Убирает периодические фризы по 1.25 с** — Wine выделяет host-memory буферы (`VK_EXT_external_memory_host`) с флагом `PROT_READ|PROT_WRITE|PROT_EXEC`. При обёртке через Metal `newBufferWithBytesNoCopy:` записи в RWX-страницы вызывают шторм SMC-исключений в `com.apple.rosetta.exceptionserver`. Хук `newBufferWithBytesNoCopy:length:options:deallocator:` снимает `PROT_EXEC` через постраничный `mprotect(PROT_READ|PROT_WRITE)`.
2. **Ускоряет CPU (x87 → SSE2 в памяти, 24 патча)** — `SHIFT.exe` собран MSVC 2008 на x87, который медленно эмулируется под Rosetta 2. Потокобезопасный патчер (с паузой потоков и проверкой EIP + 12-байтовых сигнатур) переводит на SSE2/GPR горячие ядра:
   - `SHIFT.exe` (21 ядро): `MatMul`, `Mat4x3`, `MatCopy`, `MatCopy64`, `Vec4Mul`, `Vec4InPlace`, `Vec3x3`, `InvPtInPlace`, `_CIsqrt`/`sqrt`, `Vec3Norm`, `Vec4Norm`, `PlaneFromPts`, `FrustumSphere`, `FrustumSphB`, `FrustumAABB12`/`16`, `UpdateBounds`, `QuatNorm`, `QuatToMat`, стерео-фильтры FMOD `LP2` и `Biquad`.
   - `d3dx9_41.dll` (3 ядра, поиск базы через `mach_vm_region`): копирование 16B-векторов и транспонирование матриц 4x4 в `ID3DXEffect`.
3. **Чинит MSL-шейдеры, тени и камеру из кокпита на Metal** — зажимает пустые `16384×16384` attachmentless-проходы DXVK/MoltenVK до `2048×2048` (устраняет сбой тайловой памяти AGX `0000010d:Internal Error`, из-за которого отваливались текстуры кокпита, зеркала и cubemap-отражения), защищает `1×1` HDR `Luminance_Convergence` от защёлкивания `NaN`/`FP16 +Inf` в середине/конце гонки (`fastMathEnabled = NO`, `fmin`/`fmax`, clamp `oC0`), дедуплицирует `[[texture(N)]]` (+16), алиасит `[[sampler(N)]]` и разводит коллизию `cbuffer_t`/`render_state_t` на `[[buffer(1)]]`.
4. **Настоящий полный экран + возврат из Dock** — скрытие Dock и MenuBar (`HideDock | HideMenuBar`) и чёрный бэкдроп поверх челки только при активном окне; на `Cmd+Tab` возвращается обычный уровень окна; защищает от схлопывания swapchain в `160x31`.
5. **Оптимизация Wine / MoltenVK / DXVK + 4 ГБ LAA** — включает `WINE_LARGE_ADDRESS_AWARE=1` и `d3d9.evictManagedOnUnlock = True` (убирает вытеснение текстур кокпита в 32-битном адресном пространстве с DLC и 4x MSAA без модификации `SHIFT.exe`), разблокированы все ядра CPU (`unset WINE_CPU_TOPOLOGY`), включён `WINEMSYNC=1`, отключены `MVK_CONFIG_PREFILL_METAL_COMMAND_BUFFERS=0` и `MVK_CONFIG_ALLOW_METAL_EVENTS=0`.

## Замеры (Apple M2 8-core, 1470×918, Alpental 12 машин)

| Конфигурация | Меню / Гараж | Стартовая решётка | Старт 12 машин | Фризы |
|---|---|---|---|---|
| База (без фиксов, тени выкл.) | ~45 fps | 21–24 fps | 21–24 fps | 1058–1294 ms каждые ~2.5 с |
| С обёрткой (тени `Medium = 2`, полный экран) | **60.0 fps** | **49–53 fps** | **37–41 fps** | **0** |
| С обёрткой (тени `Off = 0`, полный экран) | **60.0 fps** | **60.0 fps** | **43–47 fps** | **0** |

## Параметры `install.sh`

| Флаг | Назначение | По умолчанию |
|---|---|---|
| `--game-dir <path>` | Папка с `SHIFT.exe` | автопоиск в `~/Games/NFS Shift/...` |
| `--install-dir <path>` | Куда ставить `.app` | `/Applications` (или `~/Applications`) |
| `--both` | Поставить и синхронизировать в оба каталога | выкл. |
| `--wine <path>` | Путь к Wine | автопоиск |
| `--prefix <path>` | Путь к Wine prefix | автопоиск |
| `--shadows <0\|1\|2\|3>` | Качество теней (`0` выкл, `2` средние, `3` высокие) | `2` |
| `--resolution <WxH>` | Разрешение в `graphicsconfig.xml` | автоопределение под челку |
| `--no-sign` | Не подписывать ad-hoc `codesign` | подписывать |

## Удаление

```bash
bash uninstall.sh
```

Удаляет только `.app`-бандл(ы); `SHIFT.exe` и сохранения не затрагиваются.
