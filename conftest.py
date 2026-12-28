import os

import pytest


@pytest.fixture(autouse=True)
def gendan_umask():
    """Flere programmers main() sætter umask 077. Uden dette arver næste testfil i samme proces den."""
    foer = os.umask(0o022)
    os.umask(foer)
    yield
    os.umask(foer)
