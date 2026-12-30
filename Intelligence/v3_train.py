"""Train both V3 arms from the named training files, selecting only on development."""
import argparse
from concurrent.futures import ProcessPoolExecutor
import json

from train import RESULTS, packed, publish, results
from v2_train import WEIGHTS, choose, measure, robust_fit
from v3_data import V3, fit_inputs

ARMS = ("public", "combined")


def fit_candidate(base, extra, drop):
    return robust_fit(base, extra, dropout=drop, repeats=3)


def select(pool, old, recent, dev, purchases, pairs, cutoff):
    jobs = {}
    trials = {}
    best = rank = selected = None
    for weight in (1, 3):
        # V2 sees each original slot expansion once, each recent example three
        # times. Assign public positives either of these two existing weights.
        base = old + (purchases if weight == 1 else [])
        extra = recent + (purchases if weight == 3 else []) + pairs
        for drop in (0, 0.25):
            key = f"weight{weight}_drop{int(100 * drop)}"
            jobs[key] = pool.submit(fit_candidate, base, extra, drop)
    # Resolve in submission order, so ties never depend on machine speed.
    for key, job in jobs.items():
        model = job.result()
        model["cutoff"] = cutoff
        vectors, top, fixed = measure(model, dev)
        route = choose(dev, vectors)
        trials[key] = dict(top=top, originalCutoff=fixed, route=route)
        if route is None:
            continue
        recall = route["captured"] / (route["captured"] + route["missed"])
        score = (top["correct"] / len(dev) + recall, top["macroF1"], -route["false"])
        if rank is None or score > rank:
            rank, best, selected = score, model, key
            best["cutoff"] = route["cutoff"]
    if best is None:
        raise ValueError("No candidate passed development selection")
    return best, dict(training=len(old) + len(recent) + len(purchases) + len(pairs),
                      features=len(best["weights"]), selected=selected, candidates=trials)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--jobs", type=int, default=2, choices=range(1, 5))
    args = parser.parse_args()
    old, recent, dev, purchases, pairs = fit_inputs()
    v2 = json.loads(WEIGHTS.read_text(encoding="utf-8"))
    _, top, route = measure(v2, dev)
    report = dict(v2=dict(top=top, route=route), development=len(dev),
                  publicPurchases=len(purchases), syntheticMessages=len(pairs))
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for arm in ARMS:
            model, run = select(pool, old, recent, dev, purchases, pairs if arm == "combined" else [], v2["cutoff"])
            report[arm] = run
            for key, trial in run["candidates"].items():
                print(arm, key, trial["top"]["correct"], trial["route"], flush=True)
            print("Selected", arm, run["selected"], flush=True)
            publish(V3 / f"{arm}.json", packed(model) + "\n", args.check)
    publish(RESULTS / "v3_validation.json", results(report), args.check)


if __name__ == "__main__":
    main()
