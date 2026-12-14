{
  lib,
  stdenv,
  buildNpmPackage,
  importNpmLock,
  electron_44,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  nodejs,
}:

let
  packageJson = lib.importJSON ../package.json;

  # Plugin authoring sources are built during `npm run build`; they have
  # their own lockfiles and need their own dependency trees. Every plugin
  # links the generated plugin API (.sdk) as a file dependency, which does
  # not exist in a fresh checkout, so resolve it to a stub package instead.
  pluginIds = lib.attrNames (
    lib.filterAttrs (
      name: type: type == "directory" && builtins.pathExists (../plugins + "/${name}/package.json")
    ) (builtins.readDir ../plugins)
  );

  pluginApiStub = stdenv.mkDerivation {
    pname = "learnharness-plugin-api-stub";
    version = "1.0.0";
    dontUnpack = true;
    installPhase = ''
      mkdir -p $out
      printf '%s\n' '{"name":"learnharness-plugin-api","version":"1.0.0","private":true}' > $out/package.json
    '';
  };

  pluginModules =
    id:
    let
      deps = importNpmLock {
        npmRoot = ../plugins/${id};
        packageSourceOverrides."node_modules/learnharness-plugin-api" = pluginApiStub;
      };
      npmHook = importNpmLock.hooks.npmConfigHook;
    in
    stdenv.mkDerivation {
      pname = "learnharness-plugin-${id}-node-modules";
      version = "1.0.0";

      dontUnpack = true;
      npmDeps = deps;
      nativeBuildInputs = [
        nodejs
        nodejs.python
        npmHook
      ];

      postPatch = ''
        cp --no-preserve=mode ${deps}/package.json package.json
        cp --no-preserve=mode ${deps}/package-lock.json package-lock.json
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp package.json package-lock.json $out/
        if [ -d node_modules ]; then
          mv node_modules $out/
        fi
        runHook postInstall
      '';
    };

  # Install each plugin's dependencies into the source tree, then point the
  # API package at the freshly generated .sdk declarations (the stub only
  # exists so `npm install` can resolve the lockfile).
  installPluginDeps = id: ''
    echo "learnharness: installing dependencies for plugin ${id}"
    rm -rf plugins/${id}/node_modules plugins/${id}/.sdk
    cp -r ${pluginModules id}/node_modules plugins/${id}/node_modules
    chmod -R u+w plugins/${id}/node_modules
    ${lib.optionalString (((lib.importJSON (../plugins + "/${id}/package.json")).scripts or { }) ? sdk) ''
      (cd plugins/${id} && npm run sdk)
      rm -rf plugins/${id}/node_modules/learnharness-plugin-api
      ln -s ../.sdk plugins/${id}/node_modules/learnharness-plugin-api
    ''}
  '';
in
buildNpmPackage {
  pname = "learnharness";
  version = packageJson.version;

  src = ../.;

  npmDeps = importNpmLock { npmRoot = ../.; };
  npmConfigHook = importNpmLock.hooks.npmConfigHook;

  nativeBuildInputs = [
    makeWrapper
    copyDesktopItems
  ];

  env = {
    ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
    NEXT_TELEMETRY_DISABLED = "1";
  };

  preBuild = lib.concatMapStrings installPluginDeps pluginIds;

  postBuild = ''
    node scripts/build-server.mjs
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "learnharness";
      desktopName = "LearnHarness";
      comment = "An agent harness for efficient learning";
      exec = "learnharness";
      icon = "learnharness";
      categories = [ "Education" ];
      startupWMClass = "learnharness";
    })
  ];

  installPhase = ''
    runHook preInstall

    # Only the Electron shell and the curated server payload ship. The build
    # tree (node_modules, .next cache, plugin sources) stays out of the store.
    mkdir -p $out/share/$pname/resources/server
    cp package.json $out/share/$pname/package.json
    cp -r electron $out/share/$pname/electron
    cp -r .next/standalone $out/share/$pname/resources/server/standalone
    cp electron/server-title-guard.cjs $out/share/$pname/resources/server/server-title-guard.cjs

    # Stock Electron's resourcesPath is read-only and has no server/; point
    # the shell at the resources directory we just installed.
    substituteInPlace $out/share/$pname/electron/main.cjs \
      --replace-fail 'process.resourcesPath' "\"$out/share/$pname/resources\""

    makeWrapper ${electron_44}/bin/electron $out/bin/$pname \
      --add-flags $out/share/$pname \
      --set NODE_ENV production

    install -Dm444 build/icon.png \
      $out/share/icons/hicolor/512x512/apps/learnharness.png

    runHook postInstall
  '';

  meta = {
    description = "An agent harness for efficient learning, taking you from your current understanding to your goal";
    homepage = "https://github.com/amosblomqvist/learnharness";
    license = lib.licenses.agpl3Only;
    mainProgram = "learnharness";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
  };
}
