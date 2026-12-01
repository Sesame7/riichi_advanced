# Installing your own instance of Riichi Advanced

First: if you run into any issues with installation, feel free to open an [issue](https://github.com/EpicOrange/riichi_advanced/issues) or drop us a message on the [Discord](https://discord.gg/5QQHmZQavP)!

## Table of contents

- [Developer information](#developer-information)
- [Installing on Mac/Linux](#installing-on-mac-linux)
- [Installing on Windows](#installing-on-windows)
- [Troubleshooting](#troubleshooting)

## Installing on Mac/Linux

First, install Erlang/Elixir. Although the code was originally written for Elixir 1.14, you should probably install the newest version since we're slowly migrating to newer versions. As of writing, that's Elixir 1.19.

Highly recommend using [`asdf`](https://asdf-vm.com/guide/getting-started.html) to install Erlang/Elixir since it can manage different versions for you (similar to `pyenv` for `python`). This should also smooth over any OS-specific nonsense that comes with installations.

Otherwise, to install elixir (instructions taken from [here](https://elixir-lang.org/install.html)):

- (Mac) `brew install elixir`
- (Debian/Ubuntu)
  ```
  sudo add-apt-repository ppa:rabbitmq/rabbitmq-erlang
  sudo apt update
  sudo apt install git elixir erlang
  ```
- (Arch/Manjaro) `sudo pacman -S elixir`
- (Red Hat/Fedora) `sudo dnf --repo=rawhide install elixir elixir-doc erlang erlang-doc`
- (Nix) You (a nix user) probably have a preferred way to do this, but here are some options.
  + Put `elixir` in your `configuration.nix` package list
  + Or run `nix-shell -p elixir` to drop into a dev shell
  + Or run `nix-env -iA nixpkgs.elixir` (global, permanent)
  + You can also check out the nix flake solution in #150.

---

Besides Elixir, you'll also need `z3`, `jq`, `npm`, and the Rust toolchain.

- `z3` is used to solve for jokers in games with joker tiles.
- `jq` is used for constructing all rulesets and applying mods.
- `npm` is used only for a few Javascript packages (notably, a library used to let players swap tiles around in hand). However, it's a huge dependency for little benefit, so the plan is to Eventually™ replace it with something else, in order to remove `npm` as a dependency.
- Rust is used to implement fast tile checking, which is used everywhere in the game.

To install:

- (Mac) `brew install z3 jq npm rustup`
- (Debian/Ubuntu) `sudo apt install z3 jq npm rustup`
- (Arch/Manjaro) `sudo pacman -S z3 jq npm rustup`
- (Red Hat/Fedora) `sudo dnf install z3 jq npm rustup`
- (Nix) Same as above with `elixir`, but with `z3 jq npm rustup`

Then run:

    git clone "https://github.com/EpicOrange/riichi_advanced.git"
    cd riichi_advanced

    # Install Rust toolchain
    rustup default stable

    # Get locked dependencies
    mix deps.get --check-locked

    # Get Node dependencies
    (cd assets && npm ci)

    # Run epmd (Erlang Port Mapper Daemon) in the background 
    epmd -daemon

This should set it up so that the following command starts the server on <http://localhost:4001>.

    HTTP_PORT=4001 iex -S mix phx.server

If it asks if it can install Mix or rebar3, say yes. (These are build managers for Elixir.)

This should start the server while dropping you into an `iex` (Interactive Elixir) shell. The server should now be available at <http://localhost:4001>.

To exit the shell and stop the server, press `ctrl-c` twice in the `iex` shell. If you're messing with the code, there should be no need to stop the server, it should be able to live-reload all changes (except changes to `config/` files).

## Installing on Windows

There's two ways to install on Windows. One way is to use [WSL (Windows Subsystem for Linux)](https://learn.microsoft.com/en-us/windows/wsl/install) and then follow the Linux instructions above. The other way is to install [Chocolatey](https://chocolatey.org/install), which we'll discuss below.

So first install [Chocolatey](https://chocolatey.org/install). The installation wizard will prompt you to install `npm`. Do so since that is the easiest known way to install `npm`, which you'll need for Riichi Advanced.

You will need to restart your system after every step, because this is how Windows updates `%PATH%` globally. If you know of a way to update `%PATH%` without restarting, that'd be great to know! (join our [Discord](https://discord.gg/5QQHmZQavP))

Afterwards, open up Powershell and use Chocolatey to install all the dependencies. If it fails, you might need to run the terminal as administrator.

    choco install git elixir z3 jq npm rust

Then clone this repository, if you haven't already:

    git clone "https://github.com/EpicOrange/riichi_advanced.git"
    cd riichi_advanced

The following file should be manually patched to deal with Windows line endings. 

- Near the end of `\lib\riichi_advanced\game\mod_loader.ex`, the regex `Regex.replace(~r{^//.*|\s//.*|/\*[.\n]*?\*/}, json, "")` should be replaced with `Regex.replace(~r{^//.*|\s//.*|/\*[.\r\n]*?\*/}, Regex.replace(~r{\r\n}, json, "\n"), "")`.
 
Then set everything up

    # Get locked dependencies
    mix deps.get --check-locked

    # Get Node dependencies
    cd assets
    npm ci
    cd ..

    # Start the server
    $env:HTTP_PORT = "4001"
    & iex.bat -S mix phx.server

### Troubleshooting

**The compilation fails with some `get_in/1` error**

```
(CompileError) lib/riichi_advanced/game/game_state/rules.ex:24: undefined function get_in/1 (expected RiichiAdvanced.GameState.Rules to define such a function or for it to be imported, but none are available)
```

This seems like an old Elixir version problem (check with `elixir --version`).

---

**Could not start Hex**

```
Could not start Hex. Try fetching a new version with "mix local.hex" or uninstalling it with "mix archive.uninstall hex.ez"
```

Most likely due to build artifacts if you switched Elixir versions, or mismatched build tooling. Like it says, reinstall Hex with `mix local.hex`, then clean build artifacts with `mix clean`, then try running the server again (`HTTP_PORT=4001 iex -S mix phx.server`)

---

**I'm getting some other compile error**

That shouldn't happen, please open an [issue](https://github.com/EpicOrange/riichi_advanced/issues)!

---

**The server compiles but fails to run, I get an error that says `:eacces`**

```
** (EXIT) shutdown: failed to start child: {RiichiAdvancedWeb.Endpoint, :http}
** (EXIT) shutdown: failed to start child: :listener
** (EXIT) :eacces
```

The listener may lack permission to bind a privileged port. Set `HTTP_PORT` to an available unprivileged port.

    HTTP_PORT=4001 iex -S mix phx.server

---

**The browser cannot reach the server**

Use `http://` and the configured `HTTP_PORT`. From another device, use the server's LAN address. For a second instance on the same host, configure its own `HTTP_PORT`, `SESSION_COOKIE_KEY`, and `SECRET_KEY`.
