#!/usr/bin/env python3
"""Prepare a private feature-only export for replay; never a public dataset."""
import argparse
import csv
from pathlib import Path
from runpy import run_path
helpers = run_path(str(Path(__file__).with_name("evaluate activity tests.py")))
load = helpers["load"]
FEATURES = helpers["FEATURES"]

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("output",type=Path)
    a=p.parse_args()
    if not a.folder.is_dir():
        p.error("Reference export folder not found")
    refs,valid,conflicts,orphans=load(a.folder)
    if not valid:
        p.error("No valid feature windows")
    if conflicts or orphans:
        p.error(f"Resolve {conflicts} conflicts and {orphans} unmatched rows first.")
    if a.output.exists():
        p.error("Output already exists; choose a fresh private output path.")
    with a.output.open("x",encoding="utf-8",newline="") as f:
        out=csv.writer(f)
        out.writerow(["reference_activity","predicted_activity","model_score"]+FEATURES)
        for row in valid:
            out.writerow([row[4],row[5],row[6],*row[7]])
    print(f"Saved {len(valid)} valid windows locally. This feature CSV is still personal data; do not publish.")
if __name__=="__main__":
    main()
