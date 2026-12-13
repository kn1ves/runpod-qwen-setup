from app.batch import process_all


def test_all_good():
    out = process_all([{"id": 1, "value": "a"}, {"id": 2, "value": "b"}])
    assert out == {"ok": ["A", "B"], "failed": []}


def test_bad_item_is_reported():
    out = process_all([{"id": 5, "value": "a"}, {"id": 7, "value": ""}, {"id": 9, "value": "b"}])
    assert out["ok"] == ["A", "B"]
    assert out["failed"] == [7]
