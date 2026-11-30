# lab-seeds/Deploy-All.ps1
# Run on FS01 as a Domain Admin. $PSScriptRoot makes this work from any cwd.
& "$PSScriptRoot\Deploy-Seeds.ps1"
& "$PSScriptRoot\Deploy-Adversarial.ps1"
& "$PSScriptRoot\Deploy-FilenameSeeds.ps1"
