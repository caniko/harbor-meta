# Shared Nix and TOML language servers owned by harbor-meta.
{
  mkCoreLsp = {
    pkgs,
    nixd ? pkgs.nixd,
    nil ? pkgs.nil,
    taplo ? pkgs.taplo,
  }: {
    inherit nixd nil taplo;
  };
}
