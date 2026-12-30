import json
import unittest

from v6_data import read
from v6b import SELECTION, WEIGHTS, audit, pairs, refine
from v6b_evaluate import REPORT
from v6_evaluate import REPORT as V6_REPORT


class EvidenceStudy(unittest.TestCase):
    def test_partition_and_contrast_labels(self):
        audit()
        self.assertEqual(len(read("followup")), 381)
        rows = pairs()
        self.assertEqual(len(rows), 1020)
        for a, b in zip(rows[::2], rows[1::2], strict=True):
            self.assertEqual(a.id[:-1], b.id[:-1])
            self.assertEqual([a.ready, b.ready], [1, 0])

    def test_selection_is_distinct_from_experimental_candidate(self):
        fit = json.loads(SELECTION.read_bytes())
        self.assertEqual(fit["floor"], 87)
        self.assertEqual(fit["selected"], dict(weight=0., cutoff=.52))
        self.assertEqual(fit["challenger"], json.loads(WEIGHTS.read_bytes())["config"])
        self.assertGreater(fit["challenger"]["weight"], 0)
        self.assertEqual(fit["trials"][0]["config"], fit["selected"])

    def test_new_evidence_cannot_create_an_event_or_bypass_missing_number(self):
        for event in (True, False):
            layer = dict(event=event, eventScore=.8 if event else .1, ready=False, readyScore=0.)
            self.assertEqual(refine(layer, 1., dict(weight=1., cutoff=.1)), layer)

    def test_repeated_evaluation_keeps_the_original_labels(self):
        first = json.loads(V6_REPORT.read_bytes())
        followup = json.loads(REPORT.read_bytes())
        for name, layers in followup["layers"].items():
            self.assertEqual(layers["v6"]["event"], layers["v6b"]["event"])
            if name != "blind6b":
                self.assertEqual(layers["v6"], first["layers"][name])
        self.assertEqual(len(followup["intent"]), 10)
