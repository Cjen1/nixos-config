src:
{ isRemote, lib, pkgs, ... }:
let
  extensions = pkgs.runCommand "review-runes-vsix" { nativeBuildInputs = [ pkgs.vsce ]; } ''
    export HOME="$TMPDIR"
    mkdir "$out"
    for name in semantic-views review-staging; do
      cp -r ${src}/"$name" .
      chmod u+w "$name"
      cp ${src}/LICENSE "$name/"
      (cd "$name" && vsce package --no-dependencies --allow-missing-repository --out "$out/$name.vsix")
    done
  '';
  installer = pkgs.writeShellApplication {
    name = "install-review-runes";
    text = ''
      root="$HOME/${if isRemote then ".vscode-remote" else ".vscode-server"}"
      shopt -s nullglob
      servers=("$root"/bin/*/bin/code-server "$root"/cli/servers/Stable-*/server/bin/code-server)
      ${lib.optionalString isRemote ''servers+=(/vscode/bin/linux-x64/*/bin/code-server)''}
      server=""
      for candidate in "''${servers[@]}"; do
        if [[ -x "$candidate" && "$candidate" -nt "$server" ]]; then
          server="$candidate"
        fi
      done
      if [[ -z "$server" ]]; then
        echo "No VS Code Server yet; open the workspace in VS Code and run install-review-runes." >&2
        exit 0
      fi
      "$server" --extensions-dir "$root/extensions" --force \
        --install-extension ${extensions}/semantic-views.vsix \
        --install-extension ${extensions}/review-staging.vsix
    '';
  };
in
{
  home.file = lib.genAttrs [
    ".copilot/skills/sem-review"
    ".agents/skills/sem-review"
    ".config/opencode/skills/sem-review"
  ] (_: { source = "${src}/skills/sem-review"; });
  home.packages = [ installer ];
  home.activation.installReviewRunes = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${installer}/bin/install-review-runes
  '';
}
