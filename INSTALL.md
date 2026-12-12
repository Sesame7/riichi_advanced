# 局域网安装与更新

需要 Git、Erlang/OTP、Elixir、Node.js/npm、Rust/Cargo、jq 和 Z3。本机使用 OTP 27 和 Elixir 1.18。各平台的依赖安装方式见[上游安装说明](https://github.com/EpicOrange/riichi_advanced/blob/main/INSTALL.md)。

## 首次启动

```sh
git clone https://github.com/Sesame7/riichi_advanced.git
cd riichi_advanced
git remote add -t main upstream https://github.com/EpicOrange/riichi_advanced.git
mix deps.get --check-locked
npm ci --prefix assets
HTTP_PORT=4004 mix phx.server
```

同一局域网的设备可访问 `http://<主机IP>:4004/`。牌谱保存在 `priv/static/logs/`。本机已有的 `riichi-mobile-4004.service` 已启用免登录开机启动，无需再手动运行 `mix phx.server`。

## 在 main 上同步上游

```sh
git switch main
git pull --ff-only origin main
git fetch upstream
git merge upstream/main
mix deps.get --check-locked
npm ci --prefix assets
mix test
mix compile --force && mix esbuild riichi_advanced
systemctl --user restart riichi-mobile-4004.service
git push origin main
```

手动启动的实例可在终端停止后重新运行启动命令。
