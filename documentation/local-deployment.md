# 局域网部署与更新

准备 Erlang/Elixir、Node.js/npm、Rust/Cargo、`jq` 和 `z3`。首次安装后从局域网访问 `http://<主机 IP>:4004/`。

```sh
git clone --branch codex/downstream https://github.com/Sesame7/riichi_advanced.git
cd riichi_advanced
mix deps.get --check-locked
npm ci --prefix assets
HTTP_PORT=4004 SESSION_COOKIE_KEY=_riichi_advanced_4004 mix phx.server
```

更新现有实例前，先在独立工作树完成验证，记录 `git rev-parse HEAD`，确认当前没有进行中的牌局。随后在服务工作目录更新并启动。

```sh
systemctl --user stop riichi-mobile-4004.service
git pull --ff-only
mix deps.get --check-locked
npm ci --prefix assets
mix compile && mix esbuild riichi_advanced
systemctl --user start riichi-mobile-4004.service
curl -f http://127.0.0.1:4004/health
```

首次以终端命令启动的实例可用 `Ctrl-C` 停止，再执行相同的 Git 和构建步骤。保留原来的实例环境变量。需要回退时，停服后用 `git switch --detach <先前提交>` 切回并重新构建、启动，再次升级时切回 `codex/downstream`。

## iPhone 真机验收

在 Safari 和通过「添加到主屏幕」打开的 Web App 中分别执行。

- 设置昵称、语言和规则，关闭后重新打开首页。确认保存值能恢复。打开邀请地址时检查规则和房间码，并核对显式昵称与语言参数优先。
- 在局域网 HTTP 房间里复制邀请链接，切到信息或备忘录粘贴，再用另一设备打开。若系统限制一键复制，确认可选中并手动复制显示的地址。
- 三麻和四麻各开一局。测试普通选牌二次确认、手牌内拖动排序、拖到菜单等无效落点后的取消。
- 点击立直后依次选牌、改选和二次确认。检查听牌预览、一向听候选和估算未见枚数，并确认轻点或取消手势不会提前弃牌。
- 在选牌或拖动中旋转屏幕、切到后台并返回，检查连接恢复、提示清理和实际弃牌次数。横屏检查刘海附近的菜单和按钮命中范围。
