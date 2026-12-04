{
  yaziPlugins,
  fetchFromGitHub,
  lib,
}: let
  src = fetchFromGitHub {
    owner = "alberti42";
    repo = "faster-piper.yazi";
    rev = "64adcc28fb17643f9c6ad36c366780a11da43105";
    hash = "sha256-oTISgTkX2RjAN5CYiK/YRaXKd5+/9fGobxtMsOR1Vqg=";
  };

  version = "unstable-${lib.substring 0 7 src.rev}";
in
  yaziPlugins.mkYaziPlugin {
    pname = "piper";
    inherit src version;

    meta = {
      description = "Pipe any shell command as a cached previewer";
      homepage = "https://github.com/alberti42/faster-piper.yazi";
      license = lib.licenses.mit;
    };
  }
