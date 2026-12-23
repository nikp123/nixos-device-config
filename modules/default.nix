{
  lib,
  stdenv,
  kernel,
  kernelModuleMakeFlags,
  moduleBuildDependencies ? kernel.moduleBuildDependencies,
}:

let
  kbuildDir = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";

  mkModule = { pname, subdir ? ".", extraFlags ? [ ] }:
    stdenv.mkDerivation {
      inherit pname;
      version = "${kernel.version}";

      src = ./.;
      hardeningDisable = [ "pic" ];
      nativeBuildInputs = moduleBuildDependencies;

      dontConfigure = true;

      buildPhase = ''
        runHook preBuild
        make -C ${kbuildDir} M=$PWD/${subdir} \
          ${lib.escapeShellArgs (kernelModuleMakeFlags ++ extraFlags)} modules
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        make -C ${kbuildDir} M=$PWD/${subdir} \
          ${lib.escapeShellArgs (kernelModuleMakeFlags ++ extraFlags)} \
          INSTALL_MOD_PATH=$out INSTALL_MOD_DIR=extra modules_install
        runHook postInstall
      '';

      meta = {
        description = "T95 Max out-of-tree kernel module (${pname})";
        license = lib.licenses.gpl2Plus;
        platforms = lib.platforms.linux;
      };
    };
in
{
  pwmclk = mkModule {
    pname = "h616-pwmclk";
    subdir = "pwmclk";
  };

  fd6551 = mkModule {
    pname = "fd6551";
    subdir = "fd6551";
  };

  brcmfmac = mkModule {
    pname = "brcmfmac-t95max";
    subdir = "brcmfmac/brcmfmac";
  };
}
