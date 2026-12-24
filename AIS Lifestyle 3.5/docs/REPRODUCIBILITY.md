# Activity training and evaluation

## Environment

Use the existing compatible macOS Python virtual environment with NumPy, pandas, scikit-learn and coremltools. Core ML conversion and prediction verification require a compatible Apple environment. Exact package versions from the original training machine should be recorded before the formal release; use `python -m pip freeze` there. Avoid silently substituting a different scikit-learn/coremltools combination.

## Baseline training

From the repository root, after downloading and extracting WISDM:

```bash
python "ml/train background activity.py" --dataset "/path/to/wisdm-dataset" --output "./local_models"
```

The dataset root must contain `raw/watch/accel/data_*_accel_watch.txt` files. Results include grouped five-fold metrics, Core ML conversion with numerical parity checks and a trained .mlmodel. Choose a fresh output location; do not overwrite the model currently installed in Xcode.

## Optional real-device reference analysis

Collect labelled sessions with the V2.2 watch app. Keep reference and feature CSVs together in a private local folder outside this repository. Evaluate original predictions:

```bash
python "ml/evaluate activity tests.py" "/path/to/private/reference_exports"
```

To produce a local feature-only CSV for diagnostic replay (still personal data; never commit):

```bash
python "ml/prepare reference features.py" "/path/to/private/reference_exports" "/path/to/private/reference_features.csv"
python "ml/diagnose model.py" --model "/path/to/original/ActivityClassifierAccel.mlmodel" --features "/path/to/private/reference_features.csv" --report "/path/to/private/diagnostic.txt"
```

The diagnostic first checks whether the original model reproduces exported predictions and normalized model scores, then tests one all-axis inversion hypothesis. The same reference sessions are exploratory, not independent validation.

## Experimental candidate training

```bash
python "ml/train adapted.py" --dataset "/path/to/wisdm-dataset" --model "/path/to/original/ActivityClassifierAccel.mlmodel" --features "/path/to/private/reference_features.csv" --output "/path/to/private/candidate_results"
```

Each candidate is trained solely on WISDM. The orientation candidate uses signed axis permutations after participant grouping; the magnitude candidate ignores per-axis inputs. Both maintain the 24-input interface and the six labels. The private Apple reference data are used for exploratory comparisons and conversion-parity checks only. Do not deploy a candidate on the basis of the existing test session. No candidates have been installed in the V2.2 app.

Actual experiment logs and model artifacts should be preserved privately. Add appropriately reviewed aggregate metrics and package versions for a formal reproducibility release. No synthetic fixture is presented as real-world accuracy.
