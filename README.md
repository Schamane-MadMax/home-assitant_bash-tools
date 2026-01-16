# 📘 home-assistant-bash-tools

Home Assistant CLI Helper (REST) – Bash Tools

A lightweight, Git-friendly Bash toolkit for **Home Assistant**, focused on fast CLI inspection,
live power/energy debugging, and clean automation workflows.

---

## 📂 Recommended Directory Layout

```text
$HOME/
├── .ha_token                         # Long-lived HA token (NOT in Git)
├── .profile                          # Sources the tools
│
└── home-assitant_bash-tools/         # Git repository
    ├── .git/
    ├── .ha_cli.sh                    # Main HA CLI
    ├── .ha_completion.bash           # Bash completion
    └── README.md
```

---

## ✨ Features

- Quick entity inspection (`state`, `show`, `show2`, `json`)
- Live watch dashboards in terminal
- Spot-price & battery logic debugging
- Wildcard & pattern matching (`sensor.pf_*`)
- Dynamic Bash completion:
  - Commands
  - Entity IDs
  - Domains & services
- Direct service calls from CLI
- Cached API calls for performance

---

## 🔧 Installation

### Clone repository

```bash
cd ~
git clone https://github.com/<you>/home-assitant_bash-tools.git
```

### Create token file (outside Git)

```bash
echo 'export TOKEN="LONG_LIVED_ACCESS_TOKEN"' > ~/.ha_token
chmod 600 ~/.ha_token
```

Optional custom HA URL:

```bash
echo 'export HA_URL="http://192.168.1.22:8123"' >> ~/.ha_token
```

### Source tools in `.profile`

```bash
[ -f "$HOME/home-assitant_bash-tools/.ha_cli.sh" ] && \
  . "$HOME/home-assitant_bash-tools/.ha_cli.sh"

[ -f "$HOME/home-assitant_bash-tools/.ha_completion.bash" ] && \
  . "$HOME/home-assitant_bash-tools/.ha_completion.bash"
```

Reload:

```bash
source ~/.profile
```

---

## 🚦 Quick Start

```bash
ha ping
ha show2 sensor.pf_house_load
ha watch spot 2
```

---

## 🔍 Entity Inspection

```bash
ha state sensor.pf_house_load
ha show2 sensor.pf_house_load
ha json sensor.pf_house_load
ha attr sensor.pf_house_load friendly_name
```

---

## 🔎 Finding & Pattern Matching

```bash
ha find pf_
ha match 'sensor.pf_*'
ha showp 'sensor.energy_*'
```

> Always quote patterns to prevent shell globbing.

---

## 👀 Live Watch (Terminal Dashboards)

```bash
ha watch spot 2
ha watch pf 1
ha watch flags 2
ha watch price 5
ha watch limits 2
ha watch energy 10
```

---

## ⚙️ Service Calls

```bash
ha call automation reload '{}'
ha call script turn_on '{"entity_id":"script.spotladung_force_start"}'
```

---

## ⌨️ Bash Completion

Press `<TAB>` after `ha`:

- commands
- entity IDs
- watch presets
- domains & services

Lists are cached automatically.

---

## 🔐 Security Model

- Tokens are never committed
- Token lives in `~/.ha_token` (`chmod 600`)
- Repo contains logic only

---

## 🧪 Tested Environment

- Home Assistant OS
- Terminal & SSH Add-on
- Huawei SUN2000 + Batteries
- aWATTar dynamic pricing
- Bash shell

---

## 📜 License

MIT
