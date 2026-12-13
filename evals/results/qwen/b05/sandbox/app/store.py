class UserStore:
    def __init__(self, db):
        self._db = db
        self._cache = {}

    def get(self, user_id):
        if user_id not in self._cache:
            self._cache[user_id] = self._db.fetch_user(user_id)
        return self._cache[user_id]

    def rename(self, user_id, name):
        self._db.update_user(user_id, {"name": name})
        self._cache.pop(user_id, None)
