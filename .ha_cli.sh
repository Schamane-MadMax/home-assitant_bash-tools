#!/usr/bin/env bash
# Home Assistant CLI helper (REST) for HA OS / Terminal & SSH
# Requires: curl, jq, (optional) watch, grep, sed
#
# Configuration:
#   export HA_URL="http://<ha-ip>:8123"
#   export TOKEN="LONG_LIVED_ACCESS_TOKEN"
# Or store TOKEN in ~/.ha_token (chmod 600):
#   echo 'export TOKEN="...token..."' > ~/.ha_token

set -u

# -----------------------
# Defaults / Token loading
# -----------------------
export HA_URL="${HA_URL:-http://192.168.1.22:8123}"
[ -f "$HOME/.ha_token" ] && . "$HOME/.ha_token"

# -----------------------
# Internal helper: request with http status
# Usage: _ha_http "states/sensor.xyz"
# Output: body + "\nHTTPSTATUS:<code>\n"
# Always prints HTTPSTATUS line so parsing is stable.
# -----------------------
_ha_http() {
  local path="$1"

  if [ -z "${TOKEN:-}" ]; then
    printf "HTTPSTATUS:0\n"
    return 2
  fi

  curl -sS \
    -H "Authorization: Bearer $TOKEN" \
    -w "\nHTTPSTATUS:%{http_code}\n" \
    "$HA_URL/api/$path"
}

# -----------------------
# Internal helper: extract status and body
# -----------------------
_ha_status() { printf "%s" "$1" | sed -n 's/^HTTPSTATUS://p' | tail -n 1; }
_ha_body()   { printf "%s" "$1" | sed '/^HTTPSTATUS:/d'; }

# -----------------------
# Low-level getter with short error messages
# Usage: ha_get "states/<entity_id>"  (returns JSON body on success)
# -----------------------
ha_get() {
  local path="$1"
  local resp status body

  resp="$(_ha_http "$path")" || { echo "ERROR: request failed" >&2; return 1; }

  status="$(_ha_status "$resp")"
  body="$(_ha_body "$resp")"

  case "$status" in
    200) printf "%s" "$body"; return 0 ;;
    401) echo "ERROR: 401 UNAUTHORIZED (TOKEN?)" >&2; return 5 ;;
    404) echo "ERROR: 404 NOT FOUND ($path)" >&2; return 4 ;;
    0)   echo "ERROR: TOKEN not set (export TOKEN or ~/.ha_token)" >&2; return 2 ;;
    *)   echo "ERROR: HTTP $status ($path)" >&2; return 1 ;;
  esac
}

# -----------------------
# High-level helpers
# -----------------------
ha_state() {
  local ent="${1:?usage: ha state <entity_id>}"
  ha_get "states/$ent" | jq -r '.state'
}

ha_show() {
  local ent="${1:?usage: ha show <entity_id>}"
  ha_get "states/$ent" | jq -r '"\(.entity_id): \(.state) \(.attributes.unit_of_measurement // "")"'
}

ha_show2() {
  local ent="${1:?usage: ha show2 <entity_id>}"
  local resp status body

  resp="$(_ha_http "states/$ent")"
  status="$(_ha_status "$resp")"
  body="$(_ha_body "$resp")"

  case "$status" in
    200)
      printf "%s" "$body" | jq -r \
        '"\(.entity_id) | \(.attributes.friendly_name // "-") | \(.state) \(.attributes.unit_of_measurement // "")"'
      return 0
      ;;
    404) echo "$ent | NOT FOUND (404)"; return 4 ;;
    401) echo "$ent | UNAUTHORIZED (401) - TOKEN?"; return 5 ;;
    0)   echo "$ent | TOKEN not set"; return 2 ;;
    *)   echo "$ent | ERROR HTTP ${status:-?}"; return 1 ;;
  esac
}

ha_json() {
  local ent="${1:?usage: ha json <entity_id>}"
  ha_get "states/$ent" | jq
}

ha_attr() {
  local ent="${1:?usage: ha attr <entity_id> <attr>}"
  local attr="${2:?usage: ha attr <entity_id> <attr>}"
  ha_get "states/$ent" | jq -r --arg a "$attr" '.attributes[$a] // empty'
}

ha_exists() {
  local ent="${1:?usage: ha exists <entity_id>}"
  local resp status
  resp="$(_ha_http "states/$ent")"
  status="$(_ha_status "$resp")"
  [ "$status" = "200" ]
}

ha_find() {
  local pat="${1:-}"
  curl -sS -H "Authorization: Bearer $TOKEN" "$HA_URL/api/states" \
  | jq -r '.[].entity_id' \
  | grep -i -- "$pat"
}

