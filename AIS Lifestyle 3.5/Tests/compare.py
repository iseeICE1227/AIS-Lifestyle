"""Compare the three signed margins for every nominal winner, using the supplied supplement."""
import csv
from fractions import Fraction
import sys

def read(path):
    rows = {}
    with open(path, newline="", encoding="utf8") as source:
        for row in csv.DictReader(source):
            key = tuple(row[k] for k in ("context", "gamma", "count", "center", "b_milli"))
            if key in rows:
                raise ValueError("Duplicate setting", key)
            rows[key] = [float(Fraction(row[k])) for k in ("nominal", "frozen", "robust")]
    return rows

actual, reference = map(read, sys.argv[1:])
if actual.keys() != reference.keys() or len(actual) != 750:
    raise ValueError("Unexpected set of nominal winners")
delta = max(abs(a-b) for k in actual for a,b in zip(actual[k], reference[k]))
if not delta < 1e-10:
    raise ValueError("Signed margins disagree", delta)
print(f"PASS: 2,250 signed margins, maximum absolute difference {delta:.3g}")
