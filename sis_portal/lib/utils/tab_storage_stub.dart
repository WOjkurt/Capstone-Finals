final _values = <String, String>{};

String? readTabStorage(String key) => _values[key];

void writeTabStorage(String key, String value) => _values[key] = value;