ha_entities() {
  # list all entity_ids (one per line)
  curl -sS -H "Authorization: Bearer $TOKEN" "$HA_URL/api/states" | jq -r '.[].entity_id'
}

ha_match() {
  # usage: ha_match 'sensor.pf_*'  (bash glob pattern)
  local pattern="${1:?usage: ha match <glob_pattern>}"
  local e
  while IFS= read -r e; do
    [[ "$e" == $pattern ]] && echo "$e"
  done < <(ha_entities)
}

ha_showp() {
  # usage: ha showp 'sensor.pf_*'
  local pattern="${1:?usage: ha showp <glob_pattern>}"
  local matched=0
  while IFS= read -r e; do
    matched=1
    ha_show2 "$e"
  done < <(ha_match "$pattern")

  if (( matched == 0 )); then
    echo "$pattern | NO MATCH"
    return 4
  fi
}



ha_show_many() {
  # Supports wildcard patterns like sensor.energy_* by matching against HA entity_ids
  local args=("$@")
  local expanded=()

  # If any arg contains '*' or '?', expand against HA entities
  if printf '%s\n' "${args[@]}" | grep -qE '[\*\?]'; then
    local all
    all="$(curl -sS -H "Authorization: Bearer $TOKEN" "$HA_URL/api/states" \
      | jq -r '.[].entity_id' 2>/dev/null)"

    local a
    for a in "${args[@]}"; do
      if [[ "$a" == *"*"* || "$a" == *"?"* ]]; then
        # glob-style match in bash: [[ $str == pattern ]]
        while IFS= read -r e; do
          [[ "$e" == $a ]] && expanded+=("$e")
        done <<< "$all"
      else
        expanded+=("$a")
      fi
    done
  else
    expanded=("${args[@]}")
  fi

  local e
  for e in "${expanded[@]}"; do
    ha_show2 "$e" || true
  done
}


# Robust watch: works because we run "bash -lc" which sources this file.
# This avoids "function not found" inside watch subshell.
ha_watch() {
  local interval="${1:-1}"
  shift
  local script_path="${HOME}/.ha_cli.sh"

  watch -n "$interval" \
    "bash -lc 'source \"$script_path\" >/dev/null 2>&1; ha_show_many $*'"
}

ha_ping() {
  local code
  code="$(curl -sS -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $TOKEN" "$HA_URL/api/")"
  echo "HA_URL=$HA_URL  HTTP=$code"
}

# -----------------------
# Watch presets for energie_battery_spot_master.yaml
# -----------------------
ha_watch_spot() {
  local interval="${1:-2}"
  ha_watch "$interval" \
    sensor.batterie_automatik_status \
    sensor.strompreis_aktuell_spot_de \
    sensor.strompreis_aktuell_endkunde \
    binary_sensor.strompreis_ist_gunstig \
    binary_sensor.strompreis_ist_teuer \
    binary_sensor.spotladung_zeitfenster_aktiv \
    binary_sensor.spotladung_zeitbedingung_ok \
    binary_sensor.spotladung_huawei_device_id_gesetzt \
    binary_sensor.spotladung_netzbezug_unter_limit \
    binary_sensor.spotladung_batterie_braucht_ladung \
    binary_sensor.spotladung_erlaubt \
    sensor.batteries_state_of_capacity \
    sensor.pf_grid_import \
    sensor.pf_battery_power_signed \
    sensor.pf_battery_power_flow \
    sensor.spotladung_debug
}

ha_watch_flags() {
  local interval="${1:-2}"
  ha_watch "$interval" \
    input_boolean.batterie_preis_automatik \
    input_select.batterie_modus \
    input_boolean.battery_spot_enabled \
    input_boolean.battery_spot_kill_switch \
    input_select.battery_spot_rule \
    binary_sensor.strompreis_ist_gunstig \
    binary_sensor.strompreis_ist_teuer \
    binary_sensor.spotladung_zeitfenster_aktiv \
    binary_sensor.spotladung_zeitbedingung_ok \
    binary_sensor.spotladung_huawei_device_id_gesetzt \
    binary_sensor.spotladung_netzbezug_unter_limit \
    binary_sensor.spotladung_batterie_braucht_ladung \
    binary_sensor.spotladung_erlaubt
}

ha_watch_pf() {
  local interval="${1:-1}"
  ha_watch "$interval" \
    sensor.pf_pv_power \
    sensor.pf_house_load \
    sensor.pf_grid_import \
    sensor.pf_grid_export \
    sensor.pf_battery_power_signed \
    sensor.pf_battery_power_flow \
    sensor.pf_battery_power_card
}

