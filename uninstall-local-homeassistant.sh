#!/usr/bin/env bash
set -euo pipefail

umask 077

if [[ -z "${HOME:-}" ]]; then
  echo "Local Home Assistant cleanup stopped: HOME is not set." >&2
  exit 2
fi

source "$(dirname -- "${BASH_SOURCE[0]}")/local-homeassistant.sh"

fail() {
  echo "Local Home Assistant cleanup stopped: $1" >&2
  exit 4
}

if (($# > 0)); then
  case "$1" in
    --help|-h)
      echo "Usage: uninstall-local-homeassistant.sh"
      echo "Removes only the plugin-managed local Home Assistant container and data."
      exit 0
      ;;
    *)
      echo "Local Home Assistant cleanup stopped: unknown option: $1" >&2
      exit 2
      ;;
  esac
fi

check_data_path
if [[ -e "$CONFIG_DIR" ]]; then
  verify_data_owner
fi

docker_bin="$(command -v docker || true)"
docker_cmd=()

if [[ -n "$docker_bin" ]]; then
  docker_cmd=("$docker_bin")
  if ! "${docker_cmd[@]}" info >/dev/null 2>&1; then
    if command -v pkexec >/dev/null 2>&1 && pkexec "$docker_bin" info >/dev/null 2>&1; then
      docker_cmd=(pkexec "$docker_bin")
    else
      echo "Local Home Assistant cleanup stopped: Docker is not available." >&2
      echo "No container or data was removed." >&2
      exit 3
    fi
  fi
else
  if [[ -e "$CONFIG_DIR" || -L "$CONFIG_DIR" ]]; then
    echo "Local Home Assistant cleanup stopped: Docker is not installed, so the container could not be checked." >&2
    echo "No local server data was removed." >&2
    exit 3
  fi
  echo "No plugin-managed local Home Assistant installation was found."
  exit 0
fi

inspect_container
if [[ -n "$container_id" ]]; then
  verify_data_owner
  if [[ "$running" == "true" ]]; then
    echo "Stopping the plugin-managed Home Assistant container…"
    docker_exec stop --time 60 "$container_id" >/dev/null
  fi
  docker_exec rm "$container_id" >/dev/null
  echo "Plugin-managed Home Assistant container removed."
fi

if [[ -e "$CONFIG_DIR" || -L "$CONFIG_DIR" ]]; then
  verify_data_owner
  echo "Removing plugin-managed Home Assistant data from $CONFIG_DIR…"
  rm -rf --one-file-system -- "$CONFIG_DIR"
  echo "Plugin-managed Home Assistant data removed."
elif [[ -z "$container_id" ]]; then
  echo "No plugin-managed local Home Assistant installation was found."
fi

echo "Docker, the Home Assistant image, and other containers were left untouched."
