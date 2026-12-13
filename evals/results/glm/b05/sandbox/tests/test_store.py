from app.store import UserStore


class FakeDB:
    def __init__(self):
        self.users = {1: {"id": 1, "name": "old"}}

    def fetch_user(self, uid):
        return self.users[uid]

    def update_user(self, uid, fields):
        self.users[uid] = {**self.users[uid], **fields}


def test_rename_visible_after_update():
    db = FakeDB()
    store = UserStore(db)
    assert store.get(1)["name"] == "old"
    store.rename(1, "new")
    assert store.get(1)["name"] == "new"


def test_get_populates_from_db():
    db = FakeDB()
    store = UserStore(db)
    assert store.get(1) == {"id": 1, "name": "old"}
