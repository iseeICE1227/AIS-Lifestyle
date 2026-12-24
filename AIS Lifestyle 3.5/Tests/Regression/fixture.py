"""Only replace the platform, time, preference source and storage root. Keep all decision code."""
from pathlib import Path
import sys
s=Path("Shared/ExerciseStore.swift").read_text()
out=Path(sys.argv[1])
for role in ["Phone","Watch"]:
 a=s.replace("import WatchConnectivity","").replace("import WatchKit","")
 a=a.replace('os(watchOS)', 'true' if role=="Watch" else 'false').replace("os(iOS)", "false" if role=="Watch" else "true")
 a=a.replace("ExerciseStore",role+"Store").replace("URL.applicationSupportDirectory","Lab."+role.lower())
 a=a.replace('QuietPolicy.load()', 'Lab.'+role.lower()+'Policy').replace('Date()', 'Lab.now')
 assert 'class '+role+'Store' in a and 'applicationSupportDirectory' not in a
 (out/(role+'.swift')).write_text(a)
