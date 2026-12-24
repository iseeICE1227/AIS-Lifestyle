#!/usr/bin/env python3
"""Train two WISDM-only candidate models. Never overwrite the deployed model.

Apple reference data are used exclusively after fitting for exploratory scoring;
they do not enter model fitting or cross-validation. Fresh Apple tests are needed.
"""
import argparse
import csv
import itertools
import json
import os
import re
from pathlib import Path
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import GroupKFold
from sklearn.metrics import accuracy_score, f1_score, recall_score
from runpy import run_path
helpers = run_path(str(Path(__file__).with_name("diagnose model.py")))
FEATURES = helpers["FEATURES"]
CLASSES = helpers["CLASSES"]
format_results = helpers["format_results"]
invert_xyz = helpers["invert_xyz"]
predict = helpers["predict"]

HERE = Path(__file__).resolve().parent
RATE, N, MAX_GAP, G = 20, 100, .25, 9.80665
LABELS = dict(A="Walking", B="Jogging", C="Stairs", D="Sitting", E="Standing")
# 6 permutations x 8 sign configurations; includes the identity.
MAPS = [(p, s) for p in itertools.permutations(range(3))
        for s in itertools.product((-1, 1), repeat=3)]
IDENTITY = ((0,1,2), (1,1,1))
NON_IDENTITY = [m for m in MAPS if m != IDENTITY]
REFERENCE = ("Sitting", "Standing", "Walking")
N_AUG = 4
N_TREES = 100

def features(w):
    v = np.column_stack((w, np.linalg.norm(w, axis=1)))
    return np.column_stack((v.mean(axis=0), v.std(axis=0), v.min(axis=0),
                            v.max(axis=0), np.sqrt(np.mean(v*v,axis=0)),
                            np.ptp(v,axis=0))).ravel()

def windows(t, xyz):
    if len(t) < 2:
        return
    t = (t - t[0]).astype(np.float64)/1e9
    n = int(np.floor((t[-1]+1/RATE+1e-7)/5))
    for i in range(n):
        grid = 5*i+np.arange(N)/RATE
        if grid[-1] > t[-1]+1e-7:
            continue
        w = np.column_stack([np.interp(grid,t,xyz[:,k]) for k in range(3)])
        if np.isfinite(w).all():
            yield features(w)

def load(root):
    paths = sorted((root/"raw/watch/accel").glob("data_*_accel_watch.txt"))
    if not paths:
        raise FileNotFoundError(f"No WISDM watch accel files at {root/'raw/watch/accel'}")
    X,y,groups=[],[],[]
    for p in paths:
        n0=len(X)
        segment=[]
        prev=None
        def flush():
            if len(segment)<2:
                return
            arr=np.array([r[3:] for r in segment],dtype=float)/G
            t=np.array([r[2] for r in segment],dtype=np.int64)
            for f in windows(t,arr):
                X.append(f)
                y.append(LABELS.get(segment[0][1],"Other"))
                groups.append(segment[0][0])
        with p.open(errors="replace") as handle:
            for line in handle:
                try:
                    sid,act,ts,x,yy,z=line.strip().rstrip(";").split(",")
                    ts=int(ts)
                    xyz=tuple(map(float,(x,yy,z)))
                    if not re.fullmatch(r"[A-S]",act) or ts<=0 or not np.isfinite(xyz).all():
                        raise ValueError("bad row")
                    row=(sid,act,ts,*xyz)
                except (ValueError,OverflowError):
                    flush(); segment=[]; prev=None
                    continue
                if prev is not None and (row[:2]!=prev[:2] or not 0<ts-prev[2]<=MAX_GAP*1e9):
                    flush(); segment=[]
                segment.append(row); prev=row
        flush()
        print(f"{p.name}: {len(X)-n0} windows",flush=True)
    X,y,groups=np.array(X),np.array(y),np.array(groups)
    if X.ndim!=2 or X.shape[1]!=24 or not np.isfinite(X).all() or set(y)!=set(CLASSES) or len(set(groups))<5:
        raise ValueError("Incomplete or invalid WISDM dataset (need six classes, >=5 subjects).")
    return X,y,groups

def transform(X, mapping):
    p,s=mapping
    z=X.reshape(-1,4,6)
    a=z.copy()
    for target,(source,sign) in enumerate(zip(p,s)):
        a[:,target,:]=z[:,source,:]
        if sign==-1:
            a[:,target,0]=-z[:,source,0]
            a[:,target,2]=-z[:,source,3]
            a[:,target,3]=-z[:,source,2]
    return a.reshape(-1,24)

