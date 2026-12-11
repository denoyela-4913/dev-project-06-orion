# shellcheck shell=bash
# Avertir quand un outil du poste n'a pas la version de la CI. Jamais bloquant : on peut essayer une nouvelle version sur
# le poste avant de la passer dans la CI. La référence est .github/workflows/ci.yml : aucune version n'est recopiée ici.
# À inclure avec `.`.

versions_workflow="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/.github/workflows/ci.yml"

# Version écrite dans ci.yml pour helm, kind ou terraform. Vide si elle n'y est pas.
ci_tool_version() {
  local action
  case $1 in
    helm) action=azure/setup-helm ;;
    kind) action=helm/kind-action ;;
    terraform) action=hashicorp/setup-terraform ;;
  esac
  awk -v action="uses: $action@" '
    index($0, action) { found = 1; next }
    found && /^ *(terraform_)?version:/ { sub(/^ *[a-z_]*: *v?/, ""); sub(/ .*/, ""); print; exit }
  ' "$versions_workflow"
}

local_tool_version() {
  local output
  case $1 in
    helm) output=$(helm version --short 2>/dev/null) ;;
    kind) output=$(kind version 2>/dev/null) ;;
    terraform) output=$(terraform version 2>/dev/null) ;;
  esac || return 0
  grep -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$output" | head -n 1 || true
}

# warn_tool_versions <helm|kind|terraform>...  Un outil absent n'est pas signalé ici : les scripts le font.
warn_tool_versions() {
  local tool here there
  for tool in "$@"; do
    command -v "$tool" >/dev/null || continue
    here=$(local_tool_version "$tool")
    there=$(ci_tool_version "$tool")
    if [[ -n $here && -n $there && $here != "$there" ]]; then
      echo "ATTENTION : $tool $here sur ce poste, la CI utilise $there (.github/workflows/ci.yml)." >&2
    fi
  done
}
