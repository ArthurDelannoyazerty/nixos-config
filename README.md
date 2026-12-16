# Install on a new machine

Install a fresh nixos system if not already done.

Connect to wifi :
```bash
nmcli device
nmcli connection show
nmcli radio
nmcli device wifi list
sudo nmcli device wifi connect "SSID_Name" password "Your_Password"
```

Then : 
```bash
# Clone the repo
nix-shell -p git
cd ~
git clone https://github.com/ArthurDelannoyazerty/nixos-config.git
cd nixos-config

# Set up the hardware config file (Replace <HOST> with the right folder, e.g., perso)
nixos-generate-config --show-hardware-config > ~/nixos-config/hosts/<HOST>/hardware-configuration.nix

# For every file change, add it to git
git add .
(git config --global user.name "USERNAME")
(git config --global user.email "EMAIL")
git commit -m "added hardware config file" 

# FIRST INSTALLATION ONLY (nh is not installed yet)
sudo nixos-rebuild switch --flake .#nixos-perso 
```

**After the first installation, you can simply use:**
```bash
nh os switch .
```

# Garbage Collector

`nh` provides a much safer and cleaner garbage collector. 

```bash
# Clean everything that is not the current system
nh clean all

# Or to keep the last 3 generations and everything younger than 7 days:
nh clean all --keep 3 --keep-since 7d
```

# Optimise
Compact current libs

```bash
nix-store --optimise
```

# Analyze build

With `nh`, **builds are automatically analyzed and displayed beautifully!** `nh` natively uses `nix-output-monitor` (nom) under the hood. You will automatically see the tree representation and build times when you run `nh os switch`.

If you just want to build a configuration (like the homelab) to check for errors/analyze it *without* applying it:
```bash
nh os build .#nixos-homelab
```

# For system update

Change this line in `flake.nix` to the right version :
```nix
nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
# Change also the home-manager "url" field to the right release
```

Do **NOT** change the line `system.stateVersion` !

Then update the flakes:
```bash
nix flake update

nh os boot .

reboot
```

Then push to github, pull to other computers and only run the `nh` command as flakes are updated from the flake.lock file



# For SSH connection with bitwarden
1. open Bitwarden, connect, settings -> activate ssh agent
2. in ~/.ssh/config :
```
Host nixos-homelab
	HostName nixos-homelab
	User arthur
	IdentityAgent ~/.bitwarden-ssh-agent.sock
```


# To add package

Rule of thumb:

- All CLI packages & system services (`starship`, `bat`, `eza`, `fzf`, `ffmpeg`, `python3`, `uv`, ...) 
	- $\Longrightarrow$  `modules/nixos/base.nix` (or `desktop.nix` / `server.nix` for special use)
- Only user config, dotfiles & desktop GUI apps (`programs.bash`, `programs.atuin`, `xdg.configFile`, `gtk`, `obsidian`, `kdenlive`, etc.)
	- $\Longrightarrow$  Home Manager (`modules/home/shell.nix` / `arthur-perso/home.nix`)
- Per-machine hardware/services (GPU drivers, TLP, homelab Docker services, host overrides) 
	- $\Longrightarrow$ `hosts/<machine>/configuration.nix`


# Nix Import Architecture

```bash
python scripts/nix-architecture.py
```
