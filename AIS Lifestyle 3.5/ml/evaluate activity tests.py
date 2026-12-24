#!/usr/bin/env python3
"""Evaluate only explicit V2.2 reference/feature CSVs; no fabricated observations."""
import argparse
import csv
from collections import Counter, defaultdict
from pathlib import Path
import math
import uuid

LABELS = ["Sitting", "Standing", "Walking", "Jogging", "Stairs", "Other"]
REF_LABELS = LABELS[:3]
SOURCE = "WISDM_RF_ACCEL_V1"
FEATURES = [f"accel_{axis}_{stat}" for axis in ("x", "y", "z", "magnitude")
            for stat in ("mean", "std", "min", "max", "rms", "range")]
REF_HEADER = ["validation_id", "monitor_id", "start_epoch_s", "end_epoch_s",
              "reference_activity", "source"]
FEAT_HEADER = ["validation_id", "monitor_id", "window_start_epoch_s", "window_end_epoch_s",
               "reference_activity", "predicted_activity", "model_score", "source"] + FEATURES


def load(folder):
    refs, rows, conflicts = {}, {}, set()
    for path in sorted(Path(folder).rglob("*.csv")):
        with path.open(encoding="utf-8-sig", newline="") as f:
            reader = csv.DictReader(f)
            if reader.fieldnames not in (REF_HEADER, FEAT_HEADER):
                continue
            for line, row in enumerate(reader, 2):
                try:
                    ident = row["validation_id"]
                    uuid.UUID(ident)
                    mon = row["monitor_id"]
                    uuid.UUID(mon)
                    ref = row["reference_activity"]
                    assert ref in REF_LABELS and row["source"] == SOURCE
                    if reader.fieldnames == REF_HEADER:
                        a, b = int(row["start_epoch_s"]), int(row["end_epoch_s"])
                        assert a > 0 and a % 5 == b % 5 == 0 and 40 <= b-a <= 170
                        value = (mon, a, b, ref)
                        if ident in refs and refs[ident] != value:
                            raise ValueError("conflicting reference")
                        refs[ident] = value
                    else:
                        a, b = int(row["window_start_epoch_s"]), int(row["window_end_epoch_s"])
                        score, pred = float(row["model_score"]), row["predicted_activity"]
                        vec = tuple(float(row[name]) for name in FEATURES)
                        assert a > 0 and a % 5 == 0 and b-a == 5 and pred in LABELS
                        assert 0 <= score <= 1 and all(map(math.isfinite, vec))
                        key = (ident, mon, a)
                        value = (ident, mon, a, b, ref, pred, score, vec)
                        if key in rows and rows[key] != value:
                            conflicts.add(key)
                        rows[key] = value
                except (AssertionError, ValueError, TypeError, KeyError) as exc:
                    raise ValueError(f"Invalid CSV {path.name}, line {line}: {exc}") from exc
    valid = []
    orphan = 0
    for key, r in rows.items():
        if key in conflicts:
            continue
        ident, mon, a, b, label, *_ = r
        ref = refs.get(ident)
        if ref is None or ref[0] != mon or ref[3] != label or a < ref[1] or b > ref[2]:
            orphan += 1
            continue
        valid.append(r)
    # Conflicting or missing rows do not contribute to the denominator for accuracy.
    return refs, sorted(valid, key=lambda r: (r[0], r[2])), len(conflicts), orphan


def report(title, truth, pred):
    print(f"\n{title} (valid windows: {len(truth)})")
    if not truth:
        print("No valid labelled predictions.")
        return
    mat = Counter(zip(truth, pred))
    print("actual\\predicted".ljust(17) + "".join(x.rjust(10) for x in LABELS) + "    recall")
    recalls = []
    for label in REF_LABELS:
        n = truth.count(label)
        if n:
            recall = mat[label, label] / n
            recalls.append(recall)
            vals = "".join(str(mat[label, x]).rjust(10) for x in LABELS)
            print(f"{label:17}{vals}{recall:10.1%}")
    print(f"Overall match: {sum(a == b for a, b in zip(truth, pred))/len(truth):.1%}")
    print(f"Mean recall of observed reference classes: {sum(recalls)/len(recalls):.1%}")


def evaluate(folder, candidate=False):
    refs, valid, conflicts, orphan = load(folder)
    grouped = defaultdict(list)
    for row in valid:
        grouped[row[0]].append(row)
    print("V2.2 self-labelled watch tests; not clinical or participant-held-out validation.")
    print(f"Reference tests: {len(refs)} | conflicting rows excluded: {conflicts} | unmatched rows: {orphan}")
    for ident, (_, a, b, label) in sorted(refs.items(), key=lambda item: item[1][1]):
        got = grouped[ident]
        matched = sum(r[4] == r[5] for r in got)
        print(f"{label:8} {ident[:8]}  coverage {len(got)}/{(b-a)//5}  match {matched}/{len(got)} valid")
    report("Deployed model baseline", [r[4] for r in valid], [r[5] for r in valid])
    if not candidate:
        return
    # A restricted sit/stand correction is evaluated offline only.
    # Whole reference tests (not random windows) are held out.
    import numpy as np
    from sklearn.model_selection import StratifiedGroupKFold
    from sklearn.preprocessing import StandardScaler
    from sklearn.pipeline import make_pipeline
    from sklearn.linear_model import LogisticRegression
    eligible = {key for key, ref in refs.items()
                if len(grouped[key]) >= 8 and len(grouped[key]) >= 0.6*((ref[2]-ref[1])//5)}
    counts = Counter(refs[key][3] for key in eligible)
    if any(counts[label] < 3 for label in REF_LABELS):
        print("\nCandidate withheld: need ≥3 valid independent reference tests per sitting, standing and walking.")
        return
    subset = [r for r in valid if r[0] in eligible]
    X = np.array([r[7] for r in subset], dtype=float)
    y = np.array([r[4] for r in subset])
    base = np.array([r[5] for r in subset], dtype="U16")
    groups = np.array([r[0] for r in subset])
    improved = base.copy()
    splits = list(StratifiedGroupKFold(n_splits=3, shuffle=True, random_state=42).split(X, y, groups))
    for train, test in splits:
        assert not set(groups[train]) & set(groups[test])
        # Never fit the binary correction to walking or other classes.
        fit = train[np.isin(y[train], ["Sitting", "Standing"])]
        if len(set(y[fit])) < 2:
            print("\nCandidate withheld: not both static classes in each training fold.")
            return
        model = make_pipeline(StandardScaler(), LogisticRegression(max_iter=500, class_weight="balanced", C=0.3))
        model.fit(X[fit], y[fit])
        # Never turn 'Other' or locomotion into sitting based on this tiny test.
        use = test[np.isin(base[test], ["Sitting", "Standing"])]
        if len(use):
            improved[use] = model.predict(X[use])
    report("Baseline on candidate-test subset", list(y), list(base))
    report("Exploratory binary correction, test-group held out", list(y), list(improved))
    print("No candidate was saved or deployed. Collect independent people/sessions before generalization claims.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", help="Folder containing exported V2.2 labelled reference and feature CSVs")
    parser.add_argument("--candidate", action="store_true", help="Optional grouped offline correction experiment (requires numpy/scikit-learn)")
    args = parser.parse_args()
    if not Path(args.folder).is_dir():
        parser.error("Folder not found")
    evaluate(args.folder, args.candidate)
