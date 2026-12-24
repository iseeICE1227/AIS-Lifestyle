#!/usr/bin/env python3
"""Replay the deployed Core ML model and one pre-specified polarity hypothesis.
No model weights or App files are changed. Run in the Mac Core ML environment."""
import argparse
import csv
import math
from collections import Counter
from pathlib import Path
import sys

AXES = ("x","y","z","magnitude")
STATS = ("mean","std","min","max","rms","range")
FEATURES = [f"accel_{a}_{s}" for a in AXES for s in STATS]
CLASSES = ["Sitting","Standing","Walking","Jogging","Stairs","Other"]

def invert_xyz(row):
    # x'=-x, y'=-y, z'=-z: exact feature transformation.
    # Mean changes sign, min'=-max, max'=-min; magnitude/std/rms/range invariant.
    out = dict(row)
    for axis in AXES[:3]:
        prefix = "accel_" + axis + "_"
        out[prefix+"mean"] = -row[prefix+"mean"]
        out[prefix+"min"] = -row[prefix+"max"]
        out[prefix+"max"] = -row[prefix+"min"]
    return out

def predict(model, row):
    result = model.predict(row)
    label = result["activity"]
    p = result["activityProbability"]
    denom = sum(float(v) for v in p.values())
    if label not in CLASSES or not math.isfinite(denom) or denom <= 0 or label not in p:
        raise ValueError("Unexpected model output")
    score = float(p[label])/denom
    if not math.isfinite(score) or not 0 <= score <= 1:
        raise ValueError("Invalid score")
    return label, score

def format_results(title, true, pred):
    mat = Counter(zip(true, pred))
    lines = [title, "reference/prediction".ljust(24)+" ".join(x.rjust(9) for x in CLASSES)]
    for name in ("Sitting","Standing","Walking"):
        n = sum(t==name for t in true)
        m = mat[name,name]
        recall = f"{m/n:.1%}" if n else "N/A"
        counts = " ".join(str(mat[name,l]).rjust(9) for l in CLASSES)
        lines.append(f"{name:<24}{counts}   {m}/{n} ({recall})")
    correct = sum(a == b for a,b in zip(true,pred))
    lines.append(f"Overall: {correct}/{len(true)} ({correct/len(true):.2%})")
    return lines

def run(model, raw):
    x = [dict((k,float(r[k])) for k in FEATURES) for r in raw]
    assert x and all(math.isfinite(v) for r in x for v in r.values())
    original = [predict(model,r) for r in x]
    label_match = sum(p[0]==r["predicted_activity"] for p,r in zip(original,raw))
    max_error = max(abs(p[1]-float(r["model_score"])) for p,r in zip(original,raw))
    labels = [r["reference_activity"] for r in raw]
    lines = ["AIS Lifestyle V2.2 — offline model diagnostic", 
             "Single-person reference tests; not independent clinical validation.",
             f"Replay of watch predictions: {label_match}/{len(x)} matched",
             f"Maximum normalized score difference: {max_error:.8g}",
             ""]+format_results("Original exported wrist features",labels,[p[0] for p in original])
    if label_match != len(x) or max_error > 1e-3:
        lines += ["","STOP: local model replay did not match the exported model.",
                  "Confirm the exact ActivityClassifierAccel model deployed in Xcode before testing input transforms."]
        return lines, False
    reversed_predictions = [predict(model,invert_xyz(r)) for r in x]
    lines += [""]+format_results("Hypothesis: invert all three raw acceleration axes",labels,[p[0] for p in reversed_predictions])
    lines += ["","This is an exploratory result on the same three tests, not a validated accuracy improvement.",
              "The model, app code and original exported features have not been changed.",
              "Any candidate adaptation needs new independent reference tests."]
    return lines, True

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--model",type=Path,default=Path.home()/"Desktop/AIS_ML/deployment/ActivityClassifierAccel.mlmodel")
    ap.add_argument("--features",type=Path,default=Path(__file__).resolve().parent/"reference_features.csv")
    ap.add_argument("--report",type=Path,default=Path(__file__).resolve().parent/"AIS_activity_diagnostic_result.txt")
    a=ap.parse_args()
    if not a.model.exists():
        sys.exit(f"Cannot find model: {a.model}\nUse --model with the original ActivityClassifierAccel.mlmodel or .mlpackage from Xcode.")
    try:
        import coremltools as ct
    except ImportError:
        sys.exit("Core ML tools missing. Run with the same Python virtual environment used to train the original ActivityClassifierAccel.")
    with a.features.open(newline="",encoding="utf-8") as f:
        raw=list(csv.DictReader(f))
    model=ct.models.MLModel(str(a.model),compute_units=ct.ComputeUnit.CPU_ONLY)
    lines,passed=run(model,raw)
    text="\n".join(lines)+"\n"
    a.report.write_text(text,encoding="utf-8")
    print(text)
    print("Saved report:",a.report)
    if not passed:
        sys.exit(2)

if __name__=="__main__":
    main()
