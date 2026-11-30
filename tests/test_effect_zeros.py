"""Check signed-effect zeros without changing positive-ratio safeguards."""
import math
from pathlib import Path
import sys
import unittest


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))
from lib.SumStatRecord import SumStatRecord


class EffectZeroTest(unittest.TestCase):
    def record(self, beta=None, zscore=None, oddsr=None, lower=None, upper=None):
        record = SumStatRecord(
            "1", 100, "A", "G", beta, zscore, oddsr,
            lower, upper, 0.25, "rs100", {}, "lo",
        )
        self.assertIsNone(record.validate_ssrec())
        return record

    def test_zero_beta_and_zscore_stay_zero_before_and_after_allele_swap(self):
        for value in [0, 0.0, "0", "0.0", "-0.0"]:
            with self.subTest(value=value):
                record = self.record(beta=value, zscore=value)
                self.assertEqual(record.beta, 0.0)
                self.assertEqual(record.zscore, 0.0)
                record.flip_beta()
                self.assertEqual(record.beta, 0.0)
                self.assertEqual(record.zscore, 0.0)
                self.assertEqual(record.effect_al.str(), "A")
                self.assertEqual(record.other_al.str(), "G")
                self.assertEqual(record.eaf, 0.75)

    def test_nonzero_signed_effects_still_flip(self):
        record = self.record(beta="-2.5", zscore="3")
        record.flip_beta()
        self.assertEqual(record.beta, 2.5)
        self.assertEqual(record.zscore, -3.0)

    def test_missing_signed_effects_remain_missing(self):
        for value in [None, "#NA", "NA", math.nan]:
            with self.subTest(value=value):
                record = self.record(beta=value, zscore=value)
                record.flip_beta()
                self.assertIsNone(record.beta)
                self.assertIsNone(record.zscore)

    def test_signed_effect_infinity_clipping_is_preserved(self):
        record = self.record(beta="inf", zscore="inf")
        self.assertEqual(record.beta, sys.float_info.max)
        self.assertEqual(record.zscore, sys.float_info.max)
        record.flip_beta()
        self.assertEqual(record.beta, -sys.float_info.max)
        self.assertEqual(record.zscore, -sys.float_info.max)

    def test_extreme_odds_ratio_and_confidence_limits_keep_existing_handling(self):
        record = self.record(oddsr="0", lower="0", upper="inf")
        self.assertEqual(record.oddsr, sys.float_info.min)
        self.assertEqual(record.oddsr_lower, sys.float_info.min)
        self.assertEqual(record.oddsr_upper, sys.float_info.max)
        record.flip_beta()
        self.assertEqual(record.oddsr, sys.float_info.min ** -1)
        self.assertEqual(record.oddsr_lower, sys.float_info.max ** -1)
        self.assertEqual(record.oddsr_upper, sys.float_info.min ** -1)
        self.assertTrue(math.isfinite(record.oddsr))

    def test_ordinary_odds_ratio_and_confidence_limits_still_invert(self):
        record = self.record(oddsr="2", lower="1", upper="4")
        record.flip_beta()
        self.assertEqual(record.oddsr, 0.5)
        self.assertEqual(record.oddsr_lower, 0.25)
        self.assertEqual(record.oddsr_upper, 1.0)


if __name__ == "__main__":
    unittest.main()
