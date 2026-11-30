"""Exercise automatic effect-column mapping and real harmoniser TSV output."""
import csv
import gzip
import importlib.util
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import unittest


BIN = Path(__file__).resolve().parents[1] / "bin"
DEPENDENCIES = ("pysam", "pandas", "yaml", "gwas_sumstats_tools")
HAS_DEPENDENCIES = all(importlib.util.find_spec(name) is not None for name in DEPENDENCIES)


@unittest.skipUnless(HAS_DEPENDENCIES, "requires the harmoniser's runtime dependencies")
class ZScoreHarmonisationTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.reference = self.root / "reference.vcf.gz"
        vcf = self.root / "reference.vcf"
        vcf.write_text(
            "##fileformat=VCFv4.2\n"
            "##contig=<ID=1,length=1000>\n"
            "#CHROM\tPOS\tID\tREF\tALT\tQUAL\tFILTER\tINFO\n"
            + "".join(f"1\t{pos}\trs{pos}\tA\tG\t.\tPASS\t.\n" for pos in (100, 200, 300, 400))
        )
        self.run_python(
            "-c", "import pysam,sys; pysam.tabix_compress(sys.argv[1],sys.argv[2]); "
            "pysam.tabix_index(sys.argv[2],preset='vcf')", str(vcf), str(self.reference)
        )

    def run_python(self, *args):
        result = subprocess.run(
            [sys.executable, *map(str, args)], text=True,
            capture_output=True, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"},
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout

    def harmonise(self, effect_column, effects, standard_error="#NA", legacy_scores=None):
        header = [
            "chromosome", "base_pair_location", "effect_allele", "other_allele",
            effect_column, "standard_error", "effect_allele_frequency", "p_value",
            "rsid", "hm_coordinate_conversion",
        ]
        if legacy_scores is not None:
            header.append("z_score")
        source = self.root / "input.tsv"
        with source.open("w", newline="") as handle:
            writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
            writer.writerow(header)
            for index, effect in enumerate(effects):
                pos = (index + 1) * 100
                swapped = index != 1
                row = [
                    "1", pos, "A" if swapped else "G", "G" if swapped else "A",
                    effect, standard_error, "0.75" if swapped else "0.25", "0.1",
                    f"rs{pos}", "lo",
                ]
                if legacy_scores is not None:
                    row.append(legacy_scores[index])
                writer.writerow(row)
        mapper_args = shlex.split(self.run_python(BIN / "utils.py", "-f", source, "-harm_args"))
        output = self.root / "output.tsv.gz"
        self.run_python(
            BIN / "main_pysam.py", "--sumstats", source, "--vcf", self.reference,
            "--hm_sumstats", output, "--palin_mode", "forward", *mapper_args,
        )
        with gzip.open(output, "rt", newline="") as handle:
            reader = csv.DictReader(handle, delimiter="\t")
            rows = list(reader)
        return reader.fieldnames, rows, mapper_args

    def test_standard_zscore_is_adjusted_and_keeps_standard_column_order(self):
        header, rows, _ = self.harmonise("z-score", ["2", "-3", "#NA"])
        self.assertEqual(header[:8], [
            "chromosome", "base_pair_location", "effect_allele", "other_allele",
            "z-score", "standard_error", "effect_allele_frequency", "p_value",
        ])
        self.assertEqual([float(row["z-score"]) for row in rows[:2]], [-2.0, -3.0])
        self.assertEqual(rows[2]["z-score"], "#NA")
        self.assertEqual([row["standard_error"] for row in rows], ["#NA"] * 3)
        self.assertEqual([row["effect_allele"] for row in rows], ["G"] * 3)
        self.assertNotIn("z_score", header)

    def test_legacy_zscore_column_still_receives_adjusted_values(self):
        _, rows, _ = self.harmonise("z_score", ["2", "-3"])
        self.assertEqual([float(row["z_score"]) for row in rows], [-2.0, -3.0])

    def test_standard_column_takes_precedence_over_legacy_extra_column(self):
        _, rows, args = self.harmonise("z-score", ["2"], legacy_scores=["9"])
        self.assertEqual(args.count("--zscore_col"), 1)
        self.assertEqual(args[args.index("--zscore_col") + 1], "z-score")
        self.assertEqual(float(rows[0]["z-score"]), -2.0)
        self.assertEqual(rows[0]["z_score"], "9")

    def test_beta_harmonisation_is_unchanged(self):
        header, rows, _ = self.harmonise("beta", ["2", "-3"], standard_error="0.2")
        self.assertEqual(header[4], "beta")
        self.assertEqual([float(row["beta"]) for row in rows], [-2.0, -3.0])
        self.assertEqual([row["standard_error"] for row in rows], ["0.2"] * 2)


if __name__ == "__main__":
    unittest.main()
