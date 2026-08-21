{
  pkgs,
  ...
}:

{
  home.packages = with pkgs; [
    terraform
    terragrunt
    opentofu
    terraform-ls
    tflint
    tfswitch
  ];
}
