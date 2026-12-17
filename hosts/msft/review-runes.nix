src:
{ isRemote, lib, pkgs, ... }:
let
  viewer = pkgs.runCommand "review-runes-viewer" { } ''
    mkdir -p "$out/skills"
    cd ${src}
    cp -r skills/review-diff{,-view} "$out/skills/"
    chmod u+w "$out/skills/review-diff-view"
    ln -s "$PWD"/{review-view,review-staging,semantic-views} "$out/"
    # Copying from the read-only store must leave runtime files replaceable.
    substituteInPlace "$out/skills/review-diff-view/open" \
      --replace-fail '    cp ' '    install -m600 ' \
      --replace-fail 'review-staging/review.js' 'review-staging/{review.js,difft-patch.py}'
  '';
  skills = [ "review-diff" "review-diff-view" ];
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
  home.file = lib.genAttrs (lib.concatMap
    (dir: map (skill: "${dir}/skills/${skill}") skills)
    [ ".copilot" ".agents" ".config/opencode" ]
  ) (name: { source = "${viewer}/skills/${baseNameOf name}"; });
  home.packages = [ installer ] ++ (with pkgs; [ nodejs_24 curl util-linux coreutils ]);
  home.activation.installReviewRunes = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${installer}/bin/install-review-runes
  '';
}
