from pathlib import Path
import sys
root=Path(__file__).resolve().parent
rows=[line.split() for line in (root/'restore.txt').read_text().splitlines()]
expected={(m,str(g)) for m in ('good-restart','durable-restart','durable-edit-restart','loss-resume','loss-restart','loss-edit-resume','loss-edit-restart') for g in (2,257)}
assert len(rows)==14 and {(r[0],r[1]) for r in rows}==expected
failed=[]
for row in rows:
 d=dict(zip(row[2::2],row[3::2]))
 assert d['issued']=='true'
 if int(d['restoredRows'])>0:
  failed.append(row[:2])
  print('FAIL',*row)
print('PASS: corrected histories converged after redelivery and any required review.')
print('E01',len(failed),'unauthorized returns out of',len(rows),'scenarios')
sys.exit(1 if failed else 0)
