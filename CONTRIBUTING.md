# Contributing

Thanks for taking a look. Issues and pull requests are both welcome.

## 中文

欢迎提 issue 和 PR。提交前请确认：

1. **先说场景**。描述你的机型和显示器（例如「M2 Mac mini + DELL U2720Q」）以及期望的行为，
   显示器相关的 bug 常常与具体硬件有关。
2. **附上 `RotateMate status` 的输出**，它能一次性说明方向、分辨率、位置和显示器 id。
3. **改动请聚焦**。一个 PR 解决一个问题，方便 review。
4. **提交信息**用中文或英文都可以，建议 `type: subject` 形式，例如
   `fix: keep display origin after rotating portrait → landscape`。

## English

1. **Describe the setup** — machine, macOS version and display model. Display bugs are usually
   hardware-specific, so `RotateMate status` output helps a lot.
2. **Keep changes focused** — one concern per pull request.
3. **Commit messages** — `type: subject`, for example
   `feat: add --allow-internal flag`.

## License of contributions

By opening a pull request you agree that your contribution is released under the MIT license
(see [LICENSE](LICENSE)).

## Build & test

```bash
./build.sh                      # build the app bundle
./build.sh --install            # build and install to /Applications
RotateMate.app/Contents/MacOS/RotateMate selftest   # verify status item, menu, hotkey
```

There is no test suite yet; `selftest` plus a manual rotation check is the current baseline. Two debug
helpers make display bugs reproducible without a mouse: `render-ui out.png` draws the settings window
offscreen, and `menu-dump --click N` replays clicking the N-th resolution item.
