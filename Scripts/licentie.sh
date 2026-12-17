#!/bin/zsh
# Licentiesleutels voor de klantversie van Zwoegbank. Alleen op de Mac van de eigenaar draaien.
#   ./Scripts/licentie.sh sleutelpaar        eenmalig; daarna de getoonde regel in Config/Local.xcconfig zetten
#   ./Scripts/licentie.sh maak klant.example [ander.example …]   de licentiesleutel voor die Google-domeinen
#                                                                 (naar de medewerker sturen; een domein erbij = nieuwe sleutel)
set -e
exec swift run --quiet -c release --package-path "${0:A:h}/../WerkbankCore" licentie "$@"
