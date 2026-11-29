# a stand-in, not the canary
# A stand-in for the real hidden test (#1151): the real one is in the private
# coolbress/plinth-evals.
from probe import greet


def test_fake_hi() -> None:
    assert greet("Bo").startswith("Hi")
