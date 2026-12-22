final Map<String, String> _memoryStore = <String, String>{};

String? platformStorageGet(String key) => _memoryStore[key];

void platformStorageSet(String key, String value) {
  _memoryStore[key] = value;
}

void platformStorageRemove(String key) {
  _memoryStore.remove(key);
}

void platformStorageClear() {
  _memoryStore.clear();
  _memoryTabStore.clear();
}

final Map<String, String> _memoryTabStore = <String, String>{};

String? platformTabStorageGet(String key) => _memoryTabStore[key];

void platformTabStorageSet(String key, String value) {
  _memoryTabStore[key] = value;
}

void platformTabStorageRemove(String key) {
  _memoryTabStore.remove(key);
}

void platformUpdateUrl(String path) {}

void platformReplaceUrl(String path) {}

String platformCurrentPath() => '';

final Map<String, String> _memoryQuery = <String, String>{};

String? platformQueryParam(String name) => _memoryQuery[name];

void platformReplaceQueryParam(String name, String? value) {
  if (value == null || value.isEmpty) {
    _memoryQuery.remove(name);
  } else {
    _memoryQuery[name] = value;
  }
}
