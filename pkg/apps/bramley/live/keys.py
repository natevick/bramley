import json, sys


def names(value, before=""):
    if not isinstance(value, dict):
        return {before}
    return set().union(*(names(v, f"{before}.{k}") for k, v in value.items())) or {before}


mine, theirs = (names({k: v for k, v in json.load(open(path)).items() if k != "repaintCauses"}) for path in sys.argv[1:3])
print(" ".join(sorted(mine ^ theirs)))
