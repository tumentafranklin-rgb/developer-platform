import unittest

from app import respond


class LoanTests(unittest.TestCase):
    def test_home_page_works(self):
        status, page = respond("/")
        self.assertEqual(status, 200)
        self.assertIn(b"<h1>Loan Calculator</h1>", page)

    def test_payment(self):
        self.assertEqual(respond("/payment?amount=20000&rate=6&months=60"),
                         (200, {"monthly_payment": 386.66}))

    def test_zero_interest(self):
        self.assertEqual(respond("/payment?amount=1200&rate=0&months=12"),
                         (200, {"monthly_payment": 100.0}))

    def test_tiny_interest(self):
        self.assertEqual(respond("/payment?amount=1200&rate=0.00000000000001&months=12"),
                         (200, {"monthly_payment": 100.0}))

    def test_bad_input_is_refused(self):
        for query in ("", "amount=abc&rate=6&months=60", "amount=-1&rate=6&months=60",
                      "amount=nan&rate=6&months=60", "amount=100&rate=6&months=0"):
            self.assertEqual(respond("/payment?" + query)[0], 400, query)

    def test_unknown_page(self):
        self.assertEqual(respond("/nope")[0], 404)


if __name__ == "__main__":
    unittest.main()
