{ lib, appimageTools, fetchurl, fetchFromGitHub, fetchFromGitea, writeShellScript, }:
let
  pname = "freecad-old";

  # Keep this AppImage pinned independently of freecad-sources.json. The
  # current FreeCAD package can therefore be updated without changing this
  # legacy version. Addon pins are still shared with the current package.
  version = "1.1.1cam+3";

  src = fetchurl {
    url = "https://github.com/Connor9220/FreeCAD/releases/download/1.1.1cam+3/FreeCAD_1.1.1cam+3-Linux-x86_64-py311.AppImage";
    sha256 = "f02b81edd6ea5d892dc762a13f806fe7979db32df72c57c0f8f756bf6348f445";
  };

  sources = lib.importJSON ./freecad-sources.json;

  appimageContents = appimageTools.extract { inherit pname version src; };

  # ---------------------------------------------------------------------------
  # Addons from https://wiki.knoxmakers.org/FreeCAD (NibblerBOT + Additional Addons)
  #
  # These are seeded/synced into the user's ~/.local/share/FreeCAD/Mod directory
  # by the launcher script below. They have to live there (writable, per-user)
  # rather than in the read-only Nix store because:
  #   - KM-FreeCAD self-updates: its Init.py overwrites its own addon directory
  #     with the latest GitHub zip on every FreeCAD start, and its install.py
  #     syncs the NibblerBOT tool library into ~/Documents/FreeCAD.
  #   - OpenTheme is a preference-pack addon; FreeCAD only discovers themes in
  #     the user Mod directory.
  # ---------------------------------------------------------------------------

  fetchAddon = name: pin:
    let
      args = {
        name = "freecad-addon-${name}";
        inherit (pin) owner repo rev;
        # Empty hash in the JSON means "not prefetched yet"; fakeHash makes the
        # build fail with the real hash in the error message.
        hash = if pin.hash == "" then lib.fakeHash else pin.hash;
      };
    in
    if pin.type == "codeberg"
    then fetchFromGitea (args // { domain = "codeberg.org"; })
    else fetchFromGitHub args;

  # Knox Makers addon for the NibblerBOT CNC. Seeded once; afterwards it keeps
  # itself synced with GitHub on every FreeCAD start, so this pin is only the
  # initial version.
  kmFreecad = fetchAddon "KM-FreeCAD" sources.kmFreecad;

  # Pinned addons: reinstalled into the user's Mod directory whenever the
  # pinned revision changes.
  pinnedAddons = lib.mapAttrs fetchAddon sources.addons;

  # FreeCAD 1.1+ (including this CAM+ build) keeps user data in a per-version
  # directory, e.g. ~/.local/share/FreeCAD/v1-1, and only uses the legacy
  # unversioned ~/.local/share/FreeCAD layout for profiles that predate it.
  # Only the leading digits of each component matter (strips "cam+N" suffixes).
  digits = s: lib.head (builtins.match "([0-9]+).*" s);
  versionedDir = "v${digits (lib.versions.major version)}-${digits (lib.versions.minor version)}";

  # Launcher that syncs the addons into the per-user Mod directory, then execs
  # the real (AppImage-wrapped) FreeCAD sitting next to it as .freecad-old-wrapped.
  launcher = writeShellScript "freecad-old-with-km-addons" ''
    set -eu

    base="''${FREECAD_USER_DATA:-''${XDG_DATA_HOME:-$HOME/.local/share}/FreeCAD}"

    # sync_addon <mod_dir> <name> <store path>
    #
    # Pinned addons: reinstall only when the pinned store path changes.
    # (A .nix-pin stamp inside the addon records the installed pin; if the
    # Addon Manager removes or reinstalls the addon, the pinned version is
    # restored on the next launch.)
    sync_addon() {
      mod_dir="$1"
      name="$2"
      store="$3"
      stamp="$mod_dir/$name/.nix-pin"
      if [ ! -f "$stamp" ] || [ "$(cat "$stamp")" != "$store" ]; then
        rm -rf "$mod_dir/''${name:?}"
        cp -r --no-preserve=mode,ownership "$store" "$mod_dir/$name"
        printf '%s\n' "$store" > "$stamp"
      fi
    }

    # sync_mod_dir <mod_dir>
    sync_mod_dir() {
      mod_dir="$1"
      mkdir -p "$mod_dir"

      # KM-FreeCAD: seed once, never overwrite afterwards -- the addon keeps
      # itself up to date from GitHub on every FreeCAD start.
      if [ ! -e "$mod_dir/KM-FreeCAD" ]; then
        cp -r --no-preserve=mode,ownership ${kmFreecad} "$mod_dir/KM-FreeCAD"
      fi

      ${lib.concatStringsSep "\n      " (lib.mapAttrsToList
        (name: addonSrc: ''sync_addon "$mod_dir" "${name}" "${addonSrc}"'')
        pinnedAddons)}
    }

    # Versioned layout used by this FreeCAD version (created if missing)...
    sync_mod_dir "$base/${versionedDir}/Mod"
    # ...plus the legacy unversioned layout, if this machine already has one.
    if [ -d "$base/Mod" ]; then
      sync_mod_dir "$base/Mod"
    fi

    # Both AppImages advertise the same application identity. Use a distinct
    # X11 resource name so Plasma associates this version with its own desktop
    # entry instead of letting it claim windows from the current version.
    # X11 is required because the Wayland app_id is hard-coded in FreeCAD.
    export QT_QPA_PLATFORM=xcb
    export RESOURCE_NAME=freecad-old

    here="$(dirname "$(readlink -f "$0")")"
    exec "$here/.freecad-old-wrapped" "$@"
  '';
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    # Hide the real binary behind the addon-syncing launcher.
    mv $out/bin/freecad-old $out/bin/.freecad-old-wrapped
    install -Dm555 ${launcher} $out/bin/freecad-old

    install -Dm444 ${appimageContents}/org.freecad.FreeCAD.desktop \
      $out/share/applications/freecad-old.desktop
    install -Dm444 ${../assets/freecad-blue.svg} \
      $out/share/icons/hicolor/scalable/apps/freecad-old.svg
    substituteInPlace $out/share/applications/freecad-old.desktop \
      --replace-fail 'Exec=AppRun' 'Exec=freecad-old' \
      --replace-fail 'Icon=org.freecad.FreeCAD' 'Icon=freecad-old' \
      --replace-fail 'StartupWMClass=FreeCAD' 'StartupWMClass=freecad-old' \
      --replace-fail 'Name=FreeCAD' 'Name=FreeCAD (old)'
  '';

  meta = {
    description = "3D Parametric Modeler (legacy AppImage)";
    homepage = "https://github.com/FreeCAD/FreeCAD";
    downloadPage = "https://github.com/FreeCAD/FreeCAD/releases";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "freecad-old";
  };
}
