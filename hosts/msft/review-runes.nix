src:
{ isRemote, lib, pkgs, ... }:
let
  rev = "131284259e826ae80e3b65bd518e010bc5372bf5";
  difft = pkgs.rustPlatform.buildRustPackage {
    pname = "difftastic";
    version = "0.73.0-${builtins.substring 0 7 rev}";
    src = pkgs.fetchzip {
      url = "https://codeload.github.com/cjen1-msft/difftastic/tar.gz/${rev}";
      extension = "tar.gz";
      hash = "sha256-mzZP7ocHyiEi+9Ztz9wRmO3Xr9UHgMotvSK+tELbEVI=";
    };
    cargoHash = "sha256-k3GVmDcuxIktPWXigf+e/o54IMKBnXTk4A/AjSduN6U=";
    buildInputs = [ pkgs.rust-jemalloc-sys ];
    checkFlags = [ "--skip=options::tests::test_detect_display_width" ];
  };
  # Set the environment inside tmux, even when its server predates this profile.
  node = pkgs.writeShellScript "review-runes-node" ''
    export PATH="${lib.makeBinPath [ difft pkgs.python3 pkgs.git ]}:$PATH"
    export REVIEW_RUNES_DIFF=difftastic
    exec ${pkgs.nodejs_24}/bin/node "$@"
  '';
  viewer = pkgs.runCommand "review-runes-viewer" { } ''
    mkdir -p "$out/skills"
    cd ${src}
    cp -r skills/review-diff{,-view} "$out/skills/"
    chmod u+w "$out/skills/review-diff-view"
    ln -s "$PWD"/{review-view,review-staging,semantic-views} "$out/"
    # Copying from the read-only store must leave runtime files replaceable.
    substituteInPlace "$out/skills/review-diff-view/open" \
      --replace-fail '    cp ' '    install -m600 ' \
      --replace-fail 'review-staging/review.js' 'review-staging/{review.js,difft-patch.py}' \
      --replace-fail 'exec node server.js' 'exec ${node} server.js'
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
