# Bash completion for custom `ha` function (from ~/.ha_cli.sh)

_ha_comp_cache_file="${HOME}/.cache/ha_entities.cache"
_ha_comp_cache_ttl=30  # seconds

_ha__entities_cached() {
  local now ts age
  now=$(date +%s)

  if [[ -f "$_ha_comp_cache_file" ]]; then
    ts=$(stat -c %Y "$_ha_comp_cache_file" 2>/dev/null || echo 0)
    age=$((now - ts))
    if (( age <= _ha_comp_cache_ttl )); then
      cat "$_ha_comp_cache_file"
      return 0
    fi
  fi

  # Need TOKEN + HA_URL to fetch entities
  if [[ -z "${TOKEN:-}" || -z "${HA_URL:-}" ]]; then
    return 1
  fi

  mkdir -p "$(dirname "$_ha_comp_cache_file")" 2>/dev/null || true

  # Fetch entity ids; keep it quiet and resilient
  curl -sS -H "Authorization: Bearer $TOKEN" "$HA_URL/api/states" \
    | jq -r '.[].entity_id' 2>/dev/null \
    | sort -u \
    | tee "$_ha_comp_cache_file" 2>/dev/null

  return 0
}

_ha_comp_services_file="${HOME}/.cache/ha_services.cache"
_ha_comp_services_ttl=300  # 5 minutes

_ha__services_cached_json() {
  local now ts age
  now=$(date +%s)

  if [[ -f "$_ha_comp_services_file" ]]; then
    ts=$(stat -c %Y "$_ha_comp_services_file" 2>/dev/null || echo 0)
    age=$((now - ts))
    if (( age <= _ha_comp_services_ttl )); then
      cat "$_ha_comp_services_file"
      return 0
    fi
  fi

  if [[ -z "${TOKEN:-}" || -z "${HA_URL:-}" ]]; then
    return 1
  fi

  mkdir -p "$(dirname "$_ha_comp_services_file")" 2>/dev/null || true

  curl -sS -H "Authorization: Bearer $TOKEN" "$HA_URL/api/services" \
    | tee "$_ha_comp_services_file" 2>/dev/null

  return 0
}

_ha__domains_cached() {
  _ha__services_cached_json 2>/dev/null | jq -r '.[].domain' 2>/dev/null | sort -u
}

_ha__services_for_domain_cached() {
  local domain="$1"
  _ha__services_cached_json 2>/dev/null | jq -r --arg d "$domain" '
    .[] | select(.domain==$d) | .services | keys[]' 2>/dev/null | sort -u
}


_ha_completion() {
  local cur prev cmd
  COMPREPLY=()
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"
  cmd="${COMP_WORDS[1]}"

  local commands="help ping state show show2 json attr exists find watch call"

  # First argument: command
  if (( COMP_CWORD == 1 )); then
    COMPREPLY=( $(compgen -W "$commands" -- "$cur") )
    return 0
  fi

  case "$cmd" in
    help|ping)
      return 0
      ;;
    state|show|show2|json|exists)
      # Suggest entity IDs
      local ents
      ents="$(_ha__entities_cached 2>/dev/null)"
      COMPREPLY=( $(compgen -W "$ents" -- "$cur") )
      return 0
      ;;
    attr)
      if (( COMP_CWORD == 2 )); then
        local ents
        ents="$(_ha__entities_cached 2>/dev/null)"
        COMPREPLY=( $(compgen -W "$ents" -- "$cur") )
        return 0
      fi
      if (( COMP_CWORD == 3 )); then
        # Common attributes
        local attrs="friendly_name unit_of_measurement device_class state_class icon"
        COMPREPLY=( $(compgen -W "$attrs" -- "$cur") )
        return 0
      fi
      return 0
      ;;
    find)
      # free text pattern
      return 0
      ;;
    watch)
      # ha watch <seconds> <entities...>  OR ha watch <preset> [seconds]
      local presets="spot flags pf price limits energy"
      if (( COMP_CWORD == 2 )); then
        COMPREPLY=( $(compgen -W "$presets 1 2 3 5 10" -- "$cur") )
        return 0
      fi

      # If user chose preset, next arg is seconds
      if [[ "${COMP_WORDS[2]}" =~ ^(spot|flags|pf|price|limits|energy)$ ]]; then
        if (( COMP_CWORD == 3 )); then
          COMPREPLY=( $(compgen -W "1 2 3 5 10 15 30" -- "$cur") )
          return 0
        fi
        return 0
      fi

      # Otherwise: after seconds, complete entities
      if (( COMP_CWORD >= 3 )); then
        local ents
        ents="$(_ha__entities_cached 2>/dev/null)"
        COMPREPLY=( $(compgen -W "$ents" -- "$cur") )
        return 0
      fi
      ;;
    call)
      # ha call <domain> <service> '<json>'
      if (( COMP_CWORD == 2 )); then
        local doms
        doms="$(_ha__domains_cached 2>/dev/null)"
        COMPREPLY=( $(compgen -W "$doms" -- "$cur") )
        return 0
      fi
      if (( COMP_CWORD == 3 )); then
        local d="${COMP_WORDS[2]}"
        local svcs
        svcs="$(_ha__services_for_domain_cached "$d" 2>/dev/null)"
        COMPREPLY=( $(compgen -W "$svcs" -- "$cur") )
        return 0
      fi
      return 0
      ;;

  esac

  return 0
}

# register completion for function/command "ha"
complete -F _ha_completion ha
