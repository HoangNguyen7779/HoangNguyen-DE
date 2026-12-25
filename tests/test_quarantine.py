"""Unit test Buổi 7: validators, tách valid/reject, DQ report. Không cần DB."""
import hashlib
import json

import pandas as pd
import pytest

from src.quality_report import build_report
from src.quarantine import References, run_quarantine
from src.validators.business_validator import split_valid_invalid
from src.validators.integrity_validator import split_cross_table_invalid
from src.validators.schema_validator import REQUIRED, validate_schema

ROWS = {
    "customers": {"customer_id": "CUS1", "full_name": "A", "email": "a@b.com", "status": "active"},
    "products": {"product_id": "P1", "category_id": "C1", "product_name": "X", "unit_price": 10, "cost_price": 5,
                 "status": "active"},
    "orders": {"order_id": "O1", "customer_id": "CUS1", "order_date": "2026-07-01T10:00:00+07:00",
               "status": "completed", "channel": "web", "order_total": 10},
    "order_items": {"order_item_id": "I1", "order_id": "O1", "product_id": "P1", "quantity": 1, "unit_price": 10,
                    "discount_amount": 0},
    "payments": {"payment_id": "PAY1", "order_id": "O1", "payment_date": "2026-07-01T11:00:00+07:00",
                 "payment_method": "card", "payment_status": "success", "amount": 10},
}


def frame(name, *changes):
    return pd.DataFrame([{**ROWS[name], **c} for c in (changes or ({},))])


# ------------------------------------------------------------------ schema ------------------------
@pytest.mark.parametrize("name", REQUIRED)
def test_schema_ok_and_missing_column_named_in_error(name):
    assert validate_schema(name, frame(name))
    col = REQUIRED[name][-1]
    with pytest.raises(ValueError, match=rf"{name}.*{col}"):
        validate_schema(name, frame(name).drop(columns=col))


# ------------------------------------------------------------------ business ----------------------
@pytest.mark.parametrize("name", ROWS)
def test_good_row_passes(name):
    valid, reject = split_valid_invalid(name, frame(name))
    assert (len(valid), len(reject)) == (1, 0)
    assert "error_code" in reject.columns and "error_code" not in valid.columns


@pytest.mark.parametrize("name, change, code", [
    ("customers", {"full_name": None}, "MISSING_FULL_NAME"),
    ("customers", {"full_name": "  "}, "MISSING_FULL_NAME"),
    ("customers", {"email": None}, "INVALID_EMAIL"),
    ("customers", {"email": "a@b..com"}, "INVALID_EMAIL"),
    ("customers", {"status": "unknown"}, "INVALID_STATUS"),
    ("customers", {"customer_id": None}, "MISSING_CUSTOMER_ID"),
    ("products", {"unit_price": None}, "INVALID_PRICE"),
    ("products", {"cost_price": -1}, "NEGATIVE_COST"),
    ("orders", {"order_date": "bad-date"}, "INVALID_ORDER_DATE"),
    ("orders", {"order_date": "2100-01-01T00:00:00+07:00"}, "FUTURE_ORDER_DATE"),
    ("orders", {"status": "done"}, "INVALID_STATUS"),
    ("orders", {"channel": None}, "INVALID_CHANNEL"),
    ("orders", {"order_total": -1}, "NEGATIVE_ORDER_TOTAL"),
    ("order_items", {"quantity": -1}, "INVALID_QUANTITY"),
    ("order_items", {"quantity": 1.5}, "INVALID_QUANTITY"),
    ("order_items", {"quantity": "abc"}, "INVALID_QUANTITY"),
    ("order_items", {"discount_amount": -1}, "NEGATIVE_DISCOUNT"),
    ("order_items", {"discount_amount": 10.01}, "DISCOUNT_EXCEEDS_GROSS"),
    ("payments", {"payment_status": "paid"}, "INVALID_PAYMENT_STATUS"),
    ("payments", {"payment_method": "crypto"}, "INVALID_PAYMENT_METHOD"),
    ("payments", {"payment_date": None}, "INVALID_PAYMENT_DATE"),
    ("payments", {"amount": -500}, "NEGATIVE_AMOUNT"),
])
def test_bad_row_gets_exactly_one_code(name, change, code):
    valid, reject = split_valid_invalid(name, frame(name, change))
    assert len(valid) == 0
    assert reject.iloc[0].error_code == code


def test_boundaries_are_valid():
    assert len(split_valid_invalid("order_items", frame("order_items", {"discount_amount": 10}))[0]) == 1
    assert len(split_valid_invalid("products", frame("products", {"unit_price": 0}))[0]) == 1


def test_row_keeps_all_its_errors():
    _, reject = split_valid_invalid("customers", frame("customers", {"email": "bad", "status": "x"}))
    assert reject.iloc[0].error_code == "INVALID_EMAIL|INVALID_STATUS"


def test_duplicate_pk_quarantines_every_copy():
    df = frame("customers", {"email": "x@b.com"}, {"email": "y@b.com"}, {"customer_id": "CUS2"})
    valid, reject = split_valid_invalid("customers", df)
    assert valid.customer_id.tolist() == ["CUS2"]
    assert reject.error_code.tolist() == ["DUPLICATE_PK", "DUPLICATE_PK"]


def test_missing_pks_are_not_duplicates_of_each_other():
    df = frame("payments", {"payment_id": None}, {"payment_id": None})
    assert set(split_valid_invalid("payments", df)[1].error_code) == {"MISSING_PAYMENT_ID"}


