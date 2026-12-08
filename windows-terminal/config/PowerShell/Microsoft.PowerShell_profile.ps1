# To use a specific char as a logo, use the character from its unicode ex :  => \uf1d0
# Unicorn = 󱗃
# $env:OHMYPOSH_SHELL_LOGO="" // original rebel only
# $env:OHMYPOSH_SHELL_LOGO="  󱗃 " #(rebel \uf1d0) (unicorn_variant \udb85\uddc3)
# The "OHMYPOSH_SHOW_SENSITIVE_DATA" environment variable is used to enable "sensitive data" to be shown (useful to disabling it when presenting and still having a "kickass" shell)
$env:OHMYPOSH_SHOW_SENSITIVE_DATA=$true # possible values to enabling sensitive data to be shown : [$true, "True", "true", 1] any other values will hide the sensitive data
# The "OHMYPOSH_SHOW_COPILOT" environment variable is used to enable the billing status of GH Copilot
$env:OHMYPOSH_SHOW_COPILOT=$false

Invoke-Expression (oh-my-posh init pwsh --config "$(scoop prefix oh-my-posh)/themes/rebel-unikorn.omp.json")