def augment(X,y,seed):
    # Preserve the original window; sample 4 non-identity signed permutations
    # per original window. Split by person BEFORE augmentation.
    rng=np.random.default_rng(seed)
    blocks=[X]
    for _ in range(N_AUG):
        ids=rng.integers(len(NON_IDENTITY),size=len(X))
        z=np.empty_like(X)
        for k,mapping in enumerate(NON_IDENTITY):
            sel=ids==k
            if sel.any():
                z[sel]=transform(X[sel],mapping)
        blocks.append(z)
    return np.concatenate(blocks), np.tile(y,len(blocks))

def mask_axes(X):
    # The same 24-input interface; RF sees constant axis columns at fit time
    # and therefore never splits on them. Only the final 6 magnitude stats matter.
    z=X.copy()
    z[:,:18]=0
    return z

def make_model():
    return RandomForestClassifier(n_estimators=N_TREES,min_samples_leaf=2,
        class_weight="balanced_subsample",random_state=42,n_jobs=min(4,os.cpu_count() or 1))

def fit(name,X,y,seed):
    if name=="orientation":
        X,y=augment(X,y,seed)
    elif name=="magnitude":
        X=mask_axes(X)
    return make_model().fit(X,y)

def measure(y,pred):
    return dict(accuracy=float(accuracy_score(y,pred)),
        macro_f1=float(f1_score(y,pred,labels=CLASSES,average="macro",zero_division=0)),
        recall={c: float(v) for c,v in zip(CLASSES,recall_score(y,pred,labels=CLASSES,average=None,zero_division=0))})

def pretty(m):
    return f"acc={m['accuracy']:.1%}  macro F1={m['macro_f1']:.3f}  "+ "  ".join(f"{c} recall={m['recall'][c]:.1%}" for c in REFERENCE)

def verify_reference(model,rows):
    inputs=[{k:float(r[k]) for k in FEATURES} for r in rows]
    if not inputs or not all(np.isfinite(list(r.values())).all() for r in inputs):
        raise ValueError("Invalid reference feature rows")
    old=[predict(model,r) for r in inputs]
    matches=sum(x[0]==r["predicted_activity"] for x,r in zip(old,rows))
    maxerr=max(abs(x[1]-float(r["model_score"])) for x,r in zip(old,rows))
    print(f"Original model replay: {matches}/{len(rows)}, score error {maxerr:.8g}",flush=True)
    if matches!=len(rows) or maxerr>1e-3:
        raise ValueError("Original model replay failed. Check exact original model; do not proceed.")
    labels=[r["reference_activity"] for r in rows]
    corrected=[predict(model,invert_xyz(r))[0] for r in inputs]
    X=np.array([[r[k] for k in FEATURES] for r in inputs],dtype=float)
    return X,labels,[x[0] for x in old],corrected

