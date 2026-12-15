#!/usr/bin/env python3
"""Check our recurring backup job against a rendered Longhorn chart on stdin."""
import sys
from pathlib import Path

import jsonschema
import yaml

documents = list(yaml.safe_load_all(sys.stdin))
crd = next(
    doc for doc in documents
    if doc and doc.get("kind") == "CustomResourceDefinition"
    and doc["metadata"]["name"] == "recurringjobs.longhorn.io"
)
storage = Path(__file__).resolve().parent.parent / "platform/storage/storage.yaml"
with storage.open(encoding="utf-8") as stream:
    job = next(doc for doc in yaml.safe_load_all(stream) if doc and doc["kind"] == "RecurringJob")
version = job["apiVersion"].split("/", 1)[1]
schema = next(item["schema"]["openAPIV3Schema"] for item in crd["spec"]["versions"]
              if item["name"] == version and item["served"])
jsonschema.validate(job, schema)
print("Recurring backup job matches the Longhorn chart CRD")
