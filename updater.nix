{
  lib,
  pkgs,
  inputs,
  self',
}: let
  excludePackages = [
    (baseNameOf ./.)
    "yot"
  ];

  isDerivation = pkg: builtins.isAttrs pkg && ((pkg ? type && pkg.type == "derivation") || (pkg ? drvPath));

  getDerivations = packages: let
    collectNames = prefix: attrs:
      lib.concatMap (
        name: let
          pkg = attrs.${name};
          fullName =
            if prefix == ""
            then name
            else "${prefix}.${name}";
          isDrv = builtins.tryEval (isDerivation pkg);
        in
          if !isDrv.success
          then []
          else if isDrv.value
          then [fullName]
          else if builtins.isAttrs pkg && !(pkg ? outPath)
          then collectNames fullName pkg
          else []
      ) (lib.attrNames attrs);
  in
    lib.sort lib.lessThan (collectNames "" packages);

  getPackageByPath = path: root: lib.foldl (acc: key: acc.${key}) root (lib.splitString "." path);

  isLocalPackage = _name: pkg: let
    version =
      pkg.version or (pkg.drvVersion or (
        if pkg ? src && pkg.src ? version
        then pkg.src.version
        else null
      ));
  in
    version == "local";

  isExcluded = name:
    (builtins.elem name excludePackages)
    || (builtins.any (ex: lib.hasPrefix (ex + ".") name) excludePackages);

  # Per-package update overrides live in passthru:
  #   updateVersion = "branch" (default) | "stable" | ...
  #   updateAttr = nested attribute holding src/version (default: package itself)
  packageUpdateAttr = name: let
    pkg = getPackageByPath name ourPackages;
    attr = pkg.passthru.updateAttr or null;
  in
    if attr != null
    then "${name}.${attr}"
    else name;

  packageUpdateVersion = name: let
    pkg = getPackageByPath name ourPackages;
  in
    pkg.passthru.updateVersion or "branch";

  ourPackages = self'.legacyPackages or {};
  allDerivations = getDerivations ourPackages;

  # Packages with a custom update script are updated by running it, since
  # nix-update cannot derive their upstream version from the src URL.
  updateScriptPackages =
    builtins.filter (
      name: let
        checked = builtins.tryEval (
          let
            script = (getPackageByPath name ourPackages).passthru.updateScript or null;
          in
            !(isExcluded name) && (builtins.isPath script || builtins.isString script)
        );
      in
        checked.success && checked.value
    )
    allDerivations;

  packageUpdateScriptPath = name: let
    script = (getPackageByPath name ourPackages).passthru.updateScript;
  in
    lib.removePrefix "${toString ./.}/" (toString script);

  # Packages whose evaluation fails are skipped instead of breaking the updater.
  packagesToUpdate =
    builtins.filter (
      name: let
        checked = builtins.tryEval (
          let
            pkg = getPackageByPath name ourPackages;
            notExcluded = !(isExcluded name);
            # Flake-input-backed packages cannot be bumped by nix-update;
            # bun-managed ones are refreshed by the bun.nix section, the rest
            # are updated with `nix flake update <input>`.
            notInputBacked = !(builtins.elem name flakeInputBackedNames);
            notUpdateScript = !(builtins.elem name updateScriptPackages);
            notLocal =
              if pkg ? version || pkg ? drvVersion
              then !(isLocalPackage name pkg)
              else true;
          in
            notExcluded && notInputBacked && notUpdateScript && notLocal
        );
      in
        checked.success && checked.value
    )
    allDerivations;

  localPackagesCount = builtins.length (
    builtins.filter (
      name: let
        checked = builtins.tryEval (
          let
            pkg = getPackageByPath name ourPackages;
            isLocal =
              if pkg ? version || pkg ? drvVersion
              then isLocalPackage name pkg
              else false;
          in
            !(isExcluded name) && isLocal
        );
      in
        checked.success && checked.value
    )
    allDerivations
  );

  includedNames = builtins.filter (name: !(isExcluded name)) allDerivations;
  excludedPackagesCount = builtins.length allDerivations - builtins.length includedNames;

  noVersionPackagesCount = builtins.length (
    builtins.filter (
      name: let
        pkg = getPackageByPath name ourPackages;
      in
        !(pkg ? version) && !(pkg ? drvVersion)
    )
    packagesToUpdate
  );

  bunNixFiles = dir: let
    entries = builtins.readDir "${toString ./.}/${dir}";
    matches = lib.filter (f: lib.match "(|.*-)bun\.nix" f != null) (lib.attrNames entries);
  in
    map (f: {
      out = f;
      lockRel =
        if lib.match ".*-bun\.nix" f != null
        then "${lib.head (lib.match "(.*)-bun\.nix" f)}/bun.lock"
        else "bun.lock";
    })
    matches;

  bunDepsPackages =
    builtins.filter (p: p.lock != null)
    (
      lib.concatMap (
        file: let
          dir = dirOf (lib.removePrefix "${toString ./.}/" (toString file));
          name = baseNameOf dir;
        in
          if !(inputs ? ${name})
          then []
          else
            map (entry: {
              inherit dir name;
              inherit (entry) out;
              lock =
                if builtins.pathExists "${inputs.${name}.outPath}/${entry.lockRel}"
                then "${inputs.${name}.outPath}/${entry.lockRel}"
                else null;
            })
            (bunNixFiles dir)
      )
      (lib.filter (lib.hasSuffix "package.nix") (lib.filesystem.listFilesRecursive ./packages))
    );

  flakeInputBackedNames =
    builtins.filter (
      name: let
        inputName = lib.last (lib.splitString "." name);
        srcCheck = builtins.tryEval (getPackageByPath name ourPackages).src.outPath;
      in
        inputs ? ${inputName}
        && srcCheck.success
        && srcCheck.value == inputs.${inputName}.outPath
    )
    includedNames;
  flakeInputBackedCount = builtins.length flakeInputBackedNames;

  # Successful runs stay quiet; stderr is forwarded so callers can show it on failure.
  quietBunUpdate = pkgs.writeShellScriptBin "quiet-bun-update" ''
    ${lib.getExe pkgs.bun2nix} "$@" > /dev/null
    exit $?
  '';

  npmDepsPackages =
    builtins.filter (p: p.lock != null)
    (
      map
      (file: let
        dir = dirOf (lib.removePrefix "${toString ./.}/" (toString file));
        name = baseNameOf dir;
        inputLock =
          if inputs ? ${name} && builtins.pathExists "${inputs.${name}.outPath}/package-lock.json"
          then "${inputs.${name}.outPath}/package-lock.json"
          else null;
        localLock =
          if builtins.pathExists "${toString ./.}/${dir}/package-lock.json"
          then "${toString ./.}/${dir}/package-lock.json"
          else null;
      in {
        inherit dir name;
        lock =
          if inputLock != null
          then inputLock
          else localLock;
      })
      (lib.filter (lib.hasSuffix "package.nix") (lib.filesystem.listFilesRecursive ./packages))
    );

  packageTimeoutSeconds = 900;
  nix-update = inputs.nix-update.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
    postPatch =
      (old.postPatch or "")
      + ''
        substituteInPlace nix_update/eval.py \
          --replace-fail '"--eval",' '"--eval",
            "--read-write-mode",'
        # Positions from another flake input (e.g. crane's mkCargoDerivation)
        # cannot be made repo-relative; keep them instead of failing the update.
        substituteInPlace nix_update/eval.nix \
          --replace-fail 'throw "''${file} is not in ''${outPath}"' 'pos'
      '';
  });

  # Successful runs stay quiet; stderr is forwarded so callers can show it on failure.
  quietNixUpdate = pkgs.writeShellScriptBin "quiet-nix-update" ''
    ${lib.getExe nix-update} "$@" > /dev/null
    exit $?
  '';