ha_watch_price() {
  local interval="${1:-5}"
  ha_watch "$interval" \
    sensor.strompreis_aktuell_spot_de \
    sensor.strompreis_aktuell_endkunde_vorbereitet \
    sensor.strompreis_aktuell_endkunde \
    input_number.price_low \
    input_number.price_high \
    input_number.price_add_fixed \
    input_number.price_add_percent \
    input_number.price_vat
}

ha_watch_limits() {
  local interval="${1:-2}"
  ha_watch "$interval" \
    sensor.batteries_state_of_capacity \
    input_number.soc_target_lowprice \
    input_number.battery_charge_power_w \
    input_number.grid_import_limit_w \
    sensor.pf_grid_import \
    input_number.spot_charge_start_hour \
    input_number.spot_charge_end_hour \
    input_number.spot_renew_minutes
}

ha_watch_energy() {
  local interval="${1:-10}"
  ha_watch "$interval" \
    sensor.ed_solar_production \
    sensor.ed_grid_import \
    sensor.ed_grid_export \
    sensor.ed_battery_charge \
    sensor.ed_battery_discharge \
    sensor.pv_today \
    sensor.grid_import_today \
    sensor.grid_export_today \
    sensor.battery_charge_today \
    sensor.battery_discharge_today
}

# -----------------------
# Services (call)
# Usage: ha call <domain> <service> '<json>'
# -----------------------
ha_call() {
  local domain="${1:?usage: ha call <domain> <service> '<json>'}"
  local service="${2:?usage: ha call <domain> <service> '<json>'}"
  local payload="${3:-{}}"

  if [ -z "${TOKEN:-}" ]; then
    echo "ERROR: TOKEN not set" >&2
    return 2
  fi

  curl -sS \
    -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" \
    -d "$payload" \
    "$HA_URL/api/services/$domain/$service" | jq
}

# -----------------------
# Help + Dispatcher: `ha <cmd> ...`
# -----------------------
ha_help() {
  cat <<'HLP'
Home Assistant CLI helper (REST)

Config:
  export HA_URL="http://<ha-ip>:8123"     (default uses 192.168.1.22)
  export TOKEN="LONG_LIVED_ACCESS_TOKEN"
  or store token in ~/.ha_token (chmod 600)

Core commands:
  ha ping
  ha state <entity_id>
  ha show <entity_id>
  ha show2 <entity_id>
  ha json <entity_id>
  ha attr <entity_id> <attr>
  ha exists <entity_id>
  ha find <pattern>
  ha showp <glob_pattern>
      Show all entities matching a glob (e.g. sensor.pf_*)
  ha match <glob_pattern>
      List matching entity_ids only


Watch:
  ha watch <seconds> <entity1> [entity2 ...]
  ha watch spot [seconds]
  ha watch flags [seconds]
  ha watch pf [seconds]
  ha watch price [seconds]
  ha watch limits [seconds]
  ha watch energy [seconds]

Service calls:
  ha call <domain> <service> '<json>'
    Examples:
      ha call automation reload '{}'
      ha call script turn_on '{"entity_id":"script.spotladung_force_start"}'

Examples:
  ha show2 sensor.pf_house_load
  ha watch 1 sensor.pf_house_load sensor.pf_grid_import binary_sensor.spotladung_erlaubt
  ha watch spot 2
  ha watch pf 1
HLP
}

ha() {
  local cmd="${1:-help}"
  shift || true
  case "$cmd" in
    core|addons|supervisor|host|os|dns|network|hardware|info|jobs|mounts|multicast|observer|resolution|security|store|authentication|audio|backups|banner|cli|completion|available-updates|refresh-updates)
      command ha "$cmd" "$@"
      return $?
      ;;
    help|-h|--help) ha_help ;;
    ping)   ha_ping ;;
    state)  ha_state "$@" ;;
    show)   ha_show "$@" ;;
    show2)  ha_show2 "$@" ;;
    json)   ha_json "$@" ;;
    attr)   ha_attr "$@" ;;
    exists) ha_exists "$@" ;;
    find)   ha_find "$@" ;;
    showp)  ha_showp "$@" ;;
    match)  ha_match "$@" ;;
    watch)
      local preset="${1:-}"
      shift || true
      case "$preset" in
        spot)   ha_watch_spot   "${1:-2}" ;;
        flags)  ha_watch_flags  "${1:-2}" ;;
        pf)     ha_watch_pf     "${1:-1}" ;;
        price)  ha_watch_price  "${1:-5}" ;;
        limits) ha_watch_limits "${1:-2}" ;;
        energy) ha_watch_energy "${1:-10}" ;;
        *)
          # fallback: ha watch <seconds> <entities...>
          ha_watch "$preset" "$@"
          ;;
      esac
      ;;
    call)   ha_call "$@" ;;
    *) echo "Unknown command: $cmd" >&2; echo "Run: ha help" >&2; return 2 ;;
  esac
}
