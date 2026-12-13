import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

from mannequin import make_mannequin  # noqa: E402


@pytest.fixture(scope="session")
def woman():
    return make_mannequin("female")


@pytest.fixture(scope="session")
def man():
    return make_mannequin("male")


@pytest.fixture(scope="session")
def measures_w(woman):
    from tryon.measure import measure_body

    return measure_body(woman)


@pytest.fixture(scope="session")
def measures_m(man):
    from tryon.measure import measure_body

    return measure_body(man)


@pytest.fixture(scope="session")
def dress(woman, measures_w):
    from tryon.draft import draft_dress
    from tryon.garment import build_dress

    return build_dress(draft_dress(measures_w), woman)


@pytest.fixture(scope="session")
def kaftan(man, measures_m):
    from tryon.draft import draft_kaftan
    from tryon.garment import build_kaftan

    return build_kaftan(draft_kaftan(measures_m), man)


@pytest.fixture(scope="session")
def trousers(man, measures_m):
    from tryon.draft import draft_trousers
    from tryon.garment import build_trousers

    return build_trousers(draft_trousers(measures_m), man)
