import importlib.util, os, sys

path, shard, of = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
spec = importlib.util.spec_from_file_location('mutants', path)
mutants = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mutants)
control, rest = mutants.MUTANTS[:1], mutants.MUTANTS[1:]
if control[0][0] != mutants.NOOP or any(name == mutants.NOOP for name, _, _ in rest):
    sys.exit('the no-op control is not the first mutant')
mutants.MUTANTS = control + rest[shard::of]
mutants.SCRATCH = os.path.join(mutants.SCRATCH, f'shard-{shard}')
mutants.main()
