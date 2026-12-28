#!/usr/bin/env bash
# DNF5 resolves first. Refuse changes beyond the exact approved RPM names.
remove_reviewed() {
  local name transaction
  local -a installed=()
  for name in "$@"; do
    if rpm -q --quiet "$name"; then installed+=("$name"); fi
  done
  if (( ! ${#installed[@]} )); then return; fi
  transaction="$(mktemp -d "$work/remove.XXXXXX")/transaction"
  dnf5 -y remove --no-autoremove --store="$transaction" -- "${installed[@]}" || return 1
  if ! jq -e --args '
      (.rpms | length > 0) and all(.rpms[];
        .action == "Remove" and
        (.nevra | sub("-[^-]+-[^-]+$";"") as $pkg | $ARGS.positional | index($pkg) != null))
    ' "${installed[@]}" < "$transaction/transaction.json" >/dev/null; then
    warn "Refusing unrelated package changes for ${installed[*]}"
    return 1
  fi
  sudo dnf5 -y replay "$transaction"
}
