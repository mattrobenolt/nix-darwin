{ pkgs, ... }:

{
  programs.bat = {
    enable = true;
    config = {
      theme = "Dracula";
      style = "numbers";
      paging = "always";
      pager = "${pkgs.less}/bin/less -RF";
    };
  };
}
