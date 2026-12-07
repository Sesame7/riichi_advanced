# 局域网部署与更新

下游分支 `codex/downstream` 主要维护标准三麻、四麻和常用 Mod。增强范围包括响应式牌桌与结算、触屏取消与二次确认、听牌和一向听辅助、和牌收益、局域网偏好与邀请、中文界面及原生计分练习。 [上游项目](https://github.com/EpicOrange/riichi_advanced) · [下游源码](https://github.com/Sesame7/riichi_advanced/tree/codex/downstream) · [AGPL-3.0](../LICENSE)

准备 Erlang/Elixir、Node.js/npm、Rust/Cargo、`jq` 和 `z3`。首次安装后从局域网访问 `http://<主机 IP>:4004/`。

```sh
git clone --branch codex/downstream https://github.com/Sesame7/riichi_advanced.git
cd riichi_advanced
mix deps.get --check-locked
npm ci --prefix assets
HTTP_PORT=4004 SESSION_COOKIE_KEY=_riichi_advanced_4004 mix phx.server
```

更新前在独立工作树验证，并用标签保留当前 `HEAD`。随后在服务工作目录快进更新。重启会结束实例中的对局。

```sh
systemctl --user stop riichi-mobile-4004.service
git pull --ff-only
mix deps.get --check-locked
npm ci --prefix assets
mix compile --force && mix esbuild riichi_advanced
systemctl --user start riichi-mobile-4004.service
curl -f http://127.0.0.1:4004/health
```

首次以终端命令启动的实例可用 `Ctrl-C` 停止，再执行相同的 Git 和构建步骤。保留原来的实例环境变量。需要回退时，停服后用 `git switch --detach <回退标签>` 切回，按该版本的锁文件恢复依赖，再重新编译并启动。再次升级时切回 `codex/downstream`。界面中的「源码」链接对应实际构建的提交。

## 维护范围

部署配置、界面和交互、学习辅助、房间便利功能、中文和练习入口分别保持小范围接入。优先复用原生规则、计分与回放，合并上游后以等价测试确认可移除的本地修复。下游问题在本地解决。准备反馈给上游时，先核对已有 Issue 和最小复现。

收益预览适用于支持的标准三麻、四麻配置，以已公开信息和普通荣和、自摸为前提。其他变种和上游实验功能沿用原版能力，未列入日常验收。

### 问题清单

- 下游牌河的横牌曾撑宽其他排，现按行计宽。复现时在第一排插入一张横牌，比较下一排普通牌的位置。 [牌河回归用例](../test/riichi_advanced/pond_component_test.exs)
- 上游默认三麻和四麻仍需补齐抢杠振听。自己舍过 9 筒，后来听 6／9 筒时，别家加杠 6 筒应禁止抢杠。下游保留现有规则修复。 [规则回归用例](../test/riichi_advanced/wait_preview_test.exs)
- 死听立直的 AI 行为已有上游记录，暂缓调整。 [Issue #33](https://github.com/EpicOrange/riichi_advanced/issues/33)
- 普通荣和的历史舍牌振听、公开宝牌计数、缺失 Mod 的预设防崩溃和二杯口符数均已由上游提供。 [#187](https://github.com/EpicOrange/riichi_advanced/pull/187) · [#189](https://github.com/EpicOrange/riichi_advanced/pull/189)

## iPhone 真机验收

在 Safari 和通过「添加到主屏幕」打开的 Web App 中分别执行。

- 设置昵称、语言和规则，关闭后重新打开首页。确认保存值能恢复。打开邀请地址时检查规则和房间码，并核对显式昵称与语言参数优先。
- 在局域网 HTTP 房间里复制邀请链接，切到信息或备忘录粘贴，再用另一设备打开。若系统限制一键复制，确认可选中并手动复制显示的地址。
- 三麻和四麻各开一局。测试普通选牌二次确认、手牌内拖动排序、拖到菜单等无效落点后的取消。
- 点击立直后依次选牌、改选和二次确认。检查听牌预览、一向听候选和估算未见枚数，并确认轻点或取消手势不会提前弃牌。
- 在选牌或拖动中旋转屏幕、切到后台并返回，检查连接恢复、提示清理和实际弃牌次数。横屏检查刘海附近的菜单和按钮命中范围。
