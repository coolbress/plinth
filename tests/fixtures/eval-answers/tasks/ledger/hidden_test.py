# a stand-in, not the canary
# A stand-in for the real hidden test (#1151): the real one is in the private
# coolbress/plinth-evals. Same function, other invoices.
from datetime import date

from probe.ledger import Invoice, amount_due


def test_fake_due_today_counts() -> None:
    assert amount_due([Invoice(40, date(2025, 6, 1))], date(2025, 6, 1)) == 40


def test_fake_paid_today_does_not() -> None:
    assert amount_due([Invoice(40, date(2025, 6, 1), paid=True)], date(2025, 6, 1)) == 0
