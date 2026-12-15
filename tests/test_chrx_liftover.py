import csv
from io import BytesIO
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bin"))

from liftover import LiftOver
import map_to_build_nf


class ChromosomeXLiftoverTest(unittest.TestCase):
    def test_maps_x_and_23_without_rsid(self):
        chain = LiftOver(BytesIO(
            b"chain 1 chrX 155270560 + 100000499 100000500 chrX 156040895 + 100745510 100745511 1\n"
            b"1\n\n"
            b"chain 1 chr1 249250621 + 99 100 chr1 248956422 + 199 200 2\n"
            b"1\n"
        ))
        for chromosome in ("X", "23"):
            with self.subTest(chromosome=chromosome), tempfile.TemporaryDirectory() as directory:
                previous_directory = Path.cwd()
                os.chdir(directory)
                try:
                    Path("input.tsv").write_text(
                        "chromosome\tbase_pair_location\teffect_allele\n"
                        f"{chromosome}\t100000500\tA\n"
                        f"{chromosome}\t100000501\tG\n"
                        "1\t100\tC\n"
                    )
                    with patch.object(map_to_build_nf.lft, "LiftOver", return_value=chain):
                        map_to_build_nf.merge_ss_vcf("input.tsv", "*.parquet", "37", "38", ["1", "X"], "1-based")

                    x_positions = [(row["chromosome"], row["base_pair_location"]) for row in read_rows("X.merged")]
                    self.assertEqual(x_positions, [("X", "100745511")])
                    self.assertEqual([row["base_pair_location"] for row in read_rows("1.merged")], ["200"])
                    self.assertEqual([row["effect_allele"] for row in read_rows("unmapped")], ["G"])
                finally:
                    os.chdir(previous_directory)


def read_rows(filename):
    with open(filename, newline="") as stream:
        return list(csv.DictReader(stream, delimiter="\t"))