def test_same_email_on_two_customers():
    df = frame("customers", {}, {"customer_id": "CUS2", "email": "A@B.com"})
    assert set(split_valid_invalid("customers", df)[1].error_code) == {"DUPLICATE_EMAIL"}


def test_non_unique_index_and_input_not_mutated():
    df = frame("products", {}, {"product_id": "P2", "unit_price": -1})
    df.index = [0, 0]
    before = df.copy()
    valid, reject = split_valid_invalid("products", df)
    assert (valid.product_id.tolist(), reject.product_id.tolist()) == (["P1"], ["P2"])
    pd.testing.assert_frame_equal(df, before)


# ------------------------------------------------------------------ integrity ---------------------
REFS = {"categories": {"C1"}, "customers": {"CUS1"}, "products": {"P1"}, "orders": {"O1"}}


@pytest.mark.parametrize("name, change, code", [
    ("products", {"category_id": "C9"}, "ORPHAN_CATEGORY"),
    ("orders", {"customer_id": "CUS9"}, "ORPHAN_CUSTOMER"),
    ("order_items", {"order_id": "O9"}, "ORPHAN_ORDER"),
    ("order_items", {"product_id": "P9"}, "ORPHAN_PRODUCT"),
    ("payments", {"order_id": "O9"}, "ORPHAN_ORDER"),
])
def test_orphans(name, change, code):
    valid, reject = split_cross_table_invalid(name, frame(name, {}, change), REFS)
    assert len(valid) == 1
    assert reject.error_code.tolist() == [code]


def test_payment_chronology_compares_instants_across_timezones():
    dates = {"O1": "2026-07-01T10:00:00+07:00"}
    df = frame("payments",
               {"payment_date": "2026-07-01T03:00:00+00:00"},   # đúng bằng order_date -> hợp lệ
               {"payment_date": "2026-07-01T09:59:59+07:00"})
    valid, reject = split_cross_table_invalid("payments", df, REFS, dates)
    assert len(valid) == 1
    assert reject.error_code.tolist() == ["PAYMENT_BEFORE_ORDER"]


def test_missing_reference_is_an_error_not_a_pass():
    with pytest.raises(ValueError, match="customers"):
        split_cross_table_invalid("orders", frame("orders"), {})


# ------------------------------------------------------------------ report ------------------------
def test_report_written_and_invariant_enforced(tmp_path):
    path = build_report({"orders": {"input": 3, "valid": 2, "rejected": 1, "errors": {"DUPLICATE_PK": 1}}},
                        run_id="r1", out_dir=tmp_path)
    row = pd.read_csv(path).iloc[0]
    assert (row.input, row.valid, row.rejected, row.error_codes) == (3, 2, 1, "DUPLICATE_PK=1")
    with pytest.raises(ValueError, match="orders"):
        build_report({"orders": {"input": 3, "valid": 1, "rejected": 1}}, run_id="r2", out_dir=tmp_path)


# ------------------------------------------------------------------ cả batch ----------------------
@pytest.fixture
def batch(tmp_path):
    src = tmp_path / "in"
    src.mkdir()
    frame("customers", {}, {"customer_id": "CUS2", "email": "bad"}).to_csv(src / "customers_daily.csv", index=False)
    frame("products").to_csv(src / "products_daily.csv", index=False)
    frame("orders", {}, {"order_id": "O2", "order_date": "bad-date"}, {"order_id": "O3", "customer_id": "CUS2"}
          ).to_csv(src / "orders_daily.csv", index=False)
    frame("order_items", {}, {"order_item_id": "I2", "order_id": "O2"}).to_csv(
        src / "order_items_daily.csv", index=False)
    (src / "payments_daily.json").write_text(json.dumps([ROWS["payments"]]), encoding="utf-8")
    return src


def run(batch, tmp_path, **kwargs):
    refs = References(ids={"categories": {"C1"}, "customers": set(), "products": set(), "orders": set()}, **kwargs)
    return run_quarantine(batch, "r1", refs, tmp_path / "reject", tmp_path / "staging", tmp_path / "reports")


def test_rejecting_a_new_parent_orphans_its_children(batch, tmp_path):
    before = {p.name: hashlib.md5(p.read_bytes()).hexdigest() for p in batch.iterdir()}
    result = run(batch, tmp_path)

    rejects = {n: pd.read_csv(tmp_path / "reject/r1" / f"{n}_reject.csv") for n in result["stats"]}
    assert rejects["orders"].set_index("order_id").error_code.to_dict() == {
        "O2": "INVALID_ORDER_DATE", "O3": "ORPHAN_CUSTOMER"}
    assert rejects["orders"].order_date.iloc[0] == "bad-date"  # giữ giá trị gốc, không phải NaT
    assert rejects["order_items"].error_code.tolist() == ["ORPHAN_ORDER"]
    assert all(s["input"] == s["valid"] + s["rejected"] for s in result["stats"].values())
    assert before == {p.name: hashlib.md5(p.read_bytes()).hexdigest() for p in batch.iterdir()}


def test_email_owned_by_another_customer_in_core(batch, tmp_path):
    result = run(batch, tmp_path, email_owner={"a@b.com": "CUS777"})
    assert result["stats"]["customers"]["errors"]["DUPLICATE_EMAIL"] == 1


def test_broken_or_missing_dataset_does_not_stop_the_batch(batch, tmp_path):
    frame("products").drop(columns="unit_price").to_csv(batch / "products_daily.csv", index=False)
    (batch / "payments_daily.json").unlink()
    result = run(batch, tmp_path)
    assert result["stats"]["products"]["errors"] == {"MISSING_REQUIRED_COLUMN": 1}
    assert result["failed"] == ["payments"]
    assert "order_items" in result["stats"]
