"""Fælles for alle testfilerne i mappen."""
import os

import pytest


@pytest.fixture(autouse=True)
def _samme_umask():
    """`main` sætter umask 077 for hele processen; uden dette arver de næste testfiler den."""
    foer = os.umask(0o022)
    os.umask(foer)
    yield
    os.umask(foer)
