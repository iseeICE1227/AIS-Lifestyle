#!/usr/bin/env python3
"""Train an accelerometer-only model for AIS Lifestyle's passive collection.
Run on the Mac using the existing .venv-coreml. No patient data is used.
"""
import argparse
import json
from pathlib import Path
import re
import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import GroupKFold
from sklearn.metrics import accuracy_score, f1_score, recall_score

RATE, N, MAX_GAP = 20, 100, 0.25
G = 9.80665
CLASSES = ["Jogging", "Other", "Sitting", "Stairs", "Standing", "Walking"]
LABELS = dict(A="Walking", B="Jogging", C="Stairs", D="Sitting", E="Standing")
FEATURES = [f"accel_{channel}_{stat}" for channel in ("x", "y", "z", "magnitude")
            for stat in ("mean", "std", "min", "max", "rms", "range")]


def features(w):
    # Same 24 features and population standard deviation as Swift.
    w = np.column_stack((w, np.linalg.norm(w, axis=1)))
    return np.column_stack((w.mean(axis=0), w.std(axis=0), w.min(axis=0),
                            w.max(axis=0), np.sqrt(np.mean(w*w, axis=0)),
                            np.ptp(w, axis=0))).ravel()


def windows(t, xyz):
    if len(t) < 2:
        return
    t = (t - t[0]).astype(np.float64) / 1e9
    n = int(np.floor((t[-1] + 1/RATE + 1e-7) / 5))
    for i in range(n):
        grid = 5*i + np.arange(N)/RATE
        if grid[-1] > t[-1] + 1e-7:
            continue
        # No extrapolation; caller splits invalid/resets and large gaps.
        data = np.column_stack([np.interp(grid, t, xyz[:, k]) for k in range(3)])
        if np.isfinite(data).all():
            yield features(data)


def load(root):
    paths = sorted((root / "raw/watch/accel").glob("data_*_accel_watch.txt"))
    if not paths:
        raise FileNotFoundError(f"No smartwatch accelerometer files at {root/'raw/watch/accel'}")
    X, y, subjects = [], [], []
    for p in paths:
        n0 = len(X)
        # WISDM raw file: subject,activity,timestamp_ns,x,y,z;
        # Invalid rows are separators rather than bridged missing observations.
        segment = []
        previous = None
        def flush():
            if len(segment) < 2:
                return
            arr = np.array([r[3:] for r in segment], dtype=float) / G
            t = np.array([r[2] for r in segment], dtype=np.int64)
            label = LABELS.get(segment[0][1], "Other")
            for f in windows(t, arr):
                X.append(f); y.append(label); subjects.append(segment[0][0])
        with p.open(errors="replace") as handle:
            for line in handle:
                try:
                    sid, act, ts, x, yy, z = line.strip().rstrip(";").split(",")
                    ts = int(ts); xyz = tuple(map(float, (x, yy, z)))
                    assert re.fullmatch(r"[A-S]", act) and ts > 0 and np.isfinite(xyz).all()
                    row = (sid, act, ts, *xyz)
                except (ValueError, AssertionError, OverflowError):
                    flush(); segment = []; previous = None
                    continue
                if previous is not None and (row[:2] != previous[:2] or
                     not 0 < ts-previous[2] <= MAX_GAP*1e9):
                    flush(); segment = []
                segment.append(row); previous = row
        flush()
        print(f"{p.name}: {len(X)-n0} windows", flush=True)
    X, y, subjects = np.array(X), np.array(y), np.array(subjects)
    assert len(X) and X.shape[1] == len(FEATURES) and np.isfinite(X).all()
    assert set(y) == set(CLASSES) and len(set(subjects)) >= 5
    return X, y, subjects


def classifier():
    return RandomForestClassifier(n_estimators=100, min_samples_leaf=2,
                                  class_weight="balanced_subsample",
                                  random_state=42, n_jobs=-1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dataset",type=Path,default=Path.home()/"Desktop/wisdm-dataset")
    ap.add_argument("--output",type=Path,default=Path.home()/"Desktop/AIS_ML/deployment")
    args = ap.parse_args()
    import coremltools as ct
    args.output.mkdir(parents=True, exist_ok=True)
    X,y,groups=load(args.dataset)
    print("Windows:",len(y),"Subjects:",len(set(groups)), flush=True)
    print(pd.Series(y).value_counts().to_string(), flush=True)
    metrics=[]
    for i,(tr,te) in enumerate(GroupKFold(n_splits=5).split(X,y,groups),1):
        assert not set(groups[tr]) & set(groups[te])
        model=classifier().fit(X[tr],y[tr])
        pred=model.predict(X[te])
        record=dict(fold=i,accuracy=accuracy_score(y[te],pred),
                    macro_f1=f1_score(y[te],pred,labels=CLASSES,average="macro",zero_division=0),
                    sitting_recall=recall_score(y[te],pred,labels=["Sitting"],average="macro",zero_division=0))
        print(record, flush=True); metrics.append(record)
    pd.DataFrame(metrics).to_csv(args.output/"background_activity_cv.csv",index=False)
    print(pd.DataFrame(metrics).drop(columns="fold").agg(["mean","std"]).to_string(), flush=True)
    model=classifier().fit(X,y)
    mlmodel=ct.converters.sklearn.convert(model, input_features=FEATURES,
                                        output_feature_names=("activity","activityProbability"))
    # Check real converted inference on macOS; normalize tree ensemble raw scores.
    rng=np.random.default_rng(42)
    ids=rng.choice(len(X),size=min(128,len(X)),replace=False)
    error=0.; matches=0
    for i in ids:
        p=mlmodel.predict(dict(zip(FEATURES,map(float,X[i]))))
        probs=p["activityProbability"]; total=sum(probs.values())
        assert np.isfinite(total) and total>0
        error=max(error,max(abs(probs[c]/total-model.predict_proba(X[i:i+1])[0,k])
                            for k,c in enumerate(model.classes_)))
        matches+=int(p["activity"]==model.predict(X[i:i+1])[0])
    print("Core ML parity:", matches,"/",len(ids),"maximum normalized probability error:", error,flush=True)
    assert matches==len(ids) and error<1e-5, "Conversion parity failed; do not deploy"
    mlmodel.short_description="Experimental 3-axis activity classifier for passive wrist acceleration"
    mlmodel.author="AIS Lifestyle project"
    mlmodel.save(str(args.output/"ActivityClassifierAccel.mlmodel"))
    (args.output/"background_activity_metadata.json").write_text(json.dumps(
        dict(features=FEATURES,classes=CLASSES,sample_rate_hz=RATE,window_samples=N,
             acceleration_unit="g",source="WISDM watch acceleration",
             windows=len(y),subjects=len(set(groups)),cv=metrics,parity_matches=matches,
             parity_n=len(ids),normalized_probability_error=error),indent=2))
    print("CONVERSION VERIFIED:",args.output/"ActivityClassifierAccel.mlmodel",flush=True)

if __name__=="__main__":
    main()
