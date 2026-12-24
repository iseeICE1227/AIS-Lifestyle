from pathlib import Path
import sys
p=Path(sys.argv[1])
s=Path('Tests/Review/Restore.swift').read_text()
s=s.replace('let loss = !mode.contains("durable")','''let blockReceipt=mode.hasPrefix("receipt") || mode.hasPrefix("both")
  let loss=mode.hasPrefix("primary") || mode.hasPrefix("both")
  let marker=Lab.phone.appendingPathComponent("AIS-LogIntent-v1.json")
  if blockReceipt { try fm.createDirectory(at:marker,withIntermediateDirectories:false) }''')
s=s.replace('precondition((phone.problem != nil)==loss)','''let initialProblem=phone.problem != nil
  precondition(initialProblem == (loss || blockReceipt))
  if blockReceipt {try fm.removeItem(at:marker)}''')
s=s.replace('  precondition(phone.state.log.sets.isEmpty)','  let queued=phone.state.log.sets.count')
a=s.index('  precondition(disk.log.sets.isEmpty)')
b=s.index('  // A corrected',a)
s=s[:a]+'''  let saved=disk.log.sets.count
  let review=phone.pendingLog != nil
  let warning=phone.syncWarning != nil
  let problem=phone.problem != nil
'''+s[b:]
s=s.replace('  precondition(final.log==corrected && phone.problem==nil && phone.syncWarning==nil)','''  let fixed=final.log==corrected && phone.problem==nil && phone.syncWarning==nil
  print([mode,String(gap),String(initialProblem),String(queued),String(saved),String(review),String(warning),String(problem),String(fixed)].joined(separator:","))''')
(p/'Delivery.swift').write_text(s)
run=Path('Tests/Regression/delivery.sh').read_text().split('for scenario in')[0]
(p/'run.sh').write_text(run+'''echo "mode,gap,initialProblem,queuedRows,afterReply,review,warning,problem,corrected"
for fault in normal primary receipt both; do
 for action in resume restart; do
  for reply in good old edit; do
   for gap in 2 257; do TZ=UTC "$tmp/delivery" "$fault-$action-$reply" "$gap"; done
  done
 done
done
''')