in
  pkgs.writeShellScriptBin "update-packages"
  # bash
  ''
    echo "Starting package updates..."
    echo ""

    COMMANDS=()
    PACKAGE_NAMES=()
    UPDATE_SCRIPT_FILES=()
    UPDATE_SCRIPT_NAMES=()

    package_timeout=${toString packageTimeoutSeconds}
    update_timeout="${lib.getExe' pkgs.coreutils "timeout"} --kill-after=30s ''${package_timeout}s"

    ${lib.concatStringsSep "\n" (
      map (
        name: ''
          UPDATE_SCRIPT_FILES+=("${packageUpdateScriptPath name}")
          UPDATE_SCRIPT_NAMES+=("${name}")
        ''
      )
      updateScriptPackages
    )}

    declare -A UPDATE_ATTRS=(
    ${lib.concatStringsSep "\n" (
      map (name: ''["${name}"]="${packageUpdateAttr name}"'') packagesToUpdate
    )}
    )
    declare -A UPDATE_VERSIONS=(
    ${lib.concatStringsSep "\n" (
      map (name: ''["${name}"]="${packageUpdateVersion name}"'') packagesToUpdate
    )}
    )

    for name in ${toString packagesToUpdate}; do
      nix_update_cmd="${lib.getExe quietNixUpdate}"
      cmd="cd $PWD && $update_timeout $nix_update_cmd --flake legacyPackages.${pkgs.stdenv.system}.''${UPDATE_ATTRS[$name]} --version=''${UPDATE_VERSIONS[$name]}"

      COMMANDS+=("$cmd")
      PACKAGE_NAMES+=("$name")
    done

    BUN_DIRS=()
    BUN_OUTS=()
    BUN_LOCKS=()
    BUN_NAMES=()
    ${lib.concatStringsSep "\n" (
      map (
        p: ''
          BUN_DIRS+=("${p.dir}")
          BUN_OUTS+=("${p.out}")
          BUN_LOCKS+=("${p.lock}")
          BUN_NAMES+=("${p.name}${lib.optionalString (p.out != "bun.nix") " (${p.out})"}")
        ''
      )
      bunDepsPackages
    )}

    NPM_DIRS=()
    NPM_LOCKS=()
    ${lib.concatStringsSep "\n" (
      map (
        p: ''
          NPM_DIRS+=("${p.dir}")
          NPM_LOCKS+=("${p.lock}")
        ''
      )
      npmDepsPackages
    )}

    total=''${#COMMANDS[@]}
    current=0
    success=0
    failed=0
    all_total=${toString (builtins.length allDerivations)}
    excluded_count=${toString excludedPackagesCount}
    flake_input_backed_count=${toString flakeInputBackedCount}
    local_count=${toString localPackagesCount}
    no_version_count=${toString noVersionPackagesCount}

    echo "=== Package Statistics ==="
    echo "Total packages: $all_total"
    echo "Excluded by list: $excluded_count"
    echo "Flake-input backed (skipped): $flake_input_backed_count"
    echo "Local packages (skipped): $local_count"
    echo "Packages without 'version' attr: $no_version_count"
    echo "Packages to update: $total"
    echo ""

    if [[ $total -eq 0 && ''${#UPDATE_SCRIPT_FILES[@]} -eq 0 ]]; then
      echo "No packages to update!"
      exit 0
    fi

    for i in "''${!COMMANDS[@]}"; do
      cmd="''${COMMANDS[$i]}"
      name="''${PACKAGE_NAMES[$i]}"
      current=$((current + 1))

      echo -n "[$current/$total] Updating $name..."

      log=$(${pkgs.coreutils}/bin/mktemp)

      if eval "$cmd" 2>"$log"; then
        echo " Success"
        success=$((success + 1))
      else
        echo " Failed"
        if [[ -s "$log" ]]; then
          ${pkgs.coreutils}/bin/tail -n 40 "$log" | ${pkgs.gnused}/bin/sed 's/^/    /'
        else
          echo "    (no stderr output)"
        fi
        failed=$((failed + 1))
      fi

      ${pkgs.coreutils}/bin/rm -f "$log"
    done

    script_total=''${#UPDATE_SCRIPT_FILES[@]}
    script_success=0
    script_failed=0

    if [[ $script_total -gt 0 ]]; then
      echo ""
      echo "=== Updating packages with updateScript ==="
      echo ""

      for i in "''${!UPDATE_SCRIPT_FILES[@]}"; do
        file="''${UPDATE_SCRIPT_FILES[$i]}"
        name="''${UPDATE_SCRIPT_NAMES[$i]}"
        script_current=$((i + 1))

        echo -n "[$script_current/$script_total] Updating $name..."

        log=$(${pkgs.coreutils}/bin/mktemp)

        if (cd "$PWD" && $update_timeout "$file") >/dev/null 2>"$log"; then
          echo " Success"
          script_success=$((script_success + 1))
        else
          echo " Failed"
          if [[ -s "$log" ]]; then
            ${pkgs.coreutils}/bin/tail -n 40 "$log" | ${pkgs.gnused}/bin/sed 's/^/    /'
          else
            echo "    (no stderr output)"
          fi
          script_failed=$((script_failed + 1))
        fi

        ${pkgs.coreutils}/bin/rm -f "$log"
      done
    fi

    bun_total=''${#BUN_DIRS[@]}
    bun_success=0
    bun_failed=0

    if [[ $bun_total -gt 0 ]]; then
      echo ""
      echo "=== Updating bun.nix dependencies ==="
      echo ""

      for i in "''${!BUN_DIRS[@]}"; do
        dir="''${BUN_DIRS[$i]}"
        out="''${BUN_OUTS[$i]}"
        lock="''${BUN_LOCKS[$i]}"
        name="''${BUN_NAMES[$i]}"
        bun_current=$((i + 1))

        echo -n "[$bun_current/$bun_total] Updating $name..."

        if [[ ! -f "$lock" ]]; then
          echo " Failed (lockfile not found in source of '$name')"
          bun_failed=$((bun_failed + 1))
          continue
        fi

        log=$(${pkgs.coreutils}/bin/mktemp)

        if (cd "$dir" && ${lib.getExe quietBunUpdate} -l "$lock" -o "$out") 2>"$log"; then
          if ${lib.getExe pkgs.nix} fmt -- "$dir/$out" >/dev/null 2>&1; then
            echo " Success"
          else
            echo " Success (unformatted)"
          fi
          bun_success=$((bun_success + 1))
        else
          echo " Failed (bun2nix)"
          if [[ -s "$log" ]]; then
            ${pkgs.coreutils}/bin/tail -n 20 "$log" | ${pkgs.gnused}/bin/sed 's/^/    /'
          else
            echo "    (no stderr output)"
          fi
          bun_failed=$((bun_failed + 1))
        fi

        ${pkgs.coreutils}/bin/rm -f "$log"
      done
    fi

    npm_total=''${#NPM_DIRS[@]}
    npm_updated=0
    npm_unchanged=0
    npm_failed=0

    if [[ $npm_total -gt 0 ]]; then
      echo ""
      echo "=== Updating npmDepsHash ==="
      echo ""

      for i in "''${!NPM_DIRS[@]}"; do
        dir="''${NPM_DIRS[$i]}"
        lock="''${NPM_LOCKS[$i]}"
        name="$(basename "$dir")"
        npm_current=$((i + 1))

        echo -n "[$npm_current/$npm_total] Updating $name npmDepsHash..."

        if [[ ! -f "$lock" ]]; then
          echo " Failed (package-lock.json not found in source of '$name')"
          npm_failed=$((npm_failed + 1))
          continue
        fi

        log=$(${pkgs.coreutils}/bin/mktemp)

        if ! new_hash=$(${lib.getExe pkgs.prefetch-npm-deps} "$lock" 2>"$log") || [[ -z "$new_hash" ]]; then
          echo " Failed (prefetch-npm-deps)"
          if [[ -s "$log" ]]; then
            ${pkgs.coreutils}/bin/tail -n 20 "$log" | ${pkgs.gnused}/bin/sed 's/^/    /'
          else
            echo "    (no stderr output)"
          fi
          ${pkgs.coreutils}/bin/rm -f "$log"
          npm_failed=$((npm_failed + 1))
          continue
        fi

        old_hash=$(sed -n 's/.*npmDepsHash = "\([^"]*\)".*/\1/p' "$dir/package.nix")

        if [[ "$new_hash" == "$old_hash" ]]; then
          echo " Up-to-date"
          npm_unchanged=$((npm_unchanged + 1))
        elif sed -i "s|npmDepsHash = \"[^\"]*\"|npmDepsHash = \"$new_hash\"|" "$dir/package.nix"; then
          echo " Success"
          npm_updated=$((npm_updated + 1))
        else
          echo " Failed (rewrite)"
          npm_failed=$((npm_failed + 1))
        fi

        ${pkgs.coreutils}/bin/rm -f "$log"
      done
    fi

    echo ""
    echo "=== Update Summary ==="
    echo "Successful: $success"
    echo "Failed: $failed"
    echo "Update scripts successful: $script_success"
    echo "Update scripts failed: $script_failed"
    echo "Skipped (local): $local_count"
    echo "Flake-input backed (skipped here): $flake_input_backed_count"
    echo "Excluded: $excluded_count"
    echo "Bun deps updated: $bun_success"
    echo "Bun deps failed: $bun_failed"
    echo "npmDepsHash updated: $npm_updated"
    echo "npmDepsHash up-to-date: $npm_unchanged"
    echo "npmDepsHash failed: $npm_failed"
    echo "Total: $all_total"
  ''
