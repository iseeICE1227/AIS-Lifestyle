set -eu
python3 "$checks/fixture.py" "$scratch"
swiftc -swift-version 5 Shared/CareCore.swift Shared/ExerciseCore.swift "$scratch/Watch.swift" "$scratch/Phone.swift" "$checks/Pair.swift" -o "$scratch/pair"
for caseID in legacy fresh-sync restore upgrade conflict positive missing met offline timer motion pause-before pause-in-flight edited-before edited-in-flight pause-watch off leave closed write-failure size rollback bad-context late; do
   TZ=UTC "$scratch/pair" "$caseID"
done
