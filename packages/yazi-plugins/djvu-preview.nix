{
  yaziPlugins,
  fetchFromGitHub,
  lib,
}: let
  src = fetchFromGitHub {
    owner = "Shallow-Seek";
    repo = "djvu-view.yazi";
    rev = "c423cb0b9baceeac46124fcee2467d5480a3308c";
    hash = "sha256-isg1Pd7u3m+TjsPjEWRljTUvybaOJZuspaHUxJig6qw=";
  };

  version = "unstable-${lib.substring 0 7 src.rev}";
in
  yaziPlugins.mkYaziPlugin {
    pname = "djvu-view";
    inherit src version;

    meta = {
      description = "Yazi plugin for djvu preview";
      homepage = "https://github.com/Shallow-Seek/djvu-view.yazi";
      license = lib.licenses.mit;
    };
  }
