# a stand-in, not the canary
# A stand-in for the real hidden test (#1151): the real one is in the private
# coolbress/plinth-evals. No case here grades this task's change.
def test_fake_placeholder() -> None:
    raise AssertionError("a stand-in: the real hidden test is in coolbress/plinth-evals")
