from app.tagger import collect_tags


def test_collects_distinct_tags():
    items = [{"tags": ["a"]}, {"tags": ["b", "a"]}]
    assert collect_tags(items) == ["a", "b"]


def test_calls_are_independent():
    first = collect_tags([{"tags": ["x"]}])
    assert first == ["x"]
    second = collect_tags([{"tags": ["x"]}])
    assert second == ["x"]   # a previously collected tag must still be collectable
