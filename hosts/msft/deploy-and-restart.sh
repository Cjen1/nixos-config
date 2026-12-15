#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
state="$HOME/.local/state/msft-deploy"
if [[ $# -eq 0 ]]; then
  install -d -m 700 "$state"
  tmux -L msft-deploy new-session -d -s deploy -c "$PWD" \
    bash hosts/msft/deploy-and-restart.sh --worker
  echo "Started. Follow with: tail -F $state/deploy.log"
  exit 0
fi
[[ $# == 1 && $1 == --worker ]] || { echo "Usage: $0" >&2; exit 64; }

exec >"$state/deploy.log" 2>&1
trap 'exit 129' HUP
trap 'echo "deploy exit=$?"' EXIT
echo "$(date -Is) starting deployment"
revision=$(git rev-parse HEAD)
upstream=$(git ls-remote --exit-code origin refs/heads/main)
changes=$(git status --porcelain)
if [[ -n $changes || $revision != "${upstream%%[[:space:]]*}" ]]; then
  echo "Refusing to deploy: local checkout must be clean and match origin/main."
  exit 1
fi

home-manager switch --flake ./hosts/msft
registry=$(nix eval --raw ./hosts/msft#homeConfigurations.cjen1-msft.config.home.sessionVariables.MSFT_FLEET_FILE)
names=$(jq -er 'keys[]' "$registry")
mapfile -t hosts <<< "$names"
"$HOME/.nix-profile/bin/msft-fleet-update" "${hosts[@]}"

for host in "${hosts[@]}"; do
  echo "Restarting $host"
  ssh -T -o BatchMode=yes "$host" python3 - "$host" "$revision" < hosts/msft/restart-copilotd.py
done
echo "Restarting WSL copilotd; Desktop owns its replacement"
python3 hosts/msft/restart-copilotd.py WSL "$revision"