def export_candidate(ct,model,X,reference_x,output,name):
    converted=ct.converters.sklearn.convert(model,input_features=FEATURES,
        output_feature_names=("activity","activityProbability"))
    rng=np.random.default_rng(42)
    ids=rng.choice(len(X),min(128,len(X)),replace=False)
    # Both models accept exactly the unmodified watch feature vector.
    # Compare on original WISDM and ALL exploratory Apple windows.
    check=np.vstack((X[ids],reference_x))
    labels=model.predict(check)
    probs=model.predict_proba(check)
    if name=="magnitude":
        assert np.array_equal(labels,model.predict(mask_axes(check)))
        assert np.allclose(probs,model.predict_proba(mask_axes(check)))
    matches=0; err=0.
    for i,row in enumerate(check):
        result=converted.predict(dict(zip(FEATURES,map(float,row))))
        raw=result["activityProbability"]
        total=sum(raw.values())
        if not np.isfinite(total) or total<=0:
            raise ValueError("Invalid Core ML scores")
        matches+=int(result["activity"]==labels[i])
        err=max(err,max(abs(raw[c]/total-probs[i,k]) for k,c in enumerate(model.classes_)))
    print(f"{name} Core ML parity: {matches}/{len(check)}; max error {err:.8g}",flush=True)
    if matches!=len(check) or err>=1e-5:
        raise ValueError("Core ML conversion parity failed: do not deploy.")
    converted.author="AIS Lifestyle project"
    converted.short_description=f"Experimental WISDM-only {name} candidate; not clinical validation."
    path=output/("ActivityClassifierAccel_"+name+".mlmodel")
    converted.save(str(path))
    return dict(file=path.name,parity_n=len(check),parity_matches=matches,max_score_error=err)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--dataset",type=Path,default=Path.home()/"Desktop/wisdm-dataset")
    ap.add_argument("--model",type=Path,default=Path.home()/"Desktop/AIS_ML/deployment/ActivityClassifierAccel.mlmodel")
    ap.add_argument("--features",type=Path,default=HERE/"reference_features.csv")
    ap.add_argument("--output",type=Path,default=HERE/"candidate_results")
    args=ap.parse_args()
    if not (args.dataset/"raw/watch/accel").is_dir():
        ap.error(f"Dataset not found: {args.dataset}. Use --dataset with the original WISDM root.")
    if not args.model.exists():
        ap.error(f"Original model not found: {args.model}")
    import coremltools as ct
    old=ct.models.MLModel(str(args.model),compute_units=ct.ComputeUnit.CPU_ONLY)
    with args.features.open(newline="",encoding="utf-8") as f:
        rows=list(csv.DictReader(f))
    apple_x,apple_y,original,corrected=verify_reference(old,rows)
    out=args.output
    out.mkdir(parents=True,exist_ok=True)
    # Prevent mistaking residual previous output for this run's candidates.
    if any((out/f).exists() for f in ("ActivityClassifierAccel_orientation.mlmodel",
        "ActivityClassifierAccel_magnitude.mlmodel","AIS_adaptation_result.txt","AIS_adaptation_metrics.json")):
        ap.error(f"Prior output exists in {out}; use --output with a fresh folder.")
    X,y,groups=load(args.dataset)
    print(f"WISDM: {len(X)} windows, {len(set(groups))} subjects.",flush=True)
    lines=["AIS Lifestyle — orientation adaptation experiment",
           "Models fit ONLY WISDM wrist accelerometer data; Apple reference windows never used for fitting.",
           "5-fold WISDM participant-grouped CV; original held-out orientations.",
           "Apple results: same single-person three exploratory tests; NOT independent accuracy.",
           f"WISDM: {len(X)} windows, {len(set(groups))} subjects; Apple: {len(rows)} windows.",""]
    metrics={"dataset_windows":len(X),"dataset_subjects":len(set(groups)),
             "apple_reference_windows":len(rows),"augmentation_per_window":N_AUG,"trees":N_TREES,
             "features":FEATURES,"classes":CLASSES,"cv":{},"apple":{},"conversion":{}}
    # For the same fold assignments, compare a fresh baseline RF, orientation
    # augmentation, and magnitude-only. No training window from held-out subjects.
    splits=list(GroupKFold(n_splits=5).split(X,y,groups))
    for name in ("baseline","orientation","magnitude"):
        fold_metrics=[]
        oof=np.empty(len(y),dtype=object)
        for i,(tr,te) in enumerate(splits,1):
            assert not (set(groups[tr]) & set(groups[te]))
            print(f"Training {name} fold {i}/5...",flush=True)
            model=fit(name,X[tr],y[tr],42+i)
            pred=model.predict(X[te])
            oof[te]=pred
            m=measure(y[te],pred)
            fold_metrics.append(m)
            print(pretty(m),flush=True)
        combined=measure(y,oof.astype(str))
        metrics["cv"][name]={"folds":fold_metrics,"pooled":combined}
        lines += [f"WISDM {name}: "+pretty(combined)]
    lines += [""]+format_results("Apple ORIGINAL deployed model",apple_y,original)
    lines += [""]+format_results("Apple original model with all three axes inverted",apple_y,corrected)
    metrics["apple"]["deployed_original"]=measure(apple_y,original)
    metrics["apple"]["deployed_inverted"]=measure(apple_y,corrected)
    for name in ("orientation","magnitude"):
        print(f"Final fit and Core ML export: {name}...",flush=True)
        model=fit(name,X,y,4242)
        pred=model.predict(apple_x).tolist()
        metrics["apple"][name]=measure(apple_y,pred)
        lines += [""]+format_results(f"Apple candidate: {name} (raw exported features)",apple_y,pred)
        metrics["conversion"][name]=export_candidate(ct,model,X,apple_x,out,name)
        c=metrics["conversion"][name]
        lines += [f"Core ML parity: {c['parity_matches']}/{c['parity_n']}, max error {c['max_score_error']:.8g}"]
    lines += ["","No candidate chosen or deployed. Compare both source CV and exploratory Apple results.",
              "Use NEW reference tests (new sessions, ideally additional participants) before choosing/deploying.",
              "Do not copy candidate models into Xcode yet. Existing deployment was not modified."]
    report="\n".join(lines)+"\n"
    (out/"AIS_adaptation_metrics.json").write_text(json.dumps(metrics,indent=2),encoding="utf-8")
    (out/"AIS_adaptation_result.txt").write_text(report,encoding="utf-8")
    print(report,flush=True)
    print("SEND THIS REPORT:",out/"AIS_adaptation_result.txt",flush=True)

if __name__=="__main__":
    main()
