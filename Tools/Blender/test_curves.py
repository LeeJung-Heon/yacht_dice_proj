"""Swift 표본과 Python 곡선의 차이를 검사한다."""
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parent

class CurveTests(unittest.TestCase):
    def test_swift_samples(self):
        self.assertTrue((ROOT / "curves.py").exists(), "곡선 구현이 있어야 한다.")
        spec = importlib.util.spec_from_file_location("curves", ROOT / "curves.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for board in json.loads((ROOT / "data/snakes-maps.json").read_text())["maps"]:
            for route in board["routes"]:
                for i, expected in enumerate(route["samples"]):
                    actual = module.point(route["points"], i / 100)
                    self.assertLess(sum((a-b)**2 for a,b in zip(actual, expected))**0.5, 0.00001)

if __name__ == "__main__":
    unittest.main()
