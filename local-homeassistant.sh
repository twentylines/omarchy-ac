#!/usr/bin/env bash

readonly CONTAINER_NAME="omarchy-homeassistant"
readonly MANAGED_LABEL="io.omarchy.homeassistant-ac.managed"
readonly DATA_HOME="${XDG_DATA_HOME:-${HOME:-}/.local/share}"
readonly CONFIG_DIR="${DATA_HOME%/}/omarchy/homeassistant"
readonly OWNER_FILE="$CONFIG_DIR/.sai.homeassistant-ac.owner"

check_data_path() {
  if [[ "$DATA_HOME" != /* || "/$DATA_HOME/" == */../* || "$DATA_HOME" == *:* ||
        -L "$DATA_HOME/omarchy" || -L "$CONFIG_DIR" || "$CONFIG_DIR" -ef "$HOME" ]]; then
    fail "The local Home Assistant data path is unsafe."
  fi
}

owner_record() {
  stat --format='sai.homeassistant-ac local Home Assistant v1 %i' -- "$CONFIG_DIR"
}

verify_data_owner() {
  check_data_path
  if [[ ! -d "$CONFIG_DIR" || ! -O "$CONFIG_DIR" || -L "$OWNER_FILE" ||
        ! -f "$OWNER_FILE" || ! -O "$OWNER_FILE" ]] ||
      ! owner_record | cmp -s -- "$OWNER_FILE" -; then
    fail "Cannot verify ownership of $CONFIG_DIR. Local Home Assistant data was kept."
  fi
}

prepare_data() {
  check_data_path
  if [[ ! -e "$CONFIG_DIR" ]]; then
    mkdir -p -- "$DATA_HOME/omarchy" && mkdir -m 700 -- "$CONFIG_DIR" ||
      fail "The local Home Assistant data directory could not be created."
    (set -C; umask 077; owner_record > "$OWNER_FILE") ||
      fail "The local Home Assistant ownership marker could not be created."
  fi
  verify_data_owner
}

docker_exec() {
  "${docker_cmd[@]}" "$@"
}

inspect_container() {
  local state
  container_id="$(docker_exec container ls --all --no-trunc \
    --filter "name=^/${CONTAINER_NAME}$" --format '{{.ID}}')" ||
    fail "Docker could not check for the local Home Assistant container."
  [[ -n "$container_id" ]] || return 0
  [[ "$container_id" =~ ^[a-f0-9]{64}$ ]] ||
    fail "Docker returned an unexpected container ID."

  local format="{{ index .Config.Labels \"$MANAGED_LABEL\" }}|{{.State.Running}}"
  format+='{{range .Mounts}}{{if eq .Destination "/config"}}|{{.Type}}|{{.Source}}{{end}}{{end}}'
  state="$(docker_exec container inspect --format "$format" \
    "$container_id")" || fail "Docker could not inspect the local Home Assistant container."
  case "$state" in
    "true|true|bind|$CONFIG_DIR") running=true ;;
    "true|false|bind|$CONFIG_DIR") running=false ;;
    *) fail "Cannot verify the management label, state or data directory of $CONTAINER_NAME." ;;
  esac
}
