"""Attach completed isolated editor observations to a frozen OopsEval experiment."""

import os
from pathlib import Path
from tempfile import NamedTemporaryFile

from .comparison import ROLES, SUPPORTED_VERSIONS
from .records import canonical, digest, journal_rows, load_run, lock, read_json, write_json


def _complete_rows(path):
    # Unlike a live journal, a frozen input must not silently lose a malformed final row.
    return journal_rows(path.read_bytes() + b"\n", path.name)


def _publish(directory, destination, manifest, entry, rows):
    existing = [lane for lane in manifest["lanes"] if (directory / lane["file"]).resolve() == destination]
    if existing and existing != [entry]:
        raise ValueError("A different lane already owns the registered file.")
    contents = "".join(canonical(row) + "\n" for row in rows).encode()
    present = destination.exists()
    if existing and not present:
        raise ValueError("Registered observations are missing. Restore the original results.")
    if present and destination.read_bytes() != contents:
        raise ValueError("Existing observations differ. Use a new comparison.")
    if existing:
        return
    if not present:
        # Publish a complete private file without overwriting an existing path.
        with NamedTemporaryFile(dir=destination.parent) as temporary:
            temporary.write(contents)
            temporary.flush()
            os.link(temporary.name, destination)
    try:
        # Once the file exists, catch hard links and filesystem aliases that resolve() misses.
        for lane in manifest["lanes"]:
            path = (directory / lane["file"]).resolve()
            if path.exists() and path.samefile(destination):
                raise ValueError("A different lane already owns the registered file.")
        manifest["lanes"].append(entry)
        write_json(directory / "manifest.json", manifest)
    except Exception:
        if not present:
            destination.unlink(missing_ok=True)
        raise


def import_lane(directory, role, path):
    with lock(directory / ".generation.lock"):
        experiment, manifest, _, _ = load_run(directory)
        plan = read_json(directory / "config.json").get("comparison", {})
        if (
            not experiment
            or experiment.get("kind", "generation") != "generation"
            or plan.get("protocol") not in SUPPORTED_VERSIONS
            or role not in ROLES
            or role not in plan.get("lanes", {})
            or manifest["attempts"] != 1
        ):
            raise ValueError("Import requires a registered single-attempt comparison.")
        file = plan["lanes"][role]
        destination = (directory / file).resolve()
        if (
            destination.parent != directory.resolve() / "results"
            or Path(file).suffix != ".jsonl"
            or destination.suffix != ".jsonl"
        ):
            raise ValueError("Registered lane must be a results file.")
        if any((directory / other).resolve() == destination for name, other in plan["lanes"].items() if name != role):
            raise ValueError("Another comparison role owns the registered file.")
        cases = [row["id"] for row in _complete_rows(directory / "cases.jsonl")]
        observations = _complete_rows(Path(path))
        by_case = {r["case"]: r for r in observations}
        if len(observations) != len(by_case) or set(by_case) != set(cases):
            raise ValueError("Supply one observation or explicit failure for every frozen case.")
        rows = []
        models = set()
        identity = {"lane": "editor", "provider": role, "file": file, "attempt": 1}
        experiment_id = digest(experiment)
        for case in cases:
            observation = by_case[case]
            if observation["experiment"] != experiment_id or observation["role"] != role:
                raise ValueError("Observation does not belong to this experiment and role.")
            if (
                type(observation.get("attempt", 1)) is not int
                or any(observation.get(key, value) != value for key, value in identity.items())
                or ("run" in observation and observation["run"] != manifest.get("run"))
            ):
                raise ValueError("Observation conflicts with the registered run, lane or attempt.")
            raw = observation.get("raw")
            if not isinstance(observation.get("checks", {}), dict) or (raw is not None and not isinstance(raw, str)):
                raise ValueError("Supply checks as an object and raw output as a string or null.")
            models.add(observation["model"])
            output, error = observation["output"], observation["error"]
            if not (isinstance(output, str) and error is None or output is None and isinstance(error, str) and error):
                raise ValueError("Supply applied editor text or a terminal failure.")
            if error is None and observation.get("verdict") in {"error", "invalid"}:
                raise ValueError("A failed observation must supply a terminal failure.")
            rows.append({**observation, **identity, "verdict": "error" if error else "unscored"})
        if len(models) != 1:
            raise ValueError("A lane must identify one build or model.")
        model = models.pop()
        if not isinstance(model, str) or not model.strip():
            raise ValueError("Every observation needs a nonempty model or build identifier.")
        if plan.get("purpose") == "qualification" and model != plan.get("models", {}).get(role):
            raise ValueError("Observed model differs from the registered build.")
        entry = {
            "file": file,
            "model": model,
            "resolved": model,
            "provider": role,
            "lane": "editor",
            "state": "done",
            "notes": [],
            "records": len(rows),
            "deferred": 0,
        }
        _publish(directory, destination, manifest, entry, rows)
        return {"role": role, "records": len(rows)}
