# Shared, side-effect-free helpers for the operator scripts.

rakazo_env_value() {
  local env_file="$1"
  local key="$2"
  [[ -f "$env_file" ]] || return 0
  awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$env_file"
}

rakazo_normalize_path() {
  local input="$1"
  if realpath -m -- "$input" >/dev/null 2>&1; then
    realpath -m -- "$input"
    return
  fi

  [[ "$input" == /* ]] || return 1
  local IFS="/"
  local -a segments
  local -a clean=()
  read -r -a segments <<< "${input#/}"
  local segment
  for segment in "${segments[@]}"; do
    case "$segment" in
      ""|.) ;;
      ..)
        ((${#clean[@]} > 0)) || return 1
        unset 'clean[${#clean[@]}-1]'
        ;;
      *) clean+=("$segment") ;;
    esac
  done
  local output=""
  for segment in "${clean[@]}"; do output="${output}/${segment}"; done
  printf '%s\n' "${output:-/}"
}

rakazo_assert_within() {
  local base="$1"
  local candidate="$2"
  case "$candidate" in
    "$base"|"$base"/*) return 0 ;;
    *)
      echo "path escapes RAKAZO_BASE_DIR: $candidate (base: $base)" >&2
      return 1
      ;;
  esac
}
