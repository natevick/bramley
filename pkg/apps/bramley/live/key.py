import json, sys

try:
    value = json.load(open(sys.argv[1]))
    for part in sys.argv[2].split("."):
        value = value[part]
    print(value if isinstance(value, str) else json.dumps(value))
except (OSError, ValueError, KeyError, TypeError):
    print("absent")
